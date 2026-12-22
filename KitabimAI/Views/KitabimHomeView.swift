import SwiftUI

struct KitabimHomeView: View {
    @Binding var mode: KitabimMode
    @Binding var query: String
    let submit: () -> Void
    // Supply real recent questions from your service; nil uses an explicitly labelled snapshot.
    var recentQuestions: [String]? = nil
    var liveProverb: String? = nil
    var selectFeatured: ((String) -> Void)? = nil
    @State private var rotation = 0
    @FocusState private var inputFocused: Bool
    @StateObject private var searchStore = KitabimSearchStore()
    @State private var searchRevision = 0
    private struct SearchKey: Hashable {
        let mode: KitabimMode
        let query: String
        let revision: Int
    }
    private var searchKey: SearchKey { SearchKey(mode: mode, query: query, revision: searchRevision) }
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
    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 0) {
                    VStack(spacing: 26) {
                        Text("سىزنىڭ ئىدراكلىق بىلىمدانىڭىز")
                            .font(KitabimStyle.font(13)).foregroundStyle(.white)
                            .padding(.horizontal, 18).padding(.vertical, 10)
                            .background(KitabimStyle.blue, in: Capsule())
                            .shadow(color: KitabimStyle.blue.opacity(0.18), radius: 12, y: 8)
                        KitabimWordmark(size: 44)
                        Text(liveProverb?.isEmpty == false ? liveProverb! : proverbs[rotation % proverbs.count])
                            .font(KitabimStyle.font(20))
                            .multilineTextAlignment(.center)
                            .frame(minHeight: 54)
                    }
                    .padding(.top, 44).padding(.horizontal, 16)
                    VStack(spacing: 14) {
                        ScrollViewReader { proxy in
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 4) {
                                    ForEach(KitabimMode.allCases) { item in
                                        Button { mode = item } label: {
                                            Text(item.title)
                                                .font(KitabimStyle.font(13))
                                                .fixedSize()
                                                .padding(.horizontal, 12).frame(minHeight: 42)
                                                .foregroundStyle(mode == item ? Color.white : Color.secondary)
                                                .background(mode == item ? KitabimStyle.blue : Color(uiColor: .secondarySystemBackground),
                                                            in: RoundedRectangle(cornerRadius: 11))
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityAddTraits(mode == item ? .isSelected : [])
                                        .id(item)
                                    }
                                }
                            }
                            .onAppear { proxy.scrollTo(mode, anchor: .center) }
                            .onChange(of: mode) {
                                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                                    proxy.scrollTo(mode, anchor: .center)
                                }
                            }
                        }
                        HStack(spacing: 10) {
                            Button(action: performSearch) {
                                Image(systemName: mode == .question ? "desktopcomputer" : "magnifyingglass")
                                    .frame(width: 36, height: 44)
                            }
                            .accessibilityLabel(mode == .question ? "سوئال" : "ئىزدەش")
                            TextField(mode.placeholder, text: $query)
                                .font(KitabimStyle.font(16))
                                .focused($inputFocused)
                                .multilineTextAlignment(mode == .english ? .trailing : .leading)
                                .submitLabel(mode == .question ? .send : .search)
                                .onSubmit(performSearch)
                                .environment(\.layoutDirection, mode == .english ? .leftToRight : .rightToLeft)
                            if !query.isEmpty {
                                Button { query = ""; inputFocused = true } label: {
                                    Image(systemName: "xmark").foregroundStyle(.secondary)
                                        .frame(width: 44, height: 44)
                                }.accessibilityLabel("تېكىستنى تازىلاش")
                            }
                        }
                        .kitabimInput()
                        if mode != .question && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            KitabimSearchResultsView(store: searchStore, mode: mode, query: query) {
                                searchRevision += 1
                            }
                            .id(searchKey)
                        } else {
                        VStack(spacing: 10) {
                            Text("ئەڭ يېڭى جاۋاب بېرىلگەن سوئاللار").font(KitabimStyle.font(13))
                            if !questions.isEmpty {
                                Button {
                                    query = questions[rotation % questions.count]
                                    mode = .question
                                    selectFeatured?(query)
                                } label: {
                                    Text(questions[rotation % questions.count])
                                        .font(KitabimStyle.font(15)).multilineTextAlignment(.center)
                                }.buttonStyle(.plain)
                            }
                            if recentQuestions == nil {
                                Text("تور بەتتىن ئېلىنغان مىساللار · 2026-11-24")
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
            await searchStore.search(mode: mode, query: query)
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
    var body: some View {
        VStack(spacing: 20) {
            Divider()
            Text("© \(String(Calendar.current.component(.year, from: Date()))) Kitabim.AI — بارلىق ھوقۇقلار كىتابىم تورىغا تەۋە")
                .font(KitabimStyle.font(11)).multilineTextAlignment(.center)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { supporters; donation }
                VStack(spacing: 16) { supporters; donation }
            }
            Link("ئالاقىلىشىڭ: contact@kitabim.ai", destination: URL(string: "mailto:contact@kitabim.ai")!)
                .font(KitabimStyle.font(12))
        }
        .foregroundStyle(.secondary).padding(.bottom, 24).padding(.horizontal, 16)
    }
    private var supporters: some View {
        HStack(spacing: 12) {
            Text("قوللىغۇچىلار:").font(KitabimStyle.font(12))
            supporter("Dallas Uyghur Community", image: "https://kitabim.ai/duc-logo.png", link: "https://www.dallasuyghurcommunity.org")
            supporter("Uyghur Projects Foundation", image: "https://uyghursfoundation.org/en/wp-content/uploads/2021/07/upf-150x150.jpg", link: "https://uyghursfoundation.org")
        }
    }
    private var donation: some View {
        Link(destination: KitabimStyle.donate) {
            Label("ئىئانە قىلىڭ", systemImage: "heart.fill")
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
