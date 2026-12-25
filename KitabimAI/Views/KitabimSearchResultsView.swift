import SwiftUI

struct KitabimSearchResultsView: View {
    @Environment(\.kitabimLanguage) private var lang
    @ObservedObject var store: KitabimSearchStore
    let mode: KitabimMode
    let query: String
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if query.trimmingCharacters(in: .whitespacesAndNewlines).count < mode.minimumQueryLength {
                Text(lang == .en ? "Enter at least \(mode.minimumQueryLength) characters." : lang.display("كەم دېگەندە \(mode.minimumQueryLength) ھەرپ كىرگۈزۈڭ."))
                    .foregroundStyle(.secondary)
            } else if store.isLoading {
                ProgressView(lang.label("ئىزدەۋاتىدۇ...")).frame(maxWidth: .infinity)
            } else {
                if let notice = store.notice {
                    Text(lang.label(notice)).foregroundStyle(.secondary)
                }
                if !store.rows.isEmpty {
                    Text("\(store.total) \(lang.label("نەتىجە"))").font(KitabimStyle.font(12, relativeTo: .caption)).foregroundStyle(.secondary)
                    if mode == .book {
                        CatalogGrid {
                            ForEach(store.rows) { row in
                                if let id = row.bookID {
                                    CatalogBookCard(bookID: id, cover: row.coverURL, title: row.title,
                                                    author: row.detail, english: row.englishBook, pages: row.totalPages, reads: row.readCount)
                                }
                            }
                        }
                    } else {
                        LazyVStack(spacing: 16) {
                            ForEach(store.rows) { row in
                                if let bookID = row.bookID {
                                    NavigationLink {
                                        NativeReaderView(bookID: bookID, initialPage: row.pageNumber, resume: false)
                                    } label: {
                                        resultCard(row, opensBook: true)
                                    }.buttonStyle(.plain)
                                } else {
                                    resultCard(row, opensBook: false)
                                        .textSelection(.enabled)
                                }
                            }
                        }
                    }
                } else if store.hasSearched && store.error == nil && mode != .spelling {
                    Label(lang.label("نەتىجە تېپىلمىدى. باشقا سۆز بىلەن سىناڭ."), systemImage: "magnifyingglass")
                        .foregroundStyle(.secondary)
                }
                if let error = store.error {
                    Text(lang.label(error)).foregroundStyle(.red).accessibilityIdentifier("search.error")
                    Button(lang.label("قايتا سىناڭ")) {
                        if store.rows.isEmpty { retry() }
                        else { Task { await store.loadMore() } }
                    }.buttonStyle(.bordered)
                }
                if store.hasMore {
                    Button {
                        Task { await store.loadMore() }
                    } label: {
                        if store.isLoadingMore { ProgressView() }
                        else { Text(lang.label("تېخىمۇ كۆپ")) }
                    }.buttonStyle(.bordered).disabled(store.isLoadingMore)
                }
            }
        }
        .font(KitabimStyle.font(16))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("search.results")
    }

    private func resultText(_ value: String) -> Text {
        let value = lang.display(value)
        let term = lang.display(lang.input(query)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard mode == .content, !term.isEmpty else { return Text(verbatim: value) }
        var text = AttributedString(value)
        var start = value.startIndex
        while let match = value.range(of: term, options: .caseInsensitive, range: start..<value.endIndex) {
            guard match.upperBound > start else { break }
            if let range = Range(match, in: text) {
                text[range].backgroundColor = Color(red: 1, green: 0.90, blue: 0.53)
                text[range].foregroundColor = Color.black
            }
            start = match.upperBound
        }
        return Text(text)
    }

    private func resultCard(_ row: KitabimResultRow, opensBook: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                resultText(lang.preferred(row.title, english: row.englishBook.title)).font(lang == .ug ? KitabimStyle.font(19).bold() : .headline.bold())
                    .environment(\.layoutDirection, row.titleIsEnglish ? .leftToRight : lang.direction)
                    .frame(maxWidth: .infinity, alignment: row.titleIsEnglish ? .trailing : .leading)
                if opensBook, let id = row.bookID { NativeCover(bookID: id, value: row.coverURL).frame(width: 66, height: 94) }
            }
            if let badge = row.badge { Text(badge).font(KitabimStyle.font(12, relativeTo: .caption)).foregroundStyle(.secondary) }
            if row.arabic != nil { QuranVerse(row: row, compact: true) }
            if !row.detail.isEmpty {
                if mode == .content || mode == .quran {
                    resultText(lang.display(row.detail)).lineSpacing(5).foregroundStyle(.secondary)
                } else {
                    DictionaryDefinition(text: row.detail)
                }
            }
            if let english = row.english {
                Text(english).font(.body).environment(\.layoutDirection, .leftToRight)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .kitabimResultSurface()
    }
}


struct CatalogGrid<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder let content: () -> Content

    var body: some View {
        let column = GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 260 : 145, maximum: typeSize.isAccessibilitySize ? 420 : 220), spacing: 12)
        LazyVGrid(columns: [column], spacing: 22, content: content)
    }
}

struct CatalogBookCard: View {
    @Environment(\.kitabimLanguage) private var lang
    let bookID: String
    let cover: String?
    let title: String
    let author: String
    var english = EnglishBookMetadata()
    let pages: Int?
    let reads: Int?
    @ScaledMetric(relativeTo: .body) private var countHeight: CGFloat = 20
    @State private var preview = false
    @State private var reading = false
    @State private var chat = false
    @State private var hovering = false
    @State private var pinned = false
    @State private var saved = false

    var body: some View {
        Button { pinned = false; preview = true } label: { face }
            .buttonStyle(.plain)
            .overlay(alignment: .topTrailing) {
                Button { pinned.toggle() } label: {
                    Image(systemName: pinned ? "xmark" : "ellipsis")
                        .font(.system(size: 16, weight: .bold)).frame(width: 32, height: 32)
                        .background(.regularMaterial, in: Circle()).frame(width: 44, height: 44)
                }.buttonStyle(.plain).padding(9).accessibilityLabel(lang.label("كىتاب تاللانمىلىرى"))
            }
            .overlay {
                if hovering || pinned {
                    HStack(spacing: 0) {
                        Button { pinned = false; reading = true } label: {
                            Image(systemName: "book").frame(width: 44, height: 44)
                        }.accessibilityLabel(lang.label("ئوقۇش"))
                        Button { pinned = false; chat = true } label: {
                            NativeMenuIcon(name: "bot", size: 21).frame(width: 44, height: 44)
                        }.accessibilityLabel(lang.label("زېرەكچاق"))
                        BookSaveButton(bookID: bookID, title: title, saved: $saved)
                    }.environment(\.layoutDirection, lang.direction)
                        .foregroundStyle(.white).buttonStyle(.plain)
                        .background(KitabimStyle.blue, in: Capsule()).shadow(radius: 5)
                }
            }
            .onHover { hovering = $0 }
            .onDisappear { hovering = false; pinned = false }
            .sheet(isPresented: $preview) {
                BookPreview(bookID: bookID, title: title, author: author, english: english, cover: cover, saved: $saved)
            }
            .sheet(isPresented: $chat) {
                NativeChatView(bookID: bookID).environment(\.layoutDirection, lang.direction)
            }
            .fullScreenCover(isPresented: $reading) { NativeReaderView(bookID: bookID) }
    }

    private var face: some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.clear.aspectRatio(5.0 / 7.0, contentMode: .fit)
                .overlay { NativeCover(bookID: bookID, value: cover, style: .grid) }
            Text(lang.bookTitle(title, english)).font(lang == .ug ? KitabimStyle.font(15).bold() : .subheadline.bold()).lineLimit(2, reservesSpace: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            writer.frame(maxWidth: .infinity, alignment: .leading)
            counts.lineLimit(1).minimumScaleFactor(0.75).frame(height: countHeight)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .multilineTextAlignment(.leading).padding(10)
        .kitabimResultSurface()
    }

    private var writer: some View {
        Text(lang.bookAuthor(author, english)).font(KitabimStyle.font(12)).foregroundStyle(KitabimStyle.blue).lineLimit(1, reservesSpace: true)
    }

    private var counts: some View {
        HStack(spacing: 6) {
            if let reads, reads > 0 {
                HStack(spacing: 3) {
                    Image(systemName: "eye")
                    Text("\(reads)")
                }.accessibilityElement(children: .ignore).accessibilityLabel("\(reads) \(lang.label("قېتىم ئوقۇلدى"))")
            }
            Text(pages.map { "\($0) \(lang.label("بەت"))" } ?? " ").lineLimit(1, reservesSpace: true)
        }.font(KitabimStyle.font(11)).foregroundStyle(.secondary)
    }
}
