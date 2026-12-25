import SwiftUI

private struct AnswerRow: Identifiable {
    var id = UUID()
    var message: ChatMessage
    var evalID: Int?
    var messageID: String?
    var cost: APIValue?
}

struct NativeChatView: View {
    @Environment(\.kitabimLanguage) private var lang
    var bookID: String? = nil
    var currentPage: Int? = nil
    var initialQuestion = ""
    var initialSample: APIValue? = nil
    @ObservedObject private var session = NativeSession.shared
    @StateObject private var audio = NativeAudio()
    @State private var rows: [AnswerRow] = []
    @FocusState private var composing: Bool
    @State private var question = ""
    @State private var activities: [String] = []
    @State private var conversation: String?
    @State private var context: [String] = []
    @State private var featured: [APIValue] = []
    @State private var history: [APIValue] = []
    @State private var historyOpen = false
    @State private var historyLoading = false
    @State private var historyError: String?
    @State private var initialActionHandled = false
    @State private var lastUserID: String?
    @State private var usage: APIValue = .null
    @State private var error: String?
    @State private var streaming = false
    @State private var runID = UUID()
    @State private var streamTask: Task<Void, Never>?
    @State private var reader: ReaderDestination?
    private let chatBlue = Color(red: 3/255, green: 105/255, blue: 161/255)

    private var header: some View {
        HStack(spacing: 8) {
            NativeMenuIcon(name: "bot", size: 21).foregroundStyle(.white)
                .frame(width: 36, height: 36).background(chatBlue, in: RoundedRectangle(cornerRadius: 12))
            Text(lang.label("زېرەكچاق بىلەن سۆھبەت")).font(KitabimStyle.font(17)).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if !rows.isEmpty || streaming {
                Button {
                    stop(); rows = []; question = ""; error = nil; conversation = nil
                    context = []; initialActionHandled = true; historyOpen = false; audio.stop()
                } label: { Image(systemName: "square.and.pencil").frame(width: 36, height: 44) }
                .accessibilityLabel(lang.label("يېڭى سۆھبەت"))
            }
            Button { historyOpen = true } label: {
                Image(systemName: "clock.arrow.circlepath").frame(width: 36, height: 36)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(chatBlue.opacity(0.2)))
            }.disabled(streaming || session.user == nil).accessibilityLabel(lang.label("سۆھبەتلەر"))
        }.padding(.horizontal, 14).frame(minHeight: 60).foregroundStyle(.primary).tint(chatBlue)
    }

    private func bubble(_ row: AnswerRow) -> some View {
        let user = row.message.isUser
        let shape = UnevenRoundedRectangle(topLeadingRadius: user ? 0 : 22, bottomLeadingRadius: 22,
                                           bottomTrailingRadius: 22, topTrailingRadius: user ? 22 : 0)
        return VStack(alignment: user ? .leading : .trailing, spacing: 6) {
            if user {
                Image(systemName: "person").font(.system(size: 16, weight: .semibold)).foregroundStyle(chatBlue)
                    .frame(width: 32, height: 32).background(.background, in: Circle())
                    .shadow(color: .black.opacity(0.1), radius: 3, y: 2).accessibilityLabel(lang.label("سىز"))
            } else {
                Text("📚").font(.system(size: 17)).frame(width: 32, height: 32)
                    .background(chatBlue, in: Circle()).accessibilityLabel(lang.label("زېرەكچاق"))
            }
            Group {
                if user {
                    Text(verbatim: lang.display(row.message.text))
                        .font(KitabimStyle.font(20)).lineSpacing(8).textSelection(.enabled)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    NativeMarkdown(text: NativeLinks.answerMarkdown(row.message.text))
                }
            }
                .foregroundStyle(user ? Color.primary : .white).tint(user ? chatBlue : .white)
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(user ? Color(uiColor: .systemBackground) : chatBlue, in: shape)
                .contentShape(shape)
                .simultaneousGesture(TapGesture().onEnded { composing = false })
                .overlay(shape.stroke(.secondary.opacity(user ? 0.18 : 0), lineWidth: 1))
                .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
            if !user && (!streaming || row.id != rows.last?.id) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { price(row).fixedSize(); Spacer(minLength: 0); actions(row) }
                    VStack(alignment: .trailing, spacing: 2) {
                        price(row).frame(maxWidth: .infinity, alignment: .leading)
                        actions(row)
                    }
                }
            }
        }
    }

    @ViewBuilder private func price(_ row: AnswerRow) -> some View {
        if session.config["showChatCost"].flag, let label = row.cost?.answerCostLabel {
            Label(label, systemImage: "dollarsign.circle").font(KitabimStyle.font(12, relativeTo: .caption))
                .foregroundStyle(Color.brown)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(.orange.opacity(0.11), in: Capsule())
                .overlay(Capsule().stroke(.orange.opacity(0.25)))
        }
    }

    private func actions(_ row: AnswerRow) -> some View {
        HStack(spacing: 4) {
            Link(destination: KitabimStyle.donate) {
                Image(systemName: "heart.fill").foregroundStyle(.pink).frame(width: 28, height: 28)
                    .background(.pink.opacity(0.1), in: Circle())
            }.accessibilityLabel(lang.label("ئىئانە قىلىڭ"))
            if let eval = row.evalID {
                Button { feedback(eval, "negative") } label: { Image(systemName: "hand.thumbsdown").frame(width: 26, height: 40) }
                    .accessibilityLabel(lang.label("ياقمىدى"))
                Button { feedback(eval, "positive") } label: { Image(systemName: "hand.thumbsup").frame(width: 26, height: 40) }
                    .accessibilityLabel(lang.label("ياقتۇم"))
                ShareLink(item: NativeLinks.answerShare(eval)) { Image(systemName: "square.and.arrow.up").frame(width: 26, height: 40) }
            } else {
                ShareLink(item: row.message.text) { Image(systemName: "square.and.arrow.up").frame(width: 26, height: 40) }
            }
            if session.user != nil && session.config["ttsEnabled"].flag && (row.evalID != nil || row.messageID != nil) {
                Button { audio.play(messageID: row.messageID, evalID: row.evalID) } label: { Image(systemName: "speaker.wave.2").frame(width: 26, height: 40) }
                    .accessibilityLabel(lang.label("ئاڭلاش"))
            }
        }.font(.system(size: 15)).tint(Color.secondary).buttonStyle(.borderless).fixedSize()
    }

    private var activityView: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(activities.indices.suffix(3)), id: \.self) { i in
                HStack {
                    if i == activities.count - 1 { ProgressView().controlSize(.small) }
                    else { Image(systemName: "checkmark.circle").foregroundStyle(.green) }
                    Text(lang.label(activities[i])).font(KitabimStyle.font(15))
                }
            }
        }.foregroundStyle(.secondary).padding(.vertical, 6)
    }

    private var canSend: Bool {
        let text = lang.input(question).trimmingCharacters(in: .whitespacesAndNewlines)
        return NativeChatRequest.valid(text) && !usage["hasReachedLimit"].flag
    }

    private var composer: some View {
        VStack(spacing: 4) {
            if let count = usage["usage"].int {
                Text("\(count) / \(usage["limit"].text)").font(KitabimStyle.font(12)).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                TextField(lang.label("سوئال سوراڭ..."), text: $question, axis: .vertical)
                    .multilineTextAlignment(.leading)
                    .focused($composing)
                    .submitLabel(.send)
                    .onSubmit { if canSend && !streaming { send() } }
                    .lineLimit(1...4).font(KitabimStyle.font(16)).padding(.leading, 6)
                Button {
                    if streaming { stop() } else { send() }
                } label: {
                    Image(systemName: streaming ? "stop.fill" : "paperplane")
                        .font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 38, height: 38).background(chatBlue, in: Circle())
                }.accessibilityLabel(lang.label(streaming ? "توختىتىش" : "ئەۋەتىش"))
                    .disabled(!streaming && !canSend)
                    .opacity(streaming || canSend ? 1 : 0.35)
            }.kitabimInput()
        }.padding(.horizontal, 12).padding(.vertical, 10)
    }

    private func stop() {
        runID = UUID()
        streamTask?.cancel()
        streaming = false
        activities = []
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        if rows.isEmpty {
                            Text(lang.label("كۇتۇپخانىمىزدىكى كىتابلار ھەققىدە سوئال سوراڭ.")).font(KitabimStyle.font(20, relativeTo: .title3))
                            DisclosureGroup(lang.label("ئەڭ يېڭى جاۋاب بېرىلگەن سوئاللار")) {
                                ForEach(featured, id: \.selfID) { item in
                                    Button { sample(item) } label: {
                                        Text(verbatim: lang.display(item["question"].text))
                                            .multilineTextAlignment(.leading)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .contentShape(Rectangle())
                                    }.disabled(streaming)
                                }
                            }
                        }
                        ForEach(rows) { row in
                            if row.message.isUser || !row.message.text.isEmpty { bubble(row) }
                        }
                        if streaming {
                            if rows.last?.message.text.isEmpty != false {
                                Text("📚").font(.system(size: 17)).frame(width: 32, height: 32)
                                    .background(chatBlue, in: Circle()).frame(maxWidth: .infinity, alignment: .trailing)
                            }
                            activityView
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }.padding(12)
                }.scrollDismissesKeyboard(.interactively)
                .onChange(of: streaming) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
                .onChange(of: activities) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
                .onChange(of: rows.last?.message.text) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
            }
            if audio.playing {
                HStack {
                    Button(lang.label("توختىتىش")) { audio.stop() }
                    if audio.duration > 0 {
                        Slider(value: Binding(get: { audio.position }, set: { audio.seek($0) }), in: 0...max(1, audio.duration))
                        KitabimDropdown(label: "سۈرئەت", selection: $audio.rate,
                            options: [(1, "1×"), (1.25, "1.25×"), (1.5, "1.5×")]).frame(width: 100)

                    }
                }
            }
            if let error = error ?? audio.error { Text(lang.label(error)).font(KitabimStyle.font(13, relativeTo: .footnote)).foregroundStyle(.red).textSelection(.enabled) }
            Divider()
            if session.user == nil { NativeSignInView() }
            else { composer }
        }
        .background(Color(uiColor: .systemBackground).opacity(0.78), in: RoundedRectangle(cornerRadius: 24))
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(.secondary.opacity(0.12)))
        .padding(12).environment(\.layoutDirection, lang.direction)
        .task(id: lang) {
            do {
                let items = try await NativeServices.featuredQuestions(language: lang)
                if !Task.isCancelled { featured = items }
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
        .task(id: session.user?.id) {
            let currentID = session.user?.id
            if let previousID = lastUserID, previousID != currentID {
                stop(); audio.stop()
                rows = []; conversation = nil; context = []
                history = []; historyError = nil; historyOpen = false
                usage = .null; error = nil
            }
            lastUserID = currentID
            startInitialQuestion()
            if currentID != nil { do { usage = try await NativeServices.value("chat/usage") } catch { self.error = error.localizedDescription } }
        }
        .onDisappear { runID = UUID(); streamTask?.cancel(); streaming = false; audio.stop() }
        .environment(\.openURL, OpenURLAction { url in
            composing = false
            if let (id, page) = NativeLinks.citation(url) { reader = .init(bookID: id, page: page); return .handled }
            return NativeLinks.isAllowedExternalURL(url) ? .systemAction : .discarded
        })
        .fullScreenCover(item: $reader) { NativeReaderView(bookID: $0.bookID, initialPage: $0.page, resume: false) }
        .sheet(isPresented: $historyOpen) {
            NavigationStack {
                List {
                    if historyLoading { ProgressView() }
                    if let historyError { Text(lang.label(historyError)).foregroundStyle(.red) }
                    if !historyLoading && historyError == nil && history.isEmpty { Text(lang.label("سۆھبەت خاتىرىسى يوق")) }
                    ForEach(history, id: \.selfID) { item in
                        Button(item["title"].text.isEmpty ? item["id"].text : lang.display(item["title"].text)) { Task { await openConversation(item) } }
                            .swipeActions { Button(role: .destructive) { Task { await deleteConversation(item) } } label: { Label(lang.label("ئۆچۈرۈش"), systemImage: "trash") } }
                    }
                }.kitabimNavigationTitle(lang.label("سۆھبەتلەر"))
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button(lang.label("تاقاش")) { historyOpen = false } } }
                    .task { await loadHistory() }
            }.environment(\.layoutDirection, lang.direction)
        }
    }
    private func startInitialQuestion() {
        guard !initialActionHandled else { return }
        if let initialSample {
            initialActionHandled = true; sample(initialSample); return
        }
        question = initialQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { initialActionHandled = true; return }
        guard session.user != nil else { return }
        initialActionHandled = true
        send()
    }
    private func send(sample: APIValue? = nil) {
        guard !streaming, session.user != nil else { return }
        let text = sample?["question"].text ?? lang.input(question).trimmingCharacters(in: .whitespacesAndNewlines)
        guard NativeChatRequest.valid(text) else { error = NativeChatRequest.invalidQuestion; return }
        var request = NativeChatRequest(question: text)
        request.bookId = bookID; request.currentPage = currentPage; request.isGlobal = bookID == nil
        request.conversationId = conversation; request.contextBookIds = context
        if let sample {
            request.fromSampleQuestion = true; request.sampleEvalId = sample["id"].int
            if !sample["bookId"].text.isEmpty { request.bookId = sample["bookId"].text; request.isGlobal = sample["isGlobal"].flag }
        }
        rows.append(.init(message: ChatMessage(text: text, isUser: true)))
        let answer = AnswerRow(message: ChatMessage(text: "", isUser: false))
        rows.append(answer); question = ""; activities = ["ئويلىنىۋاتىمەن"]; streaming = true; error = nil
        let run = UUID(); runID = run
        streamTask = Task {
            defer { if runID == run { streaming = false } }
            do {
                try await NativeServices.stream(request) { event in
                    guard runID == run else { return }
                    guard let index = rows.firstIndex(where: { $0.id == answer.id }) else { return }
                    if let status = event.activity, activities.last != status {
                        if event.type == "answer_start" || event.chunk?.isEmpty == false || event.correction?.isEmpty == false {
                            activities = [status]
                        } else {
                            activities.append(status)
                        }
                    }
                    let text = event.correction ?? (rows[index].message.text + (event.chunk ?? ""))
                    rows[index].message = ChatMessage(text: text, isUser: false)
                    if let id = event.conversationId { conversation = id }
                    if let ids = event.contextBookIds { context = ids }
                    if let id = event.evalId { rows[index].evalID = id }
                    if let id = event.messageId { rows[index].messageID = id }
                    if let value = event.cost { rows[index].cost = value }
                }
                guard runID == run else { return }
                streaming = false
                if let updated = try? await NativeServices.value("chat/usage"), runID == run { usage = updated }
            } catch is CancellationError {} catch { if runID == run { self.error = error.localizedDescription } }
        }
    }
    private func sample(_ item: APIValue) {
        if session.user != nil { send(sample: item); return }
        activities = ["ئويلىنىۋاتىمەن"]; streaming = true; error = nil
        let run = UUID(); runID = run
        streamTask = Task {
            defer { if runID == run { streaming = false } }
            do {
                let value = try await NativeServices.featuredAnswer(item)
                try Task.checkCancellation()
                rows = [.init(message: ChatMessage(text: item["question"].text, isUser: true)), .init(message: ChatMessage(text: value["answer"].text, isUser: false), evalID: value["evalId"].int, cost: value["cost"])]
            } catch is CancellationError {} catch { if runID == run { self.error = error.localizedDescription } }
        }
    }
    private func feedback(_ id: Int, _ feedback: String) {
        Task { do { _ = try await NativeServices.value("chat/feedback", method: "POST", body: ["eval_id": .number(Double(id)), "feedback": .string(feedback)]) } catch { self.error = error.localizedDescription } }
    }
    private func loadHistory() async {
        historyLoading = true; historyError = nil
        defer { historyLoading = false }
        do {
            var query = [URLQueryItem(name: "limit", value: "50"), .init(name: "offset", value: "0"), .init(name: "is_global", value: bookID == nil ? "true" : "false")]
            if let bookID { query.append(.init(name: "book_id", value: bookID)) }
            history = try await NativeServices.value("chat/conversations", query: query)["conversations"].list
        } catch is CancellationError {} catch { historyError = error.localizedDescription }
    }
    private func openConversation(_ item: APIValue) async {
        do {
            let id = item["id"].text; guard NativeServices.validID(id) else { throw ConnectionError.invalidResponse }
            let value = try await NativeServices.value("chat/conversations/\(id)/messages", query: [.init(name: "limit", value: "100")])
            rows = value["messages"].list.map { .init(message: ChatMessage(text: $0["content"].text, isUser: $0["role"].text == "user"), evalID: $0["evalId"].int, messageID: $0["id"].text, cost: $0["cost"]) }
            conversation = id; context = value["messages"].list.last(where: { $0["role"].text == "assistant" })?["usedBookIds"].list.map(\.text) ?? []; historyOpen = false
        } catch { self.error = error.localizedDescription }
    }
    private func deleteConversation(_ item: APIValue) async {
        do {
            let id = item["id"].text; guard NativeServices.validID(id) else { throw ConnectionError.invalidResponse }
            _ = try await NativeServices.value("chat/conversations/\(id)", method: "DELETE")
            if conversation == id { rows = []; conversation = nil; context = [] }
            await loadHistory()
        } catch { self.error = error.localizedDescription }
    }
}
