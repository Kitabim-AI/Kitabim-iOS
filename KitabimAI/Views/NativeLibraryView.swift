import SwiftUI

struct ReaderDestination: Identifiable { let bookID: String; var page = 1; var id: String { "\(bookID):\(page)" } }

// Build a snapshot once per response. SwiftUI can ask for a lazy row's ID
// repeatedly, so it must never depend on the encoding order of a JSON object.
nonisolated private struct LibraryShowcase: Sendable {
    struct Row: Identifiable, Sendable {
        let id: String
        let title: String
        let subtitle: String
        let books: [NativeBook]
        let collection: (title: String, query: String, isAuthor: Bool)?
        let startsCollections: Bool
    }
    let questions: [String: APIValue]
    let total: Int?
    let categories: [APIValue]
    let featured: [(book: NativeBook, item: APIValue)]
    let rows: [Row]

    @concurrent static func prepare(_ value: APIValue) async -> Self { Self(value) }

    init(_ value: APIValue) {
        questions = value["trendingInAi"].list.reduce(into: [:]) { items, item in
            if !item["question"].text.isEmpty { items[item["book"]["id"].text] = item }
        }
        total = value["totalBooks"].int
        categories = value["categories"].list
        featured = value["featured"].list.compactMap { item in
            guard let book = try? item["book"].decoded(NativeBook.self) else { return nil }
            return (book, item)
        }
        var result: [Row] = []
        func append(_ id: String, _ title: String, _ items: [APIValue], subtitle: String = "",
                    collection: APIValue? = nil, first: Bool = false) {
            var seen = Set<String>()
            let books = items.compactMap { try? $0.decoded(NativeBook.self) }
                .filter { seen.insert($0.id).inserted }
            guard !books.isEmpty || collection != nil else { return }
            result.append(Row(id: id, title: title, subtitle: subtitle, books: books,
                              collection: collection.map { ($0["title"].text, $0["filterQuery"].text, $0["kind"].text == "author") },
                              startsCollections: first))
        }
        append("popular", "ئەڭ كۆپ ئوقۇلغان 10 كىتاب", value["mostViewed"].list,
               subtitle: "كىتابىم ئوقۇرمەنلىرى ئەڭ كۆپ ئوقۇغان نادىر ئەسەرلەر")
        append("recent", "يېڭى قوشۇلغان كىتابلار", value["recentlyAdded"].list)
        append("trending", "زېرەكچاقتا ئەڭ كۆپ سورالغان كىتابلار", value["trendingInAi"].list.map { $0["book"] })
        for (index, item) in value["collections"].list.enumerated() {
            append("collection-\(index)-\(item["title"].text)", item["subtitle"].text,
                   item["previewBooks"].list, collection: item, first: index == 0)
        }
        for (index, item) in value["categoryRows"].list.enumerated() {
            let name = item["category"].text
            append("category-\(index)-\(name)", name, item["books"].list)
        }
        append("quick", "قىسقا ھەپتە ئاخىرى ئوقۇشلۇقلىرى", value["quickReads"].list)
        rows = result
    }
}

struct NativeLibraryView: View {
    @Environment(\.kitabimLanguage) private var lang
    @State private var showcase = LibraryShowcase(.null)
    @State private var books: [NativeBook] = []
    @State private var query = ""
    @State private var category = ""
    @State private var choosingCategory = false
    @State private var sort = "uploadDate"
    @State private var page = 1
    @State private var total = 0
    @State private var receivedCount = 0
    @State private var paginationError: String?
    @State private var loadedFilter: [String] = []
    private var filterKey: [String] { [lang.rawValue, query, category, sort] }
    @State private var catalogTotal: Int?
    @State private var loading = false
    @State private var generation = UUID()
    @State private var error: String?
    @State private var preview: NativeBook?
    @State private var destination: ReaderDestination?
    enum Tab: Int, CaseIterable {
        case showcase, all, reading, saved
        var title: String { ["كۆرگەزمە", "بارلىق كىتابلار", "ئوقۇۋاتقانلىرىم", "خەتكۈشلەر"][rawValue] }
        var icon: String { ["sparkles", "books.vertical", "clock.arrow.circlepath", "book.closed"][rawValue] }
    }
    @Binding var tab: Tab
    @State private var slide: Int? = 0
    @State private var marked: Set<String> = []
    @State private var marking = false
    @State private var signIn = false
    @ObservedObject private var session = NativeSession.shared
    private let blue = Color(red: 0.012, green: 0.412, blue: 0.631)


    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Tab.allCases, id: \.rawValue) { option in
                    let active = tab == option
                    Button { tab = option } label: {
                        HStack(spacing: 6) {
                            Image(systemName: option.icon).font(.system(size: 15, weight: .medium))
                            if active { Text(lang.label(option.title)).font(KitabimStyle.font(14)).lineLimit(2) }
                        }
                        .padding(.horizontal, 10).frame(minWidth: 44, minHeight: 44)
                        .foregroundStyle(active ? Color.white : Color.primary)
                        .background(active ? blue : Color(uiColor: .secondarySystemGroupedBackground),
                                    in: UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12))
                    }.buttonStyle(.plain).accessibilityLabel(Text(lang.label(option.title)))
                        .accessibilityAddTraits(active ? .isSelected : [])
                }
                Spacer(minLength: 0)
            }.padding(.top, 12).overlay(alignment: .bottom) { Divider() }.padding(.horizontal, 16)
            if tab == .reading || tab == .saved {
                NativeSavedView(section: tab)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        HStack {
                            Button { choosingCategory = true } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "square.grid.2x2")
                                    Text(category.isEmpty ? lang.label("تۈرلەر") : lang.categoryName(category)).lineLimit(2)
                                    Image(systemName: "chevron.down").font(.caption)
                                }.font(KitabimStyle.font(15)).padding(.horizontal, 12).frame(minHeight: 44)
                                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13))
                                    .overlay(RoundedRectangle(cornerRadius: 13).stroke(blue.opacity(0.24), lineWidth: 1.5))
                            }.tint(KitabimStyle.blue)
                            Spacer()
                            let count = tab == .showcase ? catalogTotal ?? showcase.total ?? total : total
                            Label { Text(verbatim: "\(NativeCatalog.count(count)) \(lang.label("كىتاب"))") } icon: { Image(systemName: "book") }
                                .font(KitabimStyle.font(14)).foregroundStyle(KitabimStyle.blue)
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .background(blue.opacity(0.1), in: Capsule())
                        }
                        if tab == .all { filters }
                        if let error {
                            Text(lang.label(error)).foregroundStyle(.red)
                            Button(lang.label("قايتا سىناش")) { Task { await fetchShowcase(); await load(reset: true) } }
                        }
                        if tab == .showcase && !showcase.featured.isEmpty {
                            featured
                            shelves
                        } else {
                            CatalogGrid {
                                ForEach(books) { book in card(book) }
                            }
                            if receivedCount < total && loadedFilter == filterKey && !loading {
                                if let paginationError {
                                    Text(lang.label(paginationError)).foregroundStyle(.red)
                                    Button(lang.label("قايتا سىناش")) { Task { await load(reset: false) } }
                                } else {
                                    ProgressView().frame(maxWidth: .infinity)
                                        .onScrollVisibilityChange(threshold: 0.01) { visible in
                                            if visible { Task { await load(reset: false) } }
                                        }
                                }
                            }
                        }
                        if loading { ProgressView().frame(maxWidth: .infinity) }
                    }.padding(16)
                }.id(tab).scrollDismissesKeyboard(.interactively)
            }
        }
        .onChange(of: tab) {
            if tab == .showcase { query = ""; category = ""; sort = "uploadDate" }
        }
        .onChange(of: category) { if !category.isEmpty { tab = .all } }
        .task { await fetchShowcase() }
        .task(id: filterKey) {
            guard loadedFilter != filterKey else { return }
            generation = UUID()
            loadedFilter = []
            books = []
            receivedCount = 0
            total = 0
            paginationError = nil
            error = nil
            loading = true
            do { try await Task.sleep(for: .milliseconds(300)); await load(reset: true) } catch {}
        }
        .sheet(isPresented: $choosingCategory) {
            LibraryCategories(items: showcase.categories, selection: $category)
                .environment(\.layoutDirection, lang.direction)
                .presentationDetents([.large]).presentationDragIndicator(.visible)
        }
        .sheet(item: $preview) { book in
            BookPreview(bookID: book.id, title: book.title, author: book.author, english: book.english, cover: book.coverUrl,
                        saved: Binding(get: { marked.contains(book.id) }, set: { if $0 { marked.insert(book.id) } }))
        }
        .fullScreenCover(item: $destination) { NativeReaderView(bookID: $0.bookID, initialPage: $0.page) }
        .sheet(item: $featuredChat) { request in
            NativeChatView(bookID: request.bookID, initialSample: request.sample)
                .environment(\.layoutDirection, lang.direction)
        }
        .sheet(isPresented: $signIn) { NativeSignInView() }
    }

    private func fetchShowcase() async {
        do {
            let value = try await NativeServices.value("books/library-showcase")
            let snapshot = await LibraryShowcase.prepare(value)
            try Task.checkCancellation()
            showcase = snapshot
        }
        catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
    @ViewBuilder private var filters: some View {
        HStack {
            Text(lang.label("تىزىش:"))
            KitabimDropdown(label: "تەرتىپ", selection: $sort, options: [
                ("uploadDate", "يېڭى"), ("readCount", "كۆپ ئوقۇلغان"), ("title", "نامى"),
                ("author", "ئاپتور"), ("totalPages", "بەت سانى"), ("shortest", "قىسقا كىتابلار")
            ])
        }
        HStack(spacing: 10) {
            NativeMenuIcon(name: "search").foregroundStyle(KitabimStyle.blue).frame(width: 36)
            TextField(lang.label("كىتاب نامى، ئاپتورى ياكى تۈرى بويىچە كىتاب ئىزدەڭ..."), text: $query)
                .font(KitabimStyle.font(16)).submitLabel(.search)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                    .accessibilityLabel(lang.label("تېكىستنى تازىلاش"))
            }
        }.kitabimInput()
    }
    private struct ChatRequest: Identifiable {
        let id = UUID()
        let bookID: String
        let sample: APIValue?
    }
    @State private var featuredChat: ChatRequest?
    private var featured: some View {
        let entries = showcase.featured
        return VStack(spacing: 8) {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(entries.indices, id: \.self) { index in
                        let entry = entries[index]
                        feature(entry.book, entry.item).containerRelativeFrame(.horizontal).id(index)
                    }
                }.scrollTargetLayout()
            }.scrollTargetBehavior(.paging).scrollIndicators(.hidden).scrollPosition(id: $slide)
            Divider().overlay(.white.opacity(0.25)).padding(.horizontal)
            HStack(spacing: 0) {
                ForEach(entries.indices, id: \.self) { index in
                    Button { withAnimation { slide = index } } label: {
                        Capsule().fill(slide == index ? Color.yellow : Color.white.opacity(0.4))
                            .frame(width: slide == index ? 34 : 10, height: 9)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel("\(index + 1) / \(entries.count)")
                }
            }
        }
        .foregroundStyle(.white).buttonStyle(.plain).padding(.vertical, 8)
        .background(LinearGradient(colors: [Color(red: 0.02, green: 0.05, blue: 0.13), Color(red: 0.17, green: 0.51, blue: 0.48)], startPoint: .topTrailing, endPoint: .bottomLeading), in: RoundedRectangle(cornerRadius: 28))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 7)
    }

    private func feature(_ book: NativeBook, _ item: APIValue) -> some View {
        let synopsis = lang.preferred(item["synopsis"].text, english: item["synopsisEn"].text)
        let localizedSynopsis = lang.preferred(synopsis, english: item["synopsis_en"].text)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Button { preview = book } label: {
                    NativeCover(bookID: book.id, value: book.coverUrl).frame(width: 116, height: 164)
                }
                VStack(alignment: .leading, spacing: 9) {
                    Text(lang.bookTitle(book.title, book.english)).font(KitabimStyle.font(21).bold()).accessibilityAddTraits(.isHeader)
                    Text(lang.bookAuthor(book.author, book.english)).foregroundStyle(.yellow)
                    Text("\(book.totalPages) \(lang.label("بەت"))  ·  \(book.readCount ?? 0) \(lang.label("قېتىم ئوقۇلدى"))").foregroundStyle(.white.opacity(0.85))
                    if let name = book.categories?.first {
                        Button(lang.categoryName(name)) { category = name }.padding(6).background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            if !localizedSynopsis.isEmpty {
                Button { preview = book } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        let excerpt = lang.display(localizedSynopsis, markdown: true)
                        let plain = (try? AttributedString(markdown: excerpt)).map { String($0.characters) }
                        Text(plain ?? excerpt)
                            .lineLimit(3).lineSpacing(5).multilineTextAlignment(.leading)
                        Text(lang.label("داۋامى")).underline().foregroundStyle(.yellow)
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Button { destination = .init(bookID: book.id) } label: {
                Label(lang.label("ئوقۇش"), systemImage: "book").frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(.black).background(.white, in: RoundedRectangle(cornerRadius: 12))
            }
            HStack(spacing: 8) {
                Button {
                    let sample: APIValue? = item["sampleQuestion"].text.isEmpty ? nil :
                        .object(["question": item["sampleQuestion"], "id": item["sampleEvalId"], "bookId": .string(book.id), "isGlobal": .bool(false)])
                    featuredChat = ChatRequest(bookID: book.id, sample: sample)
                } label: {
                    Label(lang.label("زېرەكچاقتىن سوراش"), systemImage: "bubble.left").frame(maxWidth: .infinity, minHeight: 44)
                        .background(.cyan.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
                }
                Button { mark(book) } label: {
                    Label(lang.label(marked.contains(book.id) ? "قوشۇلدى" : "خەتكۈشكە قوشۇش"), systemImage: marked.contains(book.id) ? "bookmark.fill" : "bookmark")
                        .frame(maxWidth: .infinity, minHeight: 44).background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                }.disabled(marking || marked.contains(book.id))
            }
        }.font(KitabimStyle.font(14)).padding(16)
    }
    private func mark(_ book: NativeBook) {
        guard session.user != nil else { signIn = true; return }
        marking = true
        Task {
            defer { marking = false }
            do {
                try await NativeServices.bookmark(book.id, page: 1, name: book.title, quote: "")
                marked.insert(book.id)
            } catch { self.error = error.localizedDescription }
        }
    }
    private var shelves: some View {
        ForEach(showcase.rows) { row in
            VStack(alignment: .leading, spacing: 10) {
                if row.startsCollections {
                    Text(lang.label("كۆپ توملۇق ئەسەرلەر ۋە ئاپتورلار توپلىمى")).font(KitabimStyle.font(20).bold())
                }
                if let collection = row.collection {
                    let english = row.books.first?.english
                    let translated = collection.isAuthor ? english?.author : english?.title
                    Button(lang.display(lang.preferred(collection.title, english: translated))) { query = collection.query; tab = .all }
                }
                if !row.books.isEmpty {
                    HStack {
                        Text(sectionTitle(row)).font(KitabimStyle.font(20, relativeTo: .title3).bold()).accessibilityAddTraits(.isHeader)
                        if row.id.hasPrefix("category-") || row.id == "quick" {
                            Spacer()
                            Button {
                                query = ""
                                category = row.id == "quick" ? "" : row.title
                                sort = row.id == "quick" ? "shortest" : "uploadDate"
                                tab = .all
                            } label: {
                                Label(lang.label("ھەممىسىنى كۆرۈش"), systemImage: "chevron.forward")
                                    .font(KitabimStyle.font(14)).frame(minHeight: 44)
                            }.tint(KitabimStyle.blue)
                        }
                    }
                    if !row.subtitle.isEmpty { Text(lang.label(row.subtitle)).font(KitabimStyle.font(14)).foregroundStyle(.secondary) }
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: 16) {
                            ForEach(row.books) { book in
                                if row.id == "trending", let item = showcase.questions[book.id] {
                                    trendingCard(book, item: item)
                                        .containerRelativeFrame(.horizontal) { width, _ in
                                            min(212, max(158, (width - 16) / 2))
                                        }
                                } else {
                                    card(book).frame(width: 196)
                                }
                            }
                        }.scrollTargetLayout().padding(.vertical, 6)
                    }.scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden)
                }
            }
        }
    }
    private func trendingCard(_ book: NativeBook, item: APIValue) -> some View {
        let question = item["question"].text
        return VStack(spacing: 8) {
            Button { preview = book } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Color.clear.aspectRatio(5.0 / 7.0, contentMode: .fit)
                        .overlay { NativeCover(bookID: book.id, value: book.coverUrl, style: .grid) }
                        .overlay(alignment: .topTrailing) {
                            if let count = item["questionCount"].int {
                                Label("\(count) \(lang.label("سوئال"))", systemImage: "sparkles")
                                    .font(KitabimStyle.font(11)).foregroundStyle(.yellow)
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .background(.black.opacity(0.8), in: Capsule()).padding(7)
                            }
                        }
                    Text(lang.bookTitle(book.title, book.english)).font(KitabimStyle.font(14)).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .contextMenu {
                Button(lang.label("ئوقۇش"), systemImage: "book") { destination = .init(bookID: book.id) }
                Button(lang.label("خەتكۈشكە قوشۇش"), systemImage: "bookmark") { mark(book) }
                    .disabled(marking || marked.contains(book.id))
            }
            Button {
                let sample = APIValue.object(["id": item["evalId"], "question": item["question"],
                    "bookId": .string(book.id), "isGlobal": .bool(false)])
                featuredChat = ChatRequest(bookID: book.id, sample: sample)
            } label: {
                Text(verbatim: lang.display(question)).font(KitabimStyle.font(12))
                    .lineLimit(2, reservesSpace: true).truncationMode(.tail)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.secondary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(.secondary.opacity(0.2)))
            }.accessibilityLabel(Text(verbatim: lang.display(question)))
            Button {
                featuredChat = ChatRequest(bookID: book.id, sample: nil)
            } label: {
                HStack(spacing: 5) {
                    NativeMenuIcon(name: "bot", size: 14)
                    Text(lang.label("زېرەكچاقتىن سوراش")).font(KitabimStyle.font(12).bold()).minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.forward").font(.caption)
                }.padding(.horizontal, 9).frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(KitabimStyle.blue)
                    .background(blue.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(blue.opacity(0.2)))
            }
        }.buttonStyle(.plain).padding(10)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.09), radius: 4, y: 2)
            .environment(\.layoutDirection, lang.direction)
    }

    private func sectionTitle(_ row: LibraryShowcase.Row) -> String {
        if row.id.hasPrefix("category-") { return lang.categoryName(row.title) }
        guard let collection = row.collection, lang == .en else { return lang.label(row.title) }
        if collection.isAuthor {
            return row.title.components(separatedBy: "•").map { lang.categoryName($0.trimmingCharacters(in: .whitespaces)) }.joined(separator: " • ")
        }
        return lang.preferred(row.title, english: row.books.first?.english.author)
    }

    private func card(_ book: NativeBook) -> some View {
        CatalogBookCard(bookID: book.id, cover: book.coverUrl, title: book.title,
                        author: book.author, english: book.english, pages: book.totalPages, reads: book.readCount)
    }
    private func load(reset: Bool) async {
        guard reset || (!loading && loadedFilter == filterKey && receivedCount < total) else { return }
        paginationError = nil
        let token = UUID(); generation = token
        loading = true; error = nil; defer { if generation == token { loading = false } }
        let next = reset ? 1 : page + 1
        do {
            let result = try await NativeServices.value("books/", query: NativeCatalog.books(query: lang.input(query), category: category, sort: sort, page: next))
            let entries = try result["books"].decoded([NativeBook].self)
            try Task.checkCancellation()
            guard generation == token else { return }
            var seen = Set(reset ? [] : books.map(\.id))
            let unique = entries.filter { seen.insert($0.id).inserted }
            books = reset ? unique : books + unique
            page = next
            loadedFilter = filterKey
            total = result["total"].int ?? books.count
            receivedCount = entries.isEmpty ? total : (reset ? 0 : receivedCount) + entries.count
            if query.isEmpty && category.isEmpty { catalogTotal = total }
        } catch {
            guard token == generation, !Task.isCancelled else { return }
            if reset { self.error = error.localizedDescription }
            else { paginationError = error.localizedDescription }
        }
    }
}

extension APIValue {
    var selfID: String { if !self["id"].text.isEmpty { return self["id"].text }; return String(data: (try? JSONEncoder().encode(self)) ?? Data(), encoding: .utf8) ?? "" }
}

struct NativeReaderView: View {
    @AppStorage(KitabimLanguage.preference) private var lang: KitabimLanguage = .ug
    let bookID: String
    var initialPage = 1
    var resume = true

    init(bookID: String, initialPage: Int = 1, resume: Bool = true) {
        self.bookID = bookID
        self.initialPage = initialPage
        self.resume = resume
    }

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var session = NativeSession.shared
    @State private var book: NativeBook?
    @State private var position: Int?
    @State private var lastPage = 1
    nonisolated private struct ContentsPage: Identifiable, Sendable {
        let id: Int
        let blocks: [BookBlock]
    }
    @State private var toc: [ContentsPage] = []
    @State private var summary: BookSummary?
    @State private var bookmarkName = ""
    @State private var bookmarkQuote = ""
    @State private var saving = false
    @State private var error: String?
    @State private var actionError: String?
    @State private var fullscreen = false
    @State private var sizing = false
    @State private var panel: Panel?
    @State private var retry = 0
    @AppStorage("reader.fontSize") private var fontSize = 20.0

    private enum Panel: Identifiable {
        case bookmark, contents, summary, chat
        var id: Self { self }
    }

    private var page: Int { min(limit, max(1, position ?? lastPage)) }
    private var limit: Int {
        let count = max(1, book?.totalPages ?? 1)
        return session.user == nil ? min(count, 20) : count
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let book {
                readingArea(book)
                    .environment(\.layoutDirection, lang.readingScript.direction)
            } else if let error {
                ContentUnavailableView {
                    Text(lang.label(error))
                } actions: {
                    Button(lang.label("قايتا سىناش")) { retry += 1 }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(uiColor: .systemBackground))
        .toolbar(.hidden, for: .navigationBar)
        .statusBarHidden(fullscreen)
        .persistentSystemOverlays(fullscreen ? .hidden : .automatic)
        .environment(\.layoutDirection, lang.direction)
        .task(id: retry) { if book == nil { await openBook() } }
        .sheet(item: $panel) { selection in
            panelContent(selection).environment(\.layoutDirection, lang.direction)
        }
        .environment(\.kitabimLanguage, lang)
    }

    private var header: some View {
        VStack(spacing: 0) {
            if !fullscreen {
                HStack(spacing: 10) {
                    NativeMenuIcon(name: "book-open", size: 20).foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(KitabimStyle.blue, in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(book.map { lang.bookTitle($0.title, $0.english) } ?? lang.label("كىتاب")).font(KitabimStyle.font(18).bold()).lineLimit(1)
                        if let book { Text(lang.bookAuthor(book.author, book.english)).font(KitabimStyle.font(13)).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer()
                    LanguagePicker().frame(width: 44, height: 44).foregroundStyle(KitabimStyle.blue)
                    Button { dismiss() } label: { icon("xmark", "تاقاش") }
                }.padding(.top, 6)
            }
            HStack(spacing: 0) {
                if fullscreen {
                    Button { dismiss() } label: { icon("xmark", "تاقاش") }
                    LanguagePicker().frame(width: 44, height: 44)
                }
                Menu {
                    ShareLink(item: NativeLinks.share(bookID: bookID)) { Label(lang.label("كىتابنى ھەمبەھىرلەش"), systemImage: "book") }
                    ShareLink(item: NativeLinks.share(bookID: bookID, page: page)) { Label(lang.label("بەتنى ھەمبەھىرلەش"), systemImage: "doc") }
                } label: { icon("square.and.arrow.up", "ھەمبەھىرلەش") }
                Button { actionError = nil; panel = .bookmark } label: { icon("bookmark", "خەتكۈش") }
                Button { sizing.toggle() } label: { icon("textformat.size", "خەت چوڭلۇقى") }
                Button { actionError = nil; panel = .contents } label: { icon("list.bullet", "مۇندەرىجە") }
                Spacer(minLength: 0)
                ViewThatFits(in: .horizontal) {
                Text(verbatim: "\(page) / \(book?.totalPages ?? 0)")
                    .font(.caption.monospacedDigit()).fixedSize()
                    .environment(\.layoutDirection, .leftToRight)
                    Color.clear.frame(width: 0, height: 0)
                }
                Button { fullscreen.toggle() } label: {
                    icon(fullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                         fullscreen ? "تولۇق ئېكراندىن چىقىش" : "تولۇق ئېكران")
                }
            }.disabled(book == nil).foregroundStyle(KitabimStyle.blue)
            if sizing {
                HStack {
                    Text("A−")
                    Slider(value: $fontSize, in: 14...64, step: 2).accessibilityLabel(lang.label("خەت چوڭلۇقى"))
                    Text("A+")
                    Text(verbatim: "\(Int(fontSize))").monospacedDigit()
                }.environment(\.layoutDirection, .leftToRight).padding(.bottom, 6)
            }
        }.padding(.horizontal, 10).background(.regularMaterial).overlay(alignment: .bottom) { Divider() }
    }

    private func icon(_ symbol: String, _ label: String) -> some View {
        Image(systemName: symbol).font(.system(size: 18, weight: .medium))
            .frame(width: 44, height: 44).contentShape(Rectangle()).accessibilityLabel(Text(label))
    }

    private func readingArea(_ book: NativeBook) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                // Zero identifies only the cover scroll target. API pages remain one-based.
                NativeCover(bookID: bookID, value: book.coverUrl, style: .reader)
                    .id(0)
                ForEach(1...limit, id: \.self) { number in
                    ReaderPage(bookID: bookID, number: number, fontSize: fontSize,
                               account: session.user?.id, current: number == position,
                               offset: book.contentPageOffset ?? 0, limit: limit) { page in
                        position = page
                    }
                        .id(number)
                }
            }.scrollTargetLayout()
            if session.user == nil && book.totalPages > limit {
                Text(lang.label("مېھمان ئابونتلار پەقەت دەسلەپكى 20 بەتنىلا ئوقۇيالايدۇ. كىتابنى تولۇق ئوقۇش ئۈچۈن كىرىڭ ياكى تىزىملىتىڭ."))
                    .padding()
                NativeSignInView()
            }
        }
        .scrollPosition(id: $position, anchor: .top)
        .onChange(of: position) { _, number in
            if let number { lastPage = max(1, number) }
        }
        .overlay(alignment: .bottomTrailing) {
            Button { panel = .chat } label: {
                NativeMenuIcon(name: "bot", size: 32)
                    .foregroundStyle(Color(red: 1, green: 0.59, blue: 0))
                    .frame(width: 46, height: 46).background(.regularMaterial, in: Circle())
                    .shadow(color: .black.opacity(0.14), radius: 5, y: 2)
            }.buttonStyle(.plain)
                .padding(.trailing, 4)
                .padding(.bottom, 88)
                .accessibilityLabel(lang.label("بۇ كىتابتىن سوئال سوراش"))
        }
    }

    @ViewBuilder private func panelContent(_ selection: Panel) -> some View {
        switch selection {
        case .chat:
            NavigationStack {
                NativeChatView(bookID: bookID, currentPage: page)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button { panel = nil } label: { icon("book", "كىتابقا قايتىش") }
                        }
                    }
            }.presentationDragIndicator(.visible)
        case .bookmark:
            if session.user == nil { NativeSignInView() }
            else {
                Form {
                    Section("\(page)-\(lang.label("بەت"))") {
                        TextField(lang.label("خەتكۈچ نامى"), text: $bookmarkName)
                        TextField(lang.label("نەقىل (ئىختىيارىي)"), text: $bookmarkQuote, axis: .vertical)
                        if let actionError { Text(lang.label(actionError)).foregroundStyle(.red) }
                        Button(lang.label("خەتكۈچ ساقلاش")) { Task { await saveBookmark() } }.disabled(saving)
                    }
                }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
            }
        case .contents:
            NavigationStack {
                List {
                    Stepper("بەت: \(page)", value: Binding(get: { page }, set: { position = $0 }), in: 1...limit)
                    if book?.hasSummary == true {
                        Button(lang.label("قىسقىچە مەزمۇن")) { Task { await loadSummary() } }
                    }
                    if let actionError { Text(lang.label(actionError)).foregroundStyle(.red) }
                    ForEach(toc) { item in
                        Section {
                            BookMarkdown(blocks: item.blocks, size: 17, bookID: bookID, limit: limit) { target in
                                position = target
                                panel = nil
                            }.buttonStyle(.borderless)
                        } header: {
                            Button("\(item.id)-\(lang.label("بەت"))") {
                                position = item.id
                                panel = nil
                            }.disabled(!(1...limit).contains(item.id))
                        }
                    }
                }.kitabimNavigationTitle(lang.label("مۇندەرىجە"))
                .task { if toc.isEmpty { await loadContents() } }
            }.presentationDragIndicator(.visible)
        case .summary:
            if let book {
                ScrollView {
                    BookSummaryView(bookID: bookID, title: book.title, author: book.author,
                                    english: book.english, cover: book.coverUrl, summary: summary,
                                    fontSize: fontSize).padding()
                }.presentationDragIndicator(.visible)
            }
        }
    }

    private func openBook() async {
        error = nil
        do {
            let metadata = try await NativeServices.book(bookID)
            var start = initialPage
            if resume && start == 1 && session.user != nil,
               let progress = try? await NativeServices.value("bookmarks/progress/\(bookID)") {
                start = progress["pageNumber"].int ?? 1
            }
            try Task.checkCancellation()
            book = metadata
            lastPage = min(max(1, start), limit)
            position = resume && lastPage == 1 ? 0 : lastPage
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    @concurrent private static func contents(_ pages: [APIValue], offset: Int) async -> [ContentsPage] {
        pages.compactMap { item in
            guard let number = item["pageNumber"].int else { return nil }
            let blocks = BookBlock.parse(item["text"].text, toc: item["isToc"].flag, offset: offset)
            let links = blocks.contains { if case .entry = $0 { return true }; return false }
            guard item["isToc"].flag || links else { return nil }
            return ContentsPage(id: number, blocks: blocks)
        }
    }

    private func loadContents() async {
        do {
            guard NativeServices.validID(bookID) else { throw ConnectionError.invalidResponse }
            let pages = try await NativeServices.value("books/\(bookID)/pages",
                query: [.init(name: "skip", value: "0"), .init(name: "limit", value: "20")])
            try Task.checkCancellation()
            let parsed = await Self.contents(pages.list, offset: book?.contentPageOffset ?? 0)
            try Task.checkCancellation()
            toc = parsed
        } catch {
            if !Task.isCancelled { actionError = error.localizedDescription }
        }
    }

    private func loadSummary() async {
        do {
            guard NativeServices.validID(bookID) else { throw ConnectionError.invalidResponse }
            let result = try await NativeServices.value("books/\(bookID)/summary")
            summary = BookSummary(result)
            panel = .summary
        } catch { actionError = error.localizedDescription }
    }

    private func saveBookmark() async {
        saving = true
        defer { saving = false }
        do {
            try await NativeServices.bookmark(bookID, page: page, name: bookmarkName, quote: bookmarkQuote)
            bookmarkName = ""
            bookmarkQuote = ""
            panel = nil
        } catch { actionError = error.localizedDescription }
    }
}

// Only visible and nearby pages start requests. A fixed placeholder keeps the
// unloaded page range scrollable without fetching the entire book.
private struct ReaderPage: View {
    @Environment(\.kitabimLanguage) private var lang
    let bookID: String
    let number: Int
    let fontSize: CGFloat
    let account: String?
    @concurrent private static func parse(_ result: APIValue, offset: Int) async -> [BookBlock] {
        BookBlock.parse(result["text"].text, toc: result["isToc"].flag, offset: offset)
    }

    let current: Bool
    let offset: Int
    let limit: Int
    let jump: (Int) -> Void
    @State private var blocks: [BookBlock]?
    @State private var display = ""
    @State private var error: String?
    @State private var retry = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let blocks {
                BookMarkdown(blocks: blocks, size: fontSize, bookID: bookID, limit: limit, jump: jump).textSelection(.enabled)
            } else if let error {
                Text(lang.label(error)).foregroundStyle(.red)
                Button(lang.label("قايتا سىناش")) { retry += 1 }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 520)
            }
            Text(verbatim: "\(display.isEmpty ? String(number) : display)-\(lang.label("بەت"))")
                .font(KitabimStyle.font(14)).foregroundStyle(KitabimStyle.blue)
                .padding(.horizontal, 14).padding(.vertical, 6)
                .background(KitabimStyle.blue.opacity(0.09), in: Capsule())
                .frame(maxWidth: .infinity)
            Divider()
        }
        .padding(.leading, 18).padding(.trailing, 52).padding(.vertical, 16)
        .task(id: "\(account ?? "guest")|\(retry)") {
            guard blocks == nil else { return }
            error = nil
            do {
                try await Task.sleep(for: .milliseconds(60))
                guard NativeServices.validID(bookID) else { throw ConnectionError.invalidResponse }
                let result = try await NativeServices.value("books/\(bookID)/pages/\(number)")
                try Task.checkCancellation()
                display = result["displayPageNumber"].text
                let parsed = await Self.parse(result, offset: offset)
                try Task.checkCancellation()
                blocks = parsed
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
        .task(id: current && blocks != nil && account != nil) {
            guard current, blocks != nil, account != nil else { return }
            do {
                try await Task.sleep(for: .milliseconds(1500))
                try await NativeServices.progress(bookID, page: number)
            } catch { /* A progress sync failure must not interrupt reading. */ }
        }
    }
}

private struct LibraryCategories: View {
    @Environment(\.kitabimLanguage) private var lang
    let items: [APIValue]
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var alphabetical = false

    private var visible: [APIValue] {
        let key = lang.input(query).trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = items.filter { key.isEmpty || lang.categoryName($0.categoryName).localizedCaseInsensitiveContains(key) || $0.categoryName.localizedCaseInsensitiveContains(key) }
        return filtered.sorted { a, b in
            if !alphabetical, a["count"].int != b["count"].int { return (a["count"].int ?? 0) > (b["count"].int ?? 0) }
            return lang.categoryName(a.categoryName).compare(lang.categoryName(b.categoryName), locale: Locale(identifier: lang.rawValue)) == .orderedAscending
        }
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                HStack {
                    Text(lang.label("بارلىق تۈرلەر")).font(KitabimStyle.font(22).bold())
                    Text("\(items.count) \(lang.label("تۈرلەر"))").font(KitabimStyle.font(14)).foregroundStyle(.secondary)
                    Spacer()
                    Button(lang.label("تاقاش")) { dismiss() }
                }
                ReferenceSearch(prompt: "تۈر نامى بويىچە ئىزدەش...", text: $query)
                HStack {
                    sortButton("كىتاب سانى", false)
                    sortButton("ئېلىپبە", true)
                }
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                        option("", nil)
                        ForEach(visible, id: \.categoryName) { item in option(item.categoryName, item["count"].int) }
                    }
                    if visible.isEmpty { Text(lang.label("نەتىجە يوق")).padding() }
                }.scrollDismissesKeyboard(.immediately)
            }.padding().padding(.top, 10).background { KitabimBackground() }
        }.font(KitabimStyle.font(16))
    }
    private func sortButton(_ title: String, _ value: Bool) -> some View {
        Button { alphabetical = value } label: {
            Text(lang.label(title)).frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(alphabetical == value ? Color.white : Color.primary)
                .background(alphabetical == value ? KitabimStyle.blue : Color.secondary.opacity(0.1), in: Capsule())
        }.buttonStyle(.plain)
    }
    private func option(_ name: String, _ count: Int?) -> some View {
        Button { selection = name; dismiss() } label: {
            HStack(spacing: 6) {
                Text(name.isEmpty ? lang.label("ھەممىسى") : lang.categoryName(name)).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let count { Text(String(count)).font(.caption).foregroundStyle(.secondary) }
                if name == selection { Image(systemName: "checkmark").foregroundStyle(KitabimStyle.blue) }
            }.padding(.horizontal, 10).frame(minHeight: 52)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(KitabimStyle.blue.opacity(selection == name ? 1 : 0.12)))
        }.buttonStyle(.plain)
    }
}
private extension APIValue {
    var categoryName: String { self["name"].text }
}
