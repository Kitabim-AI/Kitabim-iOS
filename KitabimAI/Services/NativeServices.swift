import Foundation

@MainActor enum NativeServices {
    static var client: NativeConnection { .shared }
    static func value(_ path: String, method: String = "GET", query: [URLQueryItem] = [], body: [String: APIValue]? = nil) async throws -> APIValue {
        try await client.json(APIValue.self, path, method: method, query: query, body: body.map { try APIValue.body($0) })
    }
    static func book(_ id: String) async throws -> NativeBook {
        guard validID(id) else { throw ConnectionError.invalidResponse }
        return try await client.json(NativeBook.self, "books/\(id)")
    }
    static func validID(_ id: String) -> Bool { NativeLinks.isValidID(id) }
    static func progress(_ id: String, page: Int) async throws {
        guard validID(id) else { throw ConnectionError.invalidResponse }
        _ = try await value("bookmarks/progress/\(id)", method: "PUT", body: ["page_number": .number(Double(page))])
    }
    static func bookmark(_ id: String, page: Int, name: String, quote: String) async throws {
        guard validID(id) else { throw ConnectionError.invalidResponse }
        _ = try await value("bookmarks/\(id)", method: "POST", body: ["page_number": .number(Double(page)), "name": .string(name), "quote_text": .string(quote)])
    }
    static func featuredQuestions(language: KitabimLanguage) async throws -> [APIValue] {
        try await value("questions/featured", query: [
            .init(name: "limit", value: "20"), .init(name: "language", value: language.rawValue)
        ]).list
    }

    static func featuredAnswer(_ item: APIValue) async throws -> APIValue {
        var q = [URLQueryItem(name: "question", value: item["question"].text)]
        if let id = item["id"].int { q.append(.init(name: "eval_id", value: String(id))) }
        return try await value("questions/featured/answer", query: q)
    }
    static func stream(_ body: NativeChatRequest, event: @escaping @MainActor (NativeChatEvent) -> Void) async throws {
        guard NativeChatRequest.valid(body.question) else { throw ConnectionError.configuration(NativeChatRequest.invalidQuestion) }
        let (bytes, _) = try await client.stream("chat/stream", body: JSONEncoder().encode(body), accept: "text/event-stream")
        var parser = NativeSSEParser(), completed = false
        for try await byte in bytes {
            try Task.checkCancellation()
            if let decoded = try parser.consume(byte) {
                if let error = decoded.error { throw ConnectionError.configuration(error) }
                event(decoded)
                if decoded.done == true { completed = true; break }
            }
        }
        if !completed, let decoded = try parser.finish() {
            if let error = decoded.error { throw ConnectionError.configuration(error) }
            event(decoded); completed = decoded.done == true
        }
        guard completed else { throw ConnectionError.interruptedStream }
    }
}
