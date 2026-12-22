import Foundation
import Combine

@MainActor
final class KitabimSearchStore: ObservableObject {
    @Published private(set) var rows: [KitabimResultRow] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var error: String?
    @Published private(set) var total = 0
    @Published private(set) var hasMore = false
    @Published private(set) var notice: String?
    @Published private(set) var hasSearched = false
    private let api: KitabimAPI
    private var generation = UUID()
    private var activeMode: KitabimMode = .question
    private var activeQuery = ""
    private var page = 1

    init(api: KitabimAPI? = nil) { self.api = api ?? KitabimAPI() }

    func search(mode: KitabimMode, query: String, debounce: Bool = true) async {
        let token = UUID()
        generation = token
        activeMode = mode
        activeQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        rows = []; total = 0; hasMore = false; error = nil; notice = nil
        hasSearched = false; isLoading = false; isLoadingMore = false; page = 1
        guard mode != .question, activeQuery.count >= mode.minimumQueryLength else { return }
        isLoading = true
        defer { if generation == token { isLoading = false } }
        do {
            if debounce { try await Task.sleep(nanoseconds: 300_000_000) }
            try Task.checkCancellation()
            let result = try await api.search(mode: mode, query: activeQuery)
            try Task.checkCancellation()
            guard generation == token else { return }
            rows = result.rows; total = result.total; page = result.page
            hasMore = result.hasMore; notice = result.notice; hasSearched = true
        } catch {
            guard generation == token, !Task.isCancelled else { return }
            self.error = Self.message(error)
        }
    }

    func loadMore() async {
        guard hasMore, !isLoading, !isLoadingMore else { return }
        let token = generation
        let mode = activeMode, query = activeQuery, nextPage = page + 1
        isLoadingMore = true; error = nil
        defer { if generation == token { isLoadingMore = false } }
        do {
            let result = try await api.search(mode: mode, query: query, page: nextPage)
            try Task.checkCancellation()
            guard generation == token else { return }
            var seen = Set(rows.map(\.id))
            rows += result.rows.filter { seen.insert($0.id).inserted }
            total = result.total; page = result.page; hasMore = result.hasMore
        } catch {
            guard generation == token, !Task.isCancelled else { return }
            self.error = Self.message(error)
        }
    }

    static func message(_ error: Error) -> String {
        #if os(iOS)
        if let error = error as? ConnectionError { return error.localizedDescription }
        #endif
        if let error = error as? KitabimAPIError { return error.localizedDescription }
        if let error = error as? URLError, error.code == .timedOut {
            return "ئۇلىنىش ۋاقتى توشتى. قايتا سىناڭ."
        }
        return "تورغا ئۇلىنالمىدى. تور ئۇلىنىشىنى تەكشۈرۈپ قايتا سىناڭ."
    }
}
