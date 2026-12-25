import SwiftUI

struct ChatView: View {
    var onSearch: ((KitabimSearchRequest) -> Void)? = nil
    var recentQuestions: [String]? = nil
    @ObservedObject private var session = NativeSession.shared
    @AppStorage("kitabim.native.darkMode") private var dark = false
    @State private var libraryTab: NativeLibraryView.Tab = .showcase
    @AppStorage(KitabimLanguage.preference) private var language: KitabimLanguage = .ug
    @State private var screen = 0
    @State private var homeID = UUID()
    @State private var chatID = UUID()
    @State private var graphFull = false
    @State private var menuOpen = false
    @State private var mode: KitabimMode = .question
    @State private var query = ""
    @State private var chatQuestion = ""
    @State private var featured: [APIValue] = []
    @State private var selectedSample: APIValue?
    @State private var proverb: String?
    @State private var reader: ReaderDestination?
    var body: some View {
        VStack(spacing: 0) {
            if !graphFull { NativeNavigationHeader(menuOpen: $menuOpen, dark: $dark, home: goHome) {
                libraryTab = .all; screen = 1; menuOpen = false
            } }
            ZStack(alignment: .top) {
            Group {
                switch screen {
                case 1: NativeLibraryView(tab: $libraryTab)
                case 2: NativeChatView(initialQuestion: chatQuestion, initialSample: selectedSample).id(chatID)
                case 3: NativeReferenceView(initialMode: .dictionary)
                case 8: NativeReferenceView(initialMode: .quran)
                case 4: NativeSavedView()
                case 5: NativeSignInView(); Spacer()
                case 6: NativeGraphView(full: $graphFull)
                case 7: NativeJoinUsView()
                default: KitabimHomeView(mode: $mode, query: $query, submit: submit, recentQuestions: recentQuestions ?? featured.map { $0["question"].text }, liveProverb: proverb, selectFeatured: { text in
                    selectedSample = featured.first { $0["question"].text == text }; chatQuestion = text; chatID = UUID(); screen = 2
                }).id(homeID)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .blur(radius: menuOpen ? 4 : 0)
                .allowsHitTesting(!menuOpen)
                .accessibilityHidden(menuOpen)
                if menuOpen {
                    Color.black.opacity(0.2).ignoresSafeArea(edges: .bottom)
                        .onTapGesture { menuOpen = false }
                        .accessibilityLabel(language.label("تىزىملىكنى تاقاش"))
                        .accessibilityAddTraits(.isButton)
                    NativeNavigationPanel(selected: screen, navigate: openScreen)
                        .padding(.top, 12)
                }
            }
        }.font(KitabimStyle.font(17))
            .background { KitabimBackground() }
            .tint(KitabimStyle.blue)
            .preferredColorScheme(dark ? .dark : .light)
            .toolbar(.hidden, for: .navigationBar)
            .task {
                // Keep Xcode Canvas independent of credentials and network availability.
                guard ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1" else { return }
                await session.start()
                do {
                    let value = try await NativeServices.value("books/random-proverb")
                    proverb = value["text"].text.isEmpty ? value["proverb"].text : value["text"].text
                } catch { session.error = error.localizedDescription }
            }
            .task(id: language) {
                guard ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1" else { return }
                featured = []
                do {
                    let items = try await NativeServices.featuredQuestions(language: language)
                    if !Task.isCancelled { featured = items }
                } catch { if !Task.isCancelled { session.error = error.localizedDescription } }
            }
            .onOpenURL { url in
                if NativeSession.open(url) { return }
                handleLink(url)
            }
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in if let url = activity.webpageURL { handleLink(url) } }
            .fullScreenCover(item: $reader) { NativeReaderView(bookID: $0.bookID, initialPage: $0.page) }
            .environment(\.layoutDirection, language.direction).environment(\.kitabimLanguage, language)
    }
    private func goHome() {
        menuOpen = false; mode = .question; query = ""
        chatQuestion = ""; selectedSample = nil; homeID = UUID(); screen = 0
    }
    private func openScreen(_ index: Int) {
        if index == 0 { goHome(); return }
        if index == 2 { chatQuestion = ""; selectedSample = nil; chatID = UUID() }
        if index == 1 { libraryTab = .showcase }
        screen = index; menuOpen = false
    }
    private func submit() {
        query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        if let onSearch { onSearch(.init(text: query, mode: mode)); return }
        if mode == .question { selectedSample = nil; chatQuestion = query; chatID = UUID(); menuOpen = false; screen = 2 }
    }
    private func handleLink(_ url: URL) {
        guard url.scheme?.lowercased() == "https", url.host?.lowercased() == "kitabim.ai" else { return }
        let parts = url.pathComponents.filter { $0 != "/" }
        if parts.count >= 2, parts[0] == "books", NativeServices.validID(parts[1]) {
            reader = .init(bookID: parts[1], page: parts.count > 2 ? max(1, Int(parts[2]) ?? 1) : 1)
            return
        }
        if parts.count >= 4 && parts.prefix(2) == ["api", "share"] && ["book", "page"].contains(parts[2]), NativeServices.validID(parts[3]) {
            reader = .init(bookID: parts[3], page: parts.count > 4 ? max(1, Int(parts[4]) ?? 1) : 1)
        }
    }
}
