import SwiftUI

struct KitabimHomeView: View {
    @Environment(\.kitabimLanguage) private var lang
    @Binding var mode: KitabimMode
    @Binding var query: String
    let submit: () -> Void
    // Supply real recent questions from your service; nil uses an explicitly labelled snapshot.
    var recentQuestions: [String]? = nil
    var liveProverb: String? = nil
    var selectFeatured: ((String) -> Void)? = nil
    @AppStorage("kitabim_last_dictionary_tab") private var lastSource = KitabimMode.dictionary.rawValue
    private var searchQuery: String { mode == .english ? query : lang.input(query) }
    @State private var rotation = 0
    @FocusState private var inputFocused: Bool
    @StateObject private var searchStore = KitabimSearchStore()
    @State private var searchRevision = 0
    private struct SearchKey: Hashable {
        let mode: KitabimMode
        let query: String
        let revision: Int
    }
    private var searchKey: SearchKey { SearchKey(mode: mode, query: searchQuery, revision: searchRevision) }
    private func performSearch() {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        inputFocused = false
        if mode == .question { submit() }
        else { searchRevision += 1 }
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let proverbs = [
        "قۇياش زېمىننى يورۇتار، بىلىم كۆڭۈلنى (يورۇتار).",
        "ئەقىل — توزۇماس تون، بىلىم — تۈگىمەس كان.",
        "ئىشلەتمىگەن بىلىم — يەپ سىڭدۈرمىگەن تاماق"
    ]
    private var questions: [String] {
        recentQuestions ?? ["توغلۇق تۆمۈر مەقبەرىسى قەيەردە؟", "سۇلتان سەئىدخاننىڭ دادىسى كىم؟", "قۇرئاندا مەريەم ھەققىدە قانداق ئايەتلەر بار؟"]
    }
    private var searching: Bool {
        let count = query.trimmingCharacters(in: .whitespacesAndNewlines).count
        return count >= (mode == .book ? 3 : 1)
    }

    private var hero: some View {
        VStack(spacing: searching ? 12 : 24) {
            Text(lang.string("app.tagline").uppercased())
                .font(lang == .ug ? KitabimStyle.font(13).bold() : .system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18).padding(.vertical, 9)
                .background(KitabimStyle.blue, in: Capsule())
                .shadow(color: KitabimStyle.blue.opacity(0.18), radius: 12, y: 8)
            KitabimWordmark(size: searching ? 24 : 36)
            Text(lang.display(liveProverb?.isEmpty == false ? liveProverb! : proverbs[rotation % proverbs.count]))
                .font(KitabimStyle.font(searching ? 15 : 20))
                .multilineTextAlignment(.center)
                .frame(minHeight: searching ? 30 : 54)
                .opacity(searching ? 0.65 : 1)
        }
        .scaleEffect(searching ? 0.75 : 1)
        .opacity(searching ? 0.7 : 1)
        .padding(.top, searching ? 16 : 32).padding(.horizontal, 16)
        .animation(reduceMotion ? nil : .easeInOut(duration: 1), value: searching)
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 0) {
                    hero
                    VStack(spacing: 14) {
                        ScrollViewReader { proxy in
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 4) {
                                    ForEach(KitabimMode.homeTabs) { item in
                                        Button { mode = item == .dictionary ? .savedSource(lastSource) : item } label: {
                                            Text(lang.string("home.tabs." + item.translationKey))
                                                .font(lang == .ug ? KitabimStyle.font(15).bold() : .system(size: 14, weight: .bold))
                                                .fixedSize()
                                                .padding(.horizontal, 12).frame(minHeight: 42)
                                                .foregroundStyle(mode.homeTab == item ? Color.white : Color.primary.opacity(0.85))
                                                .background(mode.homeTab == item ? KitabimStyle.blue : Color(uiColor: .systemBackground),
                                                            in: UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12))
                                                .overlay {
                                                    UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12)
                                                        .strokeBorder(KitabimStyle.blue.opacity(mode.homeTab == item ? 1 : 0.3))
                                                }
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityAddTraits(mode.homeTab == item ? .isSelected : [])
                                        .id(item)
                                    }
                                }
                            }
                            .onAppear { proxy.scrollTo(mode.homeTab, anchor: .center) }
                            .onChange(of: mode) {
                                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                                    proxy.scrollTo(mode.homeTab, anchor: .center)
                                }
                            }
                        }
                        HStack(spacing: 10) {
                            if mode.homeTab == .dictionary {
                                DictionaryScopeButton(selection: mode) { source in
                                    lastSource = source.rawValue
                                    mode = source
                                    inputFocused = true
                                }
                                Divider().frame(height: 24)
                            } else {
                                Button(action: performSearch) {
                                    Image(systemName: mode == .question ? "desktopcomputer" : "magnifyingglass")
                                        .frame(width: 36, height: 44)
                                }
                                .accessibilityLabel(lang.label(mode == .question ? "سوئال" : "ئىزدەش"))
                            }
                            TextField(lang.string("home.placeholders." + mode.translationKey), text: $query)
                                .font(KitabimStyle.font(16))
                                .focused($inputFocused)
                                .multilineTextAlignment(.leading)
                                .submitLabel(mode == .question ? .send : .search)
                                .onSubmit(performSearch)
                                .environment(\.layoutDirection, mode == .english ? .leftToRight : lang.direction)
                            if !query.isEmpty {
                                Button { query = ""; inputFocused = true } label: {
                                    Image(systemName: "xmark").foregroundStyle(.secondary)
                                        .frame(width: 44, height: 44)
                                }.accessibilityLabel(lang.label("تېكىستنى تازىلاش"))
                            }
                        }
                        .kitabimInput()
                        if mode != .question && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            KitabimSearchResultsView(store: searchStore, mode: mode, query: query) {
                                searchRevision += 1
                            }
                            .id(searchKey)
                        } else if mode == .question && searching {
                            Text(lang.string("home.pressReturnToChat"))
                                .font(.subheadline).foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        } else {
                        VStack(spacing: 10) {
                            Text(lang.string("home.recentQuestions")).font(KitabimStyle.font(13))
                            if !questions.isEmpty {
                                Button {
                                    query = questions[rotation % questions.count]
                                    mode = .question
                                    selectFeatured?(query)
                                } label: {
                                    Text(lang.display(questions[rotation % questions.count]))
                                        .font(KitabimStyle.font(15)).multilineTextAlignment(.center)
                                }.buttonStyle(.plain)
                            }
                            if recentQuestions == nil {
                                Text(lang.label("تور بەتتىن ئېلىنغان مىساللار · 2026-11-24"))
                                    .font(KitabimStyle.font(11))
                            }
                        }
                        .foregroundStyle(.secondary).padding(.top, 14)
                        }
                    }
                    .padding(.horizontal, 16).padding(.top, 20)
                    Spacer(minLength: 60)
                    KitabimFooter()
                }
                .frame(minHeight: geometry.size.height)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .task(id: searchKey) {
            await searchStore.search(mode: mode, query: searchQuery)
        }
        .task {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 8_000_000_000) }
                catch { return }
                rotation += 1
            }
        }
    }
}

private struct KitabimFooter: View {
    @Environment(\.kitabimLanguage) private var lang
    var body: some View {
        VStack(spacing: 20) {
            Divider()
            Text("© \(String(Calendar.current.component(.year, from: Date()))) Kitabim.AI — \(lang.string("app.footer.copyright"))")
                .font(KitabimStyle.font(11)).multilineTextAlignment(.center)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { supporters; donation }
                VStack(spacing: 16) { supporters; donation }
            }
            Link(lang.label("ئالاقىلىشىڭ: contact@kitabim.ai"), destination: URL(string: "mailto:contact@kitabim.ai")!)
                .font(KitabimStyle.font(12))
        }
        .foregroundStyle(.secondary).padding(.bottom, 24).padding(.horizontal, 16)
    }
    private var supporters: some View {
        HStack(spacing: 12) {
            Text(lang.label("قوللىغۇچىلار:")).font(KitabimStyle.font(12))
            supporter("Dallas Uyghur Community", image: "https://kitabim.ai/duc-logo.png", link: "https://www.dallasuyghurcommunity.org")
            supporter("Uyghur Projects Foundation", image: "https://uyghursfoundation.org/en/wp-content/uploads/2021/07/upf-150x150.jpg", link: "https://uyghursfoundation.org")
        }
    }
    private var donation: some View {
        Link(destination: KitabimStyle.donate) {
            Label(lang.label("ئىئانە قىلىڭ"), systemImage: "heart.fill")
                .font(KitabimStyle.font(13)).foregroundStyle(.white)
                .padding(.horizontal, 15).padding(.vertical, 9)
                .background(Color(red: 0.85, green: 0.18, blue: 0.31), in: Capsule())
        }
    }
    private func supporter(_ title: String, image: String, link: String) -> some View {
        Link(destination: URL(string: link)!) {
            AsyncImage(url: URL(string: image)) { phase in
                if let image = phase.image { image.resizable().scaledToFit() }
                else { Image(systemName: "globe").resizable().scaledToFit().padding(8) }
            }
            .frame(width: 40, height: 40).clipShape(Circle())
        }.accessibilityLabel(title)
    }
}

private struct DictionaryScopeButton: View {
    @Environment(\.kitabimLanguage) private var lang
    let selection: KitabimMode
    let select: (KitabimMode) -> Void
    @State private var open = false
    private func title(_ item: KitabimMode) -> String {
        lang.string(item == .dictionary ? "home.dictionaryMenu.labels.dictionary" : "home.tabs." + item.translationKey)
    }
    private func icon(_ item: KitabimMode) -> String {
        switch item {
        case .name: "person.2"
        case .synonym: "arrow.left.arrow.right"
        case .spelling: "checkmark.circle"
        case .english: "character.book.closed"
        default: "book.closed"
        }
    }
    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: icon(selection))
                Image(systemName: "chevron.down").font(.caption)
            }.padding(10).background(KitabimStyle.blue.opacity(0.12), in: Capsule())
                .frame(minHeight: 44)
        }
        .accessibilityLabel(lang.string("home.dictionaryMenu.selectLabel"))
        .accessibilityValue(title(selection))
        .popover(isPresented: $open) {
            VStack(alignment: .leading, spacing: 4) {
                Text(lang.string("home.dictionaryMenu.title")).font(.caption).foregroundStyle(.secondary).padding(8)
                ForEach(KitabimMode.dictionarySources) { item in
                    Button {
                        open = false
                        select(item)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: icon(item)).frame(width: 24)
                            VStack(alignment: .leading) {
                                Text(title(item)).font(KitabimStyle.font(15))
                                let key = item == .spelling ? "spell-check" : item == .english ? "en-ug" : item.translationKey
                                Text(lang.string("home.dictionaryMenu.descriptions." + key))
                                    .font(KitabimStyle.font(12)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if item == selection { Image(systemName: "checkmark") }
                        }.padding(8).frame(minHeight: 48).contentShape(Rectangle())
                            .background(KitabimStyle.blue.opacity(item == selection ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(.plain).accessibilityAddTraits(item == selection ? .isSelected : [])
                }
            }.padding(10).frame(idealWidth: 282).presentationCompactAdaptation(.popover)
        }
    }
}
