import Foundation

// Contracts verified against services/backend/api/endpoints/*_router.py and
// apps/frontend/src/services/{searchTabsService,persistenceService}.ts.
// iOS production calls use NativeConnection for App Attest and optional user tokens.
// An injected URLSession remains available for deterministic contract tests.
struct KitabimAPI {
    let baseURL: URL
    let session: URLSession
    init(baseURL: URL = IntegrationConfig.baseURL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    func request(mode: KitabimMode, query: String, page: Int = 1) throws -> URLRequest {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count <= 500 else { throw KitabimAPIError.invalidQuery }
        let path: String
        var items = [URLQueryItem(name: "q", value: query)]
        switch mode {
        case .question: throw KitabimAPIError.signInRequired
        case .book:
            path = "books/"
            items += [.init(name: "page", value: String(page)), .init(name: "pageSize", value: "40"),
                      .init(name: "sortBy", value: "uploadDate"), .init(name: "order", value: "-1")]
        case .content:
            path = "books/content-search"
            items += [.init(name: "page", value: String(page)), .init(name: "pageSize", value: "40")]
        case .dictionary: path = "dictionary/search"
        case .history: path = "history-dictionary/search"
        case .name: path = "names-dictionary/search"
        case .proverb: path = "proverbs/search"
        case .synonym: path = "synonyms/search"
        case .english: path = "english-uyghur-dictionary/search"
        case .quran: path = "quran/search"
        case .spelling:
            path = "dictionary/check-spelling"
            items = [.init(name: "word", value: query)]
        }
        if ![.book, .content, .spelling].contains(mode) {
            items.append(.init(name: "limit", value: "20"))
        }
        return try makeRequest(path: path, items: items)
    }

    private func makeRequest(path: String, items: [URLQueryItem] = []) throws -> URLRequest {
        guard var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        else { throw KitabimAPIError.invalidResponse }
        if !items.isEmpty { components.queryItems = items }
        guard let url = components.url else { throw KitabimAPIError.invalidResponse }
        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("ug", forHTTPHeaderField: "Accept-Language")
        // Native authentication is handled by NativeConnection, never browser cookies.
        request.httpShouldHandleCookies = false
        return request
    }

    private func data(for request: URLRequest) async throws -> Data {
        #if os(iOS)
        if session === URLSession.shared, baseURL == NativeConnection.shared.baseURL, let url = request.url {
            let prefix = baseURL.path.hasSuffix("/") ? baseURL.path : baseURL.path + "/"
            guard url.path.hasPrefix(prefix) else { throw KitabimAPIError.invalidResponse }
            return try await NativeConnection.shared.send(String(url.path.dropFirst(prefix.count)), query: URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
        }
        #endif
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw KitabimAPIError.invalidResponse }
        switch response.statusCode {
        case 200..<300: return data
        case 401: throw KitabimAPIError.signInRequired
        case 403: throw KitabimAPIError.forbidden
        case 429: throw KitabimAPIError.rateLimited
        default: throw KitabimAPIError.server(response.statusCode)
        }
    }

    func search(mode: KitabimMode, query: String, page: Int = 1) async throws -> KitabimResultPage {
        let bytes = try await data(for: request(mode: mode, query: query, page: page))
        return try decodeSearch(bytes, mode: mode, query: query, page: page)
    }

    // Kept separate so fixtures and captured public responses exercise the real decoder.
    func decodeSearch(_ data: Data, mode: KitabimMode, query: String, page: Int) throws -> KitabimResultPage {
        let decoder = JSONDecoder()
        do {
            switch mode {
            case .question: throw KitabimAPIError.signInRequired
            case .book:
                let result = try decoder.decode(Books.self, from: data)
                let rows = result.books.map {
                    KitabimResultRow(id: $0.id, title: $0.title, detail: $0.author,
                        badge: "\($0.totalPages) بەت", bookID: $0.id, totalPages: $0.totalPages, coverURL: $0.coverUrl, readCount: $0.readCount)
                }
                return .init(rows: rows, total: result.total, page: result.page,
                             hasMore: !rows.isEmpty && result.page * result.pageSize < result.total)
            case .content:
                // This endpoint has camelCase hits but snake_case page_size in its envelope.
                let result = try decoder.decode(ContentHits.self, from: data)
                let rows = result.hits.map {
                    KitabimResultRow(id: $0.id, title: $0.bookTitle,
                        detail: $0.snippet, badge: "\($0.pageNumber) بەت",
                        bookID: $0.bookId, pageNumber: $0.pageNumber, coverURL: $0.bookCoverUrl)
                }
                return .init(rows: rows, total: result.total, page: result.page,
                             hasMore: !rows.isEmpty && result.page * result.pageSize < result.total)
            case .spelling:
                decoder.keyDecodingStrategy = .convertFromSnakeCase
                let result = try decoder.decode(Spelling.self, from: data)
                let rows = result.suggestions.map { KitabimResultRow(id: String($0.id), title: $0.word) }
                return .init(rows: rows, total: rows.count, page: 1, hasMore: false,
                             notice: result.isKnown ? "بۇ سۆز لۇغەتتە بار: \(result.word ?? query)" : "بۇ سۆز لۇغەتتىن تېپىلمىدى: \(query)")
            default:
                decoder.keyDecodingStrategy = .convertFromSnakeCase
                let entries = try decoder.decode([Lookup].self, from: data)
                let rows = entries.map { entry -> KitabimResultRow in
                    let definition = entry.definition?.replacingOccurrences(of: "[CRLF]", with: "\n", options: .caseInsensitive)
                    switch mode {
                    case .dictionary: return .init(id: String(entry.id), title: entry.word ?? "", detail: definition ?? "")
                    case .history:
                        return .init(id: String(entry.id), title: entry.term ?? "",
                                     detail: [entry.transliteration, definition].compactMap { $0 }.joined(separator: "\n\n"),
                                     badge: entry.isAiGenerated == true ? "AI" : "Web")
                    case .name: return .init(id: String(entry.id), title: entry.name ?? "")
                    case .proverb: return .init(id: String(entry.id), title: entry.text ?? "")
                    case .synonym: return .init(id: String(entry.id), title: entry.word ?? "", detail: (entry.synonyms ?? []).joined(separator: "، "))
                    case .english: return .init(id: String(entry.id), title: entry.english ?? "", detail: entry.uyghur ?? "", titleIsEnglish: true)
                    case .quran:
                        return .init(id: String(entry.id), title: "\(entry.surahNameUg ?? "") — \(entry.ayah ?? 0)",
                                     detail: entry.textUg ?? "", arabic: entry.textAr, ayah: entry.ayah, surah: entry.surah, surahName: entry.surahNameUg, english: entry.textEn)
                    default: preconditionFailure("Non-lookup mode")
                    }
                }
                guard rows.allSatisfy({ !$0.title.isEmpty }) else { throw KitabimAPIError.invalidResponse }
                if mode == .quran && entries.contains(where: { $0.ayah == nil || $0.surahNameUg == nil || $0.textAr == nil || $0.textUg == nil || $0.textEn == nil }) {
                    throw KitabimAPIError.invalidResponse
                }
                return .init(rows: rows, total: rows.count, page: 1, hasMore: false,
                             notice: rows.count == 20 ? "دەسلەپكى 20 نەتىجە. تېخىمۇ ئېنىق ئىزدەش سۆزى كىرگۈزۈڭ." : nil)
            }
        } catch is DecodingError { throw KitabimAPIError.invalidResponse }
    }

    func bookPage(bookID: String, page: Int) async throws -> KitabimBookPage {
        // Only server-returned book IDs are accepted as path components.
        guard NativeLinks.isValidID(bookID) else { throw KitabimAPIError.invalidResponse }
        let bytes = try await data(for: makeRequest(path: "books/\(bookID)/pages/\(page)"))
        do { return try JSONDecoder().decode(KitabimBookPage.self, from: bytes) }
        catch { throw KitabimAPIError.invalidResponse }
    }
}

private struct Books: Decodable {
    let books: [Book]
    let total: Int
    let page: Int
    let pageSize: Int
    struct Book: Decodable { let id: String; let title: String; let author: String; let totalPages: Int; let coverUrl: String?; let readCount: Int? }
}
private struct ContentHits: Decodable {
    let hits: [Hit]
    let total: Int
    let page: Int
    let pageSize: Int
    enum CodingKeys: String, CodingKey { case hits, total, page; case pageSize = "page_size" }
    struct Hit: Decodable { let id: String; let bookId: String; let bookTitle: String; let pageNumber: Int; let snippet: String; let bookCoverUrl: String? }
}
private struct Lookup: Decodable {
    let id: Int
    let word: String?
    let definition: String?
    let term: String?
    let transliteration: String?
    let isAiGenerated: Bool?
    let name: String?
    let text: String?
    let synonyms: [String]?
    let english: String?
    let uyghur: String?
    let surah: Int?
    let surahNameUg: String?
    let ayah: Int?
    let textAr: String?
    let textUg: String?
    let textEn: String?
}
private struct Spelling: Decodable {
    let isKnown: Bool
    let word: String?
    let suggestions: [Suggestion]
    struct Suggestion: Decodable { let id: Int; let word: String }
}
