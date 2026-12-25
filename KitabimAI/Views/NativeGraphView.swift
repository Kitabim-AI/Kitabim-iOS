import SwiftUI
import WebKit

private struct GraphSource: Identifiable { let id: String }
private enum EntityKind: String, CaseIterable {
    case person = "شەخس", place = "ئورۇن", organization = "تەشكىلات", event = "ۋەقە"
    case era = "تارىخىي دەۋر", concept = "ئۇقۇم", other = "باشقىلار"
    var hex: String {
        switch self {
        case .person: "#fbbf24"
        case .place: "#38bdf8"
        case .organization: "#34d399"
        case .event: "#f87171"
        case .era: "#c084fc"
        case .concept: "#818cf8"
        case .other: "#94a3b8"
        }
    }
    init(type: String) {
        let t = type.lowercased()
        func matches(_ terms: String...) -> Bool { terms.contains { t.contains($0) } }
        if matches("person","character","يازغۇچى","شەخس") { self = .person }
        else if matches("place","location","يەر","جاھان") { self = .place }
        else if matches("org","group","تەشكىلات") { self = .organization }
        else if matches("event","تارىخ","ۋەقە") { self = .event }
        else if matches("era","دەۋر") { self = .era }
        else if matches("concept","ئۇقۇم","book","ئەسەر","قىسسە") { self = .concept }
        else { self = .other }
    }
}

private struct GraphCanvas: UIViewRepresentable {
    let nodes: [NativeGraphData.Node]
    let links: [NativeGraphData.Edge]
    let revision: UUID
    let selected: String?
    @Binding var full: Bool
    let select: (String) -> Void
    let failed: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.userContentController.add(context.coordinator, name: "graph")
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.scrollView.isScrollEnabled = false
        view.isOpaque = false
        if let url = Bundle.main.url(forResource: "KitabimGraph", withExtension: "html") {
            context.coordinator.bundledURL = url.standardizedFileURL
            view.loadFileURL(url, allowingReadAccessTo: url)
        } else { Task { failed() } }
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.sync(view)
    }
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "graph")
        view.stopLoading()
    }
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: GraphCanvas
        var bundledURL: URL?
        var ready = false
        var lastRevision: UUID?
        var lastSelection: String?
        var lastFull = false
        init(_ parent: GraphCanvas) { self.parent = parent }
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let target = navigationAction.request.url else { decisionHandler(.cancel); return }
            if target.absoluteString == "about:blank" { decisionHandler(.allow); return }
            if let bundledURL, target.isFileURL, target.standardizedFileURL == bundledURL {
                decisionHandler(.allow)
            } else {
                decisionHandler(.cancel)
            }
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // WebKit has its own font registry. Pass only the bundled typeface.
            if let url = KitabimStyle.fontURL, let data = try? Data(contentsOf: url, options: .mappedIfSafe) {
                webView.callAsyncJavaScript("await installFont(encoded)", arguments: ["encoded": data.base64EncodedString()], in: nil, in: .page, completionHandler: nil)
            }
            ready = true
            lastRevision = nil
            sync(webView)
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            ready = false
            webView.reload()
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { parent.failed() }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any] else { return }
            switch body["kind"] as? String {
            case "fullscreen": parent.full.toggle()
            case "node":
                if let id = body["value"] as? String, parent.nodes.contains(where: { $0.id == id }) { parent.select(id) }
            default: break
            }
        }
        func sync(_ view: WKWebView) {
            guard ready, lastRevision != parent.revision || lastSelection != parent.selected || lastFull != parent.full else { return }
            var data: Any = NSNull()
            if lastRevision != parent.revision {
                let points = parent.nodes.map { ["id": $0.id, "label": $0.label, "color": EntityKind(type: $0.type ?? "").hex] }
                let edges = parent.links.map { ["source": $0.source, "target": $0.target, "label": $0.label ?? "RELATED_TO"] }
                data = ["nodes": points, "links": edges, "legend": EntityKind.allCases.map { [$0.hex, $0.rawValue] }] as [String: Any]
            }
            lastRevision = parent.revision
            lastSelection = parent.selected
            lastFull = parent.full
            view.callAsyncJavaScript("update(data, selection, full)", arguments: ["data": data, "selection": parent.selected ?? "", "full": parent.full], in: nil, in: .page) { [weak self] result in
                if case .failure = result { self?.parent.failed() }
            }
        }
    }
}

struct NativeGraphView: View {
    @Environment(\.kitabimLanguage) private var lang
    @Binding var full: Bool
    @State private var graph = NativeGraphData(nodes: [], links: [])
    @State private var query = ""
    @State private var selectedID: String?
    @State private var reloadID = UUID()
    @State private var revision = UUID()
    @State private var loading = true
    @State private var error: String?
    @State private var source: GraphSource?
    @State private var reader: ReaderDestination?
    @State private var pendingNode: String?
    @State private var showFilters = false
    @State private var hiddenTypes = Set<String>()
    @State private var hiddenEdges = Set<String>()
    @FocusState private var focused: Bool
    private let blue = Color(red: 3/255, green: 105/255, blue: 161/255)
    private var nodes: [NativeGraphData.Node] { graph.nodes.filter { !hiddenTypes.contains($0.type ?? "Entity") } }
    private var links: [NativeGraphData.Edge] {
        let ids = Set(nodes.map(\.id))
        return graph.links.filter { ids.contains($0.source) && ids.contains($0.target) && !hiddenEdges.contains($0.label ?? "RELATED_TO") }
    }
    private var selected: NativeGraphData.Node? { nodes.first { $0.id == selectedID } }
    var body: some View {
        VStack(spacing: full ? 0 : 16) {
            if !full {
                HStack(spacing: 12) {
                    NativeMenuIcon(name: "network").foregroundStyle(.white).padding(8).background(blue, in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(lang.label("بىلىم گىرافى")).font(KitabimStyle.font(24))
                        HStack {
                            Capsule().fill(blue).frame(width: 24, height: 2)
                            Text(lang.label("مىڭ ئاڭلىغاندىن بىر كۆرگەن ئەلا")).font(KitabimStyle.font(12)).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }.padding(.top, 12)
                Divider()
                searchBar
            }
            ZStack {
                Color(red: 2/255, green: 6/255, blue: 23/255)
                if loading {
                    ProgressView(lang.label("بىلىم گىرافىنى تەكشۈرۋاتىدۇ...")).tint(.yellow).foregroundStyle(.white)
                } else if let error {
                    VStack { Text(lang.label(error)).foregroundStyle(.white); Button(lang.label("قايتا سىناش"), action: search).buttonStyle(.borderedProminent) }
                } else if nodes.isEmpty {
                    Text(lang.label("ئىزدەشكە ماس كېلىدىغان سۆزلۈك تېپىلمىدى.")).foregroundStyle(.gray)
                } else {
                    GraphCanvas(nodes: nodes, links: links, revision: revision, selected: selectedID, full: $full, select: { selectedID = $0 }, failed: { error = "گىرافنى كۆرسىتەلمىدى." })
                }
                if full {
                    VStack {
                        HStack {
                            if loading || error != nil || nodes.isEmpty { Button { full = false } label: { Image(systemName: "xmark").padding(12) }.foregroundStyle(.white).background(.black.opacity(0.7), in: Circle()) }
                            searchBar.environment(\.colorScheme, .dark)
                        }.padding(10)
                        Spacer()
                    }
                }
            }.clipShape(RoundedRectangle(cornerRadius: full ? 0 : 16))
        }
        .padding(.horizontal, full ? 0 : 16).padding(.bottom, full ? 0 : 16)
        .background { if full { Color(red: 2/255, green: 6/255, blue: 23/255).ignoresSafeArea() } }
        .task(id: reloadID) { await load() }
        .sheet(isPresented: $showFilters, onDismiss: {
            if let pendingNode { selectedID = pendingNode; self.pendingNode = nil }
        }) { filters }
        .sheet(isPresented: Binding(get: { selectedID != nil }, set: { if !$0 { selectedID = nil } })) {
            NavigationStack {
                ScrollView { if let selected { details(selected).id(selected.id) } }
                    .toolbar { Button(lang.label("تاقاش")) { selectedID = nil } }
            }.presentationDetents([.fraction(0.7), .large]).presentationDragIndicator(.visible)
                .environment(\.layoutDirection, lang.direction)
                .sheet(item: $source) { GraphSourceView(reference: $0.id) }
                .fullScreenCover(item: $reader) { NativeReaderView(bookID: $0.bookID, initialPage: $0.page) }
        }
    }
    private var searchBar: some View {
        VStack(spacing: 8) {
            HStack {
                HStack {
                    NativeMenuIcon(name: "search", size: 18).foregroundStyle(blue)
                    TextField(lang.label("سۆزلۈك ئىزدەڭ..."), text: $query).focused($focused).submitLabel(.search).onSubmit(search)
                    if !query.isEmpty { Button { query = ""; search() } label: { Image(systemName: "xmark") } }
                }.padding(.horizontal, 12).frame(height: 46).background(.background, in: RoundedRectangle(cornerRadius: 16))
                Button(lang.label("ئىزدەش"), action: search).padding(.horizontal, 14).frame(height: 46).foregroundStyle(.white)
                    .background(blue.gradient, in: RoundedRectangle(cornerRadius: 16)).disabled(query.count > 100)
            }
            if query.count > 100 { Text(lang.label("100 ھەرپتىن ئېشىپ كەتمىسۇن.")).foregroundStyle(.red) }
            if !graph.nodes.isEmpty {
                Button { focused = false; showFilters = true } label: {
                    DropdownField(title: hiddenTypes.isEmpty && hiddenEdges.isEmpty ? "سۈزگۈچلەر" : "سۈزگۈچلەر · \(nodes.count)",
                                  icon: "slider.horizontal.3", active: showFilters)
                }.buttonStyle(.plain)
            }
        }.font(KitabimStyle.font(16))
    }
    private var filters: some View {
        NavigationStack {
            List {
                choices("سۆزلۈك تۈرلىرى", Set(graph.nodes.map { $0.type ?? "Entity" }), $hiddenTypes, true)
                choices("مۇناسىۋەت تۈرلىرى", Set(graph.links.map { $0.label ?? "RELATED_TO" }), $hiddenEdges, false)
                Section("تۈگۈنلەر") {
                    ForEach(nodes) { node in
                        Button(node.label) { pendingNode = node.id; showFilters = false }
                    }
                }
            }.kitabimNavigationTitle(lang.label("سۈزگۈچلەر"))
                .toolbar { Button(lang.label("تاقاش")) { showFilters = false } }
        }.environment(\.layoutDirection, lang.direction)
    }
    private func choices(_ title: String, _ options: Set<String>, _ hidden: Binding<Set<String>>, _ entity: Bool) -> some View {
        Section(title) {
            HStack {
                Button(lang.label("ھەممىسى")) { hidden.wrappedValue = []; revision = UUID() }
                Spacer()
                Button(lang.label("ھېچقايسىسى")) { hidden.wrappedValue = options; revision = UUID() }
            }.buttonStyle(.borderless)
            ForEach(options.sorted(), id: \.self) { key in
                let kind = EntityKind(type: key)
                Toggle(entity && kind != .other ? kind.rawValue : key, isOn: Binding(get: { !hidden.wrappedValue.contains(key) }, set: { enabled in
                    if enabled { hidden.wrappedValue.remove(key) } else { hidden.wrappedValue.insert(key) }
                    revision = UUID()
                }))
            }
        }
    }
    private func search() {
        guard query.count <= 100 else { return }
        focused = false
        reloadID = UUID()
    }
    @ViewBuilder private func details(_ node: NativeGraphData.Node) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(node.label).font(KitabimStyle.font(22, relativeTo: .title2).bold())
            if let type = node.type { Text(type).foregroundStyle(.secondary) }
            if let year = node.year_hijri { Text("\(lang.label("ھىجرىيە")): \(year)") }
            if let year = node.year_gregorian { Text("\(lang.label("مىلادىيە")): \(year)") }
            if let century = node.century_gregorian { Text("\(lang.label("ئەسىر")): \(century)") }
            if let context = node.context_summary, !context.isEmpty { NativeMarkdown(text: context) }
            Divider()
            ForEach(Array(links.filter { $0.source == node.id || $0.target == node.id }.enumerated()), id: \.offset) { _, edge in
                let otherID = edge.source == node.id ? edge.target : edge.source
                let other = graph.nodes.first { $0.id == otherID }
                VStack(alignment: .leading, spacing: 8) {
                    Button { selectedID = otherID } label: {
                        Label(other?.label ?? otherID, systemImage: edge.source == node.id ? "arrow.right" : "arrow.left")
                    }
                    Text(edge.label ?? "").font(KitabimStyle.font(17, relativeTo: .headline).bold())
                    if let evidence = edge.evidence, !evidence.isEmpty { Text(evidence).textSelection(.enabled) }
                    ForEach(Array((edge.chunk_refs ?? []).enumerated()), id: \.offset) { index, reference in
                        Button("\(lang.label("مەنبە")) \(index + 1)") { source = .init(id: reference) }
                    }
                    if let id = edge.book_id, NativeServices.validID(id) { Button(lang.label("كىتابنى ئېچىش")) { reader = .init(bookID: id) } }
                }.padding().frame(maxWidth: .infinity, alignment: .leading).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }.font(KitabimStyle.font(17)).padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
    private func load() async {
        loading = true; error = nil; selectedID = nil
        defer { if !Task.isCancelled { loading = false } }
        do {
            let value = try await NativeConnection.shared.json(NativeGraphData.self, "books/graph", query: query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [] : [.init(name: "q", value: lang.input(query).trimmingCharacters(in: .whitespacesAndNewlines))])
            try Task.checkCancellation()
            graph = value; hiddenTypes = []; hiddenEdges = []; revision = UUID()
        } catch is CancellationError {} catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
}

private struct GraphSourceView: View {
    @Environment(\.kitabimLanguage) private var lang
    let reference: String
    @State private var value: APIValue = .null
    @State private var error: String?
    @State private var reader: ReaderDestination?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let error { Text(lang.label(error)).foregroundStyle(.red) }
                    else if value["bookId"].text.isEmpty { ProgressView() }
                    else {
                        Text(lang.bookTitle(value)).font(KitabimStyle.font(22, relativeTo: .title2))
                        Text("\(lang.label("بەت")): \(value["pageNumber"].text)")
                        NativeMarkdown(text: value["text"].text)
                        Button(lang.label("كىتابنى ئېچىش")) { reader = .init(bookID: value["bookId"].text, page: value["pageNumber"].int ?? 1) }
                    }
                }.padding()
            }.kitabimNavigationTitle(lang.label("مەنبە"))
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(lang.label("تاقاش")) { dismiss() } } }
        }.environment(\.layoutDirection, lang.direction)
            .task(id: reference) {
                do { value = try await NativeServices.value("books/graph/chunk", query: [.init(name: "ref", value: reference)]) }
                catch is CancellationError {} catch { self.error = error.localizedDescription }
            }
            .fullScreenCover(item: $reader) { NativeReaderView(bookID: $0.bookID, initialPage: $0.page) }
    }
}
