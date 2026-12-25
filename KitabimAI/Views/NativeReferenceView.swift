import SwiftUI

struct ReferenceSearch: View {
    @Environment(\.kitabimLanguage) private var lang
    let prompt: String
    @Binding var text: String
    var virtual: Binding<Bool>? = nil
    var english = false
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 18, weight: .semibold))
                .foregroundStyle(KitabimStyle.blue).accessibilityHidden(true)
            TextField(lang.label(prompt), text: $text)
                .font(KitabimStyle.font(16)).focused($focused)
                .autocorrectionDisabled().textInputAutocapitalization(.never)
                .environment(\.layoutDirection, english ? .leftToRight : lang.direction)
                .submitLabel(.search).onSubmit { focused = false }
                .onChange(of: focused) { if focused { virtual?.wrappedValue = false } }
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .accessibilityLabel(lang.label("تېكىستنى تازىلاش"))
            }
            if let virtual {
                Button { focused = false; virtual.wrappedValue.toggle() } label: {
                    Image(systemName: virtual.wrappedValue ? "keyboard.chevron.compact.down" : "keyboard")
                        .font(.system(size: 20)).frame(width: 38, height: 44)
                }.accessibilityLabel(lang.label("ئۇيغۇرچە كۇنۇپكا تاختىسى"))
            }
        }.buttonStyle(.plain).padding(.horizontal, 16).frame(minHeight: 52)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(KitabimStyle.blue.opacity(focused ? 1 : 0.14), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.04), radius: 2, y: 2)
    }
}

private struct UyghurKeyboard: View {
    @Environment(\.kitabimLanguage) private var lang
    @Binding var text: String
    @Binding var visible: Bool
    private var keys: [[String]] {
        switch lang {
        case .uly:
            return [
                ["ë", "ö", "ü", "ch", "sh", "gh", "ng", "zh", "'"],
                ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
                ["a", "s", "d", "f", "g", "h", "j", "k", "l", ";"],
                ["z", "x", "b", "n", "m", ",", "?", "-"]
            ]
        case .cyr:
            return [
                ["ә", "ғ", "җ", "қ", "ң", "ө", "ү", "һ", "я", "ю", "ъ"],
                ["й", "ц", "у", "к", "е", "н", "г", "ш", "щ", "з", "х"],
                ["ф", "ы", "в", "а", "п", "р", "о", "л", "д", "ж", "э"],
                ["ч", "с", "м", "и", "т", "ь", "б", ",", "?"]
            ]
        default: return NativeCatalog.keyboard.map { $0.map(String.init) }
        }
    }
    var body: some View {
        VStack(spacing: 6) {
            ForEach(keys, id: \.self) { row in
                HStack(spacing: 4) {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, character in
                        Button { text += character } label: {
                            Text(character).font(KitabimStyle.font(22)).frame(maxWidth: .infinity, minHeight: 42)
                                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 7))
                        }
                    }
                }
            }
            HStack {
                Button { text = "" } label: { Image(systemName: "trash").frame(width: 44, height: 44) }.accessibilityLabel(lang.label("تازىلاش"))
                Button { text += " " } label: {
                    Text(lang.label("بوشلۇق")).frame(maxWidth: .infinity, minHeight: 42).background(.background, in: RoundedRectangle(cornerRadius: 8))
                }
                Button { if !text.isEmpty { text.removeLast() } } label: { Image(systemName: "delete.backward").frame(width: 46, height: 44) }
                    .accessibilityLabel(lang.label("ئۆچۈرۈش"))
                Button { visible = false } label: {
                    Image(systemName: "keyboard.chevron.compact.down").frame(width: 48, height: 44)
                }.accessibilityLabel(lang.label("تاقاش"))
            }
        }.buttonStyle(.plain).padding(8).background(.regularMaterial).environment(\.layoutDirection, .leftToRight)
    }
}

struct NativeReferenceView: View {
    @Environment(\.kitabimLanguage) private var lang
    @State private var mode: KitabimMode
    @State private var query = ""
    @State private var group = ""
    @State private var groups: [APIValue] = []
    @State private var rows: [KitabimResultRow] = []
    @State private var total: Int?
    @State private var error: String?
    @State private var loading = false
    @State private var generation = UUID()
    @State private var consumed = 0
    @State private var pending: [KitabimResultRow] = []
    @State private var hasMore = false
    @State private var verse = 0
    @State private var virtual = false
    private let blue = Color(red: 3/255, green: 105/255, blue: 161/255)
    init(initialMode: KitabimMode = .dictionary) {
        _mode = State(initialValue: initialMode)
        _group = State(initialValue: initialMode == .quran ? "1" : "")
    }
    private typealias DictionaryTab = (mode: KitabimMode, title: String, icon: String, path: String, prompt: String, unit: String)
    private let modes: [DictionaryTab] = [
        (.dictionary, "ئىزاھلىق لۇغەت", "character.book.closed", "dictionary", "ئىزاھلىق لۇغەتتىن ئىزدەڭ...", "سۆز"),
        (.proverb, "ماقال-تەمسىللەر", "quote.bubble", "proverbs", "ماقال-تەمسىللەردىن ئىزدەڭ...", "ماقال-تەمسىل"),
        (.history, "تارىخ لۇغىتى", "scroll", "history-dictionary", "تارىخ لۇغىتىدىن ئىزدەڭ...", "ئاتالغۇ"),
        (.name, "كىشى ئىسىملىرى", "person", "names-dictionary", "كىشى ئىسىملىرىنى ئىزدەڭ...", "ئىسىم"),
        (.english, "ئىنگلىزچە-ئۇيغۇرچە", "globe", "english-uyghur-dictionary", "ئىنگلىزچە سۆز ئىزدەڭ...", "ئاتالغۇ"),
        (.synonym, "مەنىداش سۆزلەر", "arrow.left.arrow.right", "synonyms", "مەنىداش سۆز ئىزدەڭ...", "سۆز"),
        (.spelling, "ئىملا لۇغىتى", "checkmark.circle", "spell-check/words", "سۆز ئىزدەش...", "سۆز")
    ]
    private var current: DictionaryTab {
        modes.first { $0.mode == mode } ?? (.quran, "قۇرئان كەرىم", "book", "quran", "ھالقىلىق سۆز بويىچە ئىزدەش...", "ئايەت")
    }
    private var path: String { current.path }
    private var keyword: String { (mode == .english ? query : lang.input(query)).trimmingCharacters(in: .whitespacesAndNewlines) }
    private var visibleRows: [KitabimResultRow] {
        mode == .quran && verse != 0 && keyword.isEmpty ? rows.filter { $0.ayah == verse } : rows
    }
    private func dismissInput() {
        virtual = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
    @Environment(\.horizontalSizeClass) private var widthClass
    private var tabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(modes, id: \.0) { tab in
                    let active = tab.mode == mode
                    Button {
                        guard !active else { return }
                        dismissInput(); query = ""; group = ""; mode = tab.mode
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: tab.icon).font(.system(size: 16))
                            if widthClass == .regular { Text(lang.label(tab.title)).font(KitabimStyle.font(14)) }
                        }.padding(.horizontal, 10).frame(minWidth: 44, minHeight: active ? 48 : 44)
                            .foregroundStyle(active ? Color.white : Color.primary)
                            .background(active ? blue : Color(uiColor: .secondarySystemGroupedBackground),
                                        in: UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12))
                    }.buttonStyle(.plain).accessibilityLabel(Text(lang.label(tab.title))).accessibilityAddTraits(active ? .isSelected : [])
                }
            }
        }.overlay(alignment: .bottom) { Divider() }
    }
    private var letters: some View {
        let alphabet = mode == .english ? "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map { String($0) } : NativeCatalog.alphabet
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 39), spacing: 6)], spacing: 6) {
            ForEach([""] + alphabet, id: \.self) { letter in
                Button { dismissInput(); group = letter } label: {
                    Text(letter.isEmpty ? lang.label("ھەممىسى") : lang.display(letter)).font(KitabimStyle.font(letter.isEmpty ? 12 : 17))
                        .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(letter == group ? Color.white : Color.primary)
                        .background(letter == group ? blue : Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain).accessibilityAddTraits(letter == group ? .isSelected : [])
            }
        }
    }
    private var quranHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: "book").font(.system(size: 19, weight: .semibold)).frame(width: 40, height: 40)
                .foregroundStyle(.white).background(blue, in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 8) {
                Text(lang.label("قۇرئان كەرىم")).font(KitabimStyle.font(22).bold()).accessibilityAddTraits(.isHeader)
                Text(lang.label("قۇرئان كەرىمنىڭ ئۇيغۇرچە، ئەرەبچە ۋە ئىنگلىزچە تەرجىمىسى"))
                    .font(KitabimStyle.font(13)).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 12).onTapGesture { dismissInput() }
    }
    private var quranFilters: some View {
        let surahs = groups.map { item in
            let id = item["surah"].text
            let name = item["surah_name_ug"].text
            return (id, "\(id). \(name)" + (name.hasSuffix("سۈرىسى") ? "" : " سۈرىسى"))
        }
        let verses = [(0, "ھەممە ئايەت")] + rows.compactMap(\.ayah).map { ($0, "\($0)-\(lang.label("ئايەت"))") }
        return HStack(spacing: 12) {
            KitabimDropdown(label: "سۈرە تاللاڭ", selection: $group, options: surahs)
            KitabimDropdown(label: "ئايەت تاللاڭ", selection: $verse, options: verses).disabled(loading || verses.count < 2)
        }
    }
    private func quranTarget(_ offset: Int) -> (label: String, surah: String, ayah: Int)? {
        if verse > 0 {
            let number = verse + offset
            guard number > 0, rows.contains(where: { $0.ayah == number }) else { return nil }
            return ("\(number)-\(lang.label("ئايەت"))", group, number)
        }
        guard let current = Int(group),
              let item = groups.first(where: { Int($0["surah"].text) == current + offset }) else { return nil }
        let id = item["surah"].text
        return ("\(id). \(item["surah_name_ug"].text)", id, 0)
    }

    private func quranButton(_ offset: Int) -> some View {
        let previous = offset < 0
        let target = quranTarget(offset)
        let label = target?.label ?? (previous ? "ئالدىنقى" : "كېيىنكى")
        return Button {
            guard let target else { return }
            dismissInput()
            verse = target.ayah
            group = target.surah
        } label: {
            HStack(spacing: 8) {
                if previous { Image(systemName: "chevron.backward") }
                Text(verbatim: lang.label(label)).font(KitabimStyle.font(16)).multilineTextAlignment(.center)
                if !previous { Image(systemName: "chevron.forward") }
            }
            .foregroundStyle(blue)
            .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 50)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.06), radius: 3, y: 2)
        }.buttonStyle(.plain).disabled(target == nil).opacity(target == nil ? 0.3 : 1)
    }

    private func result(_ row: KitabimResultRow) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if row.arabic != nil { QuranVerse(row: row) }
            else {
                Text(lang.display(row.title)).font(lang == .ug ? KitabimStyle.font(20, relativeTo: .title3).bold() : .headline.bold())
                    .environment(\.layoutDirection, row.titleIsEnglish ? .leftToRight : lang.direction)
            }
            if !row.detail.isEmpty {
                if mode == .quran {
                    Text(lang.display(row.detail)).lineSpacing(6)
                } else {
                    DictionaryDefinition(text: row.detail)
                }
            }
            if let english = row.english {
                Text(english).font(.system(size: 15)).foregroundStyle(.secondary).lineSpacing(5)
                    .frame(maxWidth: .infinity, alignment: .leading).environment(\.layoutDirection, .leftToRight)
            }
            if row.arabic != nil {
                Divider()
                let caption = lang == .en && row.surah != nil && row.ayah != nil
                    ? "Surah \(row.surah ?? 0) · Ayah \(row.ayah ?? 0)"
                    : lang.display(row.verseCaption)
                Text(verbatim: caption).font(KitabimStyle.font(13)).foregroundStyle(KitabimStyle.blue)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(blue.opacity(0.09), in: Capsule())
                    .overlay(Capsule().stroke(blue.opacity(0.2)))
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding()
            .kitabimResultSurface().textSelection(.enabled)
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if mode == .quran { quranHeader; Divider() } else { tabs }
                ReferenceSearch(prompt: current.prompt, text: $query,
                                virtual: mode == .english || mode == .quran ? nil : $virtual, english: mode == .english)
                if mode == .quran {
                    if keyword.isEmpty { quranFilters }
                    if !loading {
                        HStack {
                            Spacer()
                            Label("\(visibleRows.count) \(lang.label("ئايەت"))", systemImage: "number")
                                .font(KitabimStyle.font(14)).foregroundStyle(KitabimStyle.blue)
                                .padding(.vertical, 8).padding(.horizontal, 14).background(blue.opacity(0.1), in: Capsule())
                        }.contentShape(Rectangle()).onTapGesture { dismissInput() }
                    }
                } else {
                    if let total {
                        Text("\(lang.label("جەمئىي")) \(NativeCatalog.count(total)) \(lang.label(current.unit))")
                            .font(KitabimStyle.font(15)).foregroundStyle(KitabimStyle.blue)
                            .onTapGesture { dismissInput() }
                    }
                    if keyword.isEmpty { letters }
                    if mode == .synonym && !keyword.isEmpty {
                        Button(lang.label("ئېنىق سۆز")) { dismissInput(); Task { await lookup() } }
                    }
                }
                ForEach(visibleRows) { row in
                    result(row).contentShape(Rectangle()).simultaneousGesture(TapGesture().onEnded { dismissInput() })
                }
                if loading { ProgressView().frame(maxWidth: .infinity) }
                else if rows.isEmpty && error == nil {
                    Text(lang.label("نەتىجە يوق")).frame(maxWidth: .infinity, minHeight: 140).contentShape(Rectangle()).onTapGesture { dismissInput() }
                }
                if mode == .quran && keyword.isEmpty && !loading && error == nil && !groups.isEmpty {
                    HStack(spacing: 14) {
                        quranButton(-1)
                        quranButton(1)
                    }.padding(.vertical, 10).environment(\.layoutDirection, lang.direction)
                }
                if hasMore && !loading && error == nil {
                    ProgressView().frame(maxWidth: .infinity)
                        .id(rows.count)
                        .onScrollVisibilityChange(threshold: 0.01) { visible in
                            if visible { Task { await load(reset: false) } }
                        }
                }
                if let error {
                    Text(lang.label(error)).foregroundStyle(.red)
                    Button(lang.label("قايتا سىناش")) { Task { await load(reset: rows.isEmpty) } }
                }
            }.padding(14)
        }
        .id(mode == .quran ? group : "")
        .scrollDismissesKeyboard(.immediately)
        .safeAreaInset(edge: .bottom) {
            if virtual { UyghurKeyboard(text: $query, visible: $virtual) }
        }
        .task(id: "\(mode.rawValue)|\(group)") {
            total = nil
            if mode == .quran { return }
            do {
                let stats = try await NativeServices.value(path + "/stats", query: filter)
                try Task.checkCancellation()
                total = stats["total_words"].int ?? stats["total_entries"].int
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
        .task(id: "\(mode.rawValue)|\(keyword)|\(group)") {
            verse = 0; rows = []; pending = []; consumed = 0; hasMore = false; loading = true
            generation = UUID()
            do {
                if !keyword.isEmpty { try await Task.sleep(for: .milliseconds(300)) }
                await load(reset: true)
            } catch {}
        }
    }
    private var filter: [URLQueryItem] {
        if group.isEmpty { return [] }
        let value = mode == .history ? NativeCatalog.historyGroups[group] ?? group : group
        return [.init(name: mode == .quran ? "surah" : "letter_group", value: value)]
    }
    private func load(reset: Bool) async {
        guard reset || (!loading && hasMore) else { return }
        if !reset && !pending.isEmpty {
            rows.append(contentsOf: pending.prefix(20))
            pending = Array(pending.dropFirst(20))
            hasMore = !pending.isEmpty
            return
        }
        let token = UUID(); generation = token
        loading = true; error = nil; defer { if generation == token { loading = false } }
        do {
            let next = reset ? 0 : consumed
            let searching = !keyword.isEmpty
            let limit = mode == .quran ? (searching ? 30 : 350) : (searching && mode == .dictionary ? 200 : 20)
            let q: [URLQueryItem] = searching
                ? [.init(name: "q", value: keyword), .init(name: "limit", value: String(limit))]
                : [.init(name: "skip", value: String(next)), .init(name: "limit", value: String(limit))] + filter
            if mode == .quran && groups.isEmpty {
                let surahs = try await NativeServices.value("quran/surahs")
                try Task.checkCancellation()
                groups = surahs.list
            }
            let bytes = try await NativeConnection.shared.send(path + (searching ? "/search" : ""), query: q)
            try Task.checkCancellation()
            guard generation == token else { return }
            // Browsing the spelling lexicon returns word rows, unlike the home spelling checker.
            let decoded = try KitabimAPI().decodeSearch(bytes, mode: mode == .spelling ? .dictionary : mode, query: keyword, page: 1).rows
            var seen = Set(reset ? [] : rows.map(\.id))
            let unique = decoded.filter { seen.insert($0.id).inserted }
            consumed = next + decoded.count
            if searching && mode == .dictionary {
                rows = Array(unique.prefix(20))
                pending = Array(unique.dropFirst(20))
                hasMore = !pending.isEmpty
            } else {
                rows = reset ? unique : rows + unique
                hasMore = mode != .quran && !searching && !unique.isEmpty && decoded.count == limit && consumed < (total ?? Int.max)
            }
        } catch { if generation == token && !Task.isCancelled { self.error = error.localizedDescription } }
    }
    private func lookup() async {
        let token = UUID(); generation = token
        loading = true; error = nil; defer { if generation == token { loading = false } }
        do {
            let value = try await NativeServices.value("synonyms/lookup", query: [.init(name: "word", value: keyword)])
            guard generation == token else { return }
            let items = value.list.isEmpty ? [value] : value.list
            rows = items.filter { !$0["word"].text.isEmpty }.map { .init(id: $0["id"].text, title: $0["word"].text, detail: $0["synonyms"].list.map(\.text).joined(separator: "، ")) }
            hasMore = false
        } catch { if generation == token { self.error = error.localizedDescription } }
    }
}

struct NativeSavedView: View {
    @Environment(\.kitabimLanguage) private var lang
    var section: NativeLibraryView.Tab? = nil
    @ObservedObject private var session = NativeSession.shared
    @State private var bookmarks: [APIValue] = []
    @State private var progress: [APIValue] = []
    @State private var destination: ReaderDestination?
    @State private var renaming: APIValue?
    @State private var newName = ""
    @State private var error: String?
    @State private var filter = ""
    @State private var fetching = true
    @State private var bookIDsWithCover: [String: String] = [:]

    @ViewBuilder private var savedRows: some View {
        let groups = NativeCatalog.bookmarkGroups(bookmarks, matching: filter)
        Section {
            HStack {
                Spacer()
                Label("\(NativeCatalog.count(bookmarks.count)) \(lang.label("خەتكۈش"))", systemImage: "bookmark")
                    .font(KitabimStyle.font(14)).foregroundStyle(KitabimStyle.blue)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(KitabimStyle.blue.opacity(0.1), in: Capsule())
            }.listRowBackground(Color.clear)
            ReferenceSearch(prompt: "خەتكۈشلېرىڭىزدىن ئىزدەڭ...", text: $filter)
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 5, leading: 2, bottom: 5, trailing: 2))
            if fetching { ProgressView().frame(maxWidth: .infinity) }
            else if groups.isEmpty && error == nil {
                VStack(spacing: 12) {
                    Image(systemName: "bookmark").font(.title).foregroundStyle(KitabimStyle.blue)
                    Text(lang.label("خەتكۈشلەر")).font(KitabimStyle.font(20).bold())
                    Text(lang.label(filter.isEmpty ? "سىز تېخى ھېچقانداق خەتكۈش قويمىدىڭىز" : "نەتىجە يوق")).foregroundStyle(.secondary)
                }.padding(.vertical, 30).frame(maxWidth: .infinity)
            }
        }.listRowSeparator(.hidden)
        ForEach(groups, id: \.bookmarkBookID) { group in
            if let first = group.first {
                Section {
                    HStack(spacing: 14) {
                        NativeCover(bookID: group.bookmarkBookID, value: bookIDsWithCover[group.bookmarkBookID])
                            .frame(width: 58, height: 82)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(lang.bookTitle(first)).font(KitabimStyle.font(18).bold())
                            Text("\(group.count) \(lang.label("خەتكۈش"))").foregroundStyle(.secondary).font(KitabimStyle.font(14))
                        }
                    }
                    ForEach(group, id: \.selfID) { item in
                        Button {
                            destination = .init(bookID: group.bookmarkBookID, page: item["pageNumber"].int ?? 1)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(item["name"].text).foregroundStyle(.primary)
                                    Spacer()
                                    Text("\(item["pageNumber"].text)-\(lang.label("بەت"))").foregroundStyle(KitabimStyle.blue)
                                }
                                if !item["quoteText"].text.isEmpty {
                                    Text(lang.display(item["quoteText"].text)).font(KitabimStyle.font(15)).foregroundStyle(.secondary)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        .swipeActions {
                            Button(role: .destructive) { Task { await change(item, delete: true) } } label: { Label(lang.label("ئۆچۈرۈش"), systemImage: "trash") }
                            Button { renaming = item; newName = item["name"].text } label: { Label(lang.label("تەھرىرلەش"), systemImage: "pencil") }
                        }
                    }
                }
            }
        }
    }
    var body: some View {
        Group {
            if session.user == nil { NativeSignInView() }
            else {
                List {
                    if section != .saved {
                        Section("داۋاملاشتۇرۇش") {
                            ForEach(progress, id: \.selfID) { item in
                                Button { destination = .init(bookID: item["bookId"].text, page: item["pageNumber"].int ?? 1) } label: {
                                    HStack { NativeCover(bookID: item["bookId"].text, value: item["bookCoverUrl"].text).frame(width: 40, height: 60); Text(lang.bookTitle(item)); Text(item["pageNumber"].text) }
                                }
                            }
                        }
                    }
                    if section != .reading { savedRows }
                    if let error { Text(lang.label(error)).foregroundStyle(.red) }
                }.scrollContentBackground(.hidden).scrollDismissesKeyboard(.interactively)
                    .refreshable { await load() }
            }
        }.task(id: session.user?.id) {
            bookmarks = []; progress = []; filter = ""; bookIDsWithCover = [:]
            if session.user != nil { await load() }
        }
        .fullScreenCover(item: $destination) { NativeReaderView(bookID: $0.bookID, initialPage: $0.page, resume: false) }
        .alert(lang.label("خەتكۈچ نامى"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(lang.label("نامى"), text: $newName)
            Button(lang.label("ساقلاش")) { if let item = renaming { Task { await change(item, delete: false) } } }
            Button(lang.label("بىكار قىلىش"), role: .cancel) { renaming = nil }
        }
    }
    private func load() async {
        fetching = true; error = nil
        defer { fetching = false }
        do {
            let saved = try await NativeServices.value("bookmarks/")["bookmarks"].list
            try Task.checkCancellation()
            bookmarks = saved
            let reading = try await NativeServices.value("bookmarks/progress", query: [.init(name: "limit", value: "50")])["items"].list
            try Task.checkCancellation()
            progress = reading
            bookIDsWithCover = [:]
            for item in progress { bookIDsWithCover[item["bookId"].text] = item["bookCoverUrl"].text }
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
    private func change(_ item: APIValue, delete: Bool) async {
        do {
            let id = item["id"].text; guard NativeServices.validID(id) else { throw ConnectionError.invalidResponse }
            _ = try await NativeServices.value("bookmarks/\(id)", method: delete ? "DELETE" : "PATCH", body: delete ? nil : ["name": .string(newName)])
            renaming = nil; await load()
        } catch { self.error = error.localizedDescription }
    }
}

private extension Array where Element == APIValue {
    var bookmarkBookID: String { first?["bookId"].text ?? "" }
}
