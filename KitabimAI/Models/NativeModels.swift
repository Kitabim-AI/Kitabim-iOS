import Foundation

// Flexible envelopes are used for discovery/history endpoints; core book/auth types stay typed.
nonisolated enum APIValue: Codable, Sendable {
    case object([String: APIValue]), array([APIValue]), string(String), number(Double), bool(Bool), null
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let x = try? c.decode(Bool.self) { self = .bool(x) }
        else if let x = try? c.decode(Double.self) { self = .number(x) }
        else if let x = try? c.decode(String.self) { self = .string(x) }
        else if let x = try? c.decode([APIValue].self) { self = .array(x) }
        else { self = .object(try c.decode([String: APIValue].self)) }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .object(let x): try c.encode(x)
        case .array(let x): try c.encode(x)
        case .string(let x): try c.encode(x)
        case .number(let x): try c.encode(x)
        case .bool(let x): try c.encode(x)
        case .null: try c.encodeNil()
        }
    }
    subscript(_ key: String) -> APIValue { if case .object(let value) = self { return value[key] ?? .null }; return .null }
    var list: [APIValue] { if case .array(let value) = self { return value }; return [] }
    var text: String { if case .string(let value) = self { return value }; if case .number(let n) = self { return String(Int(n)) }; return "" }
    var int: Int? { if case .number(let value) = self { return Int(value) }; return nil }
    var flag: Bool { if case .bool(let value) = self { return value }; return false }
    func decoded<T: Decodable>(_ type: T.Type) throws -> T { try JSONDecoder().decode(type, from: JSONEncoder().encode(self)) }
    static func body(_ values: [String: APIValue]) throws -> Data { try JSONEncoder().encode(APIValue.object(values)) }
}

nonisolated struct NativeBook: Decodable, Identifiable, Sendable {
    let id: String
    let title: String
    let author: String
    let titleEn: String?
    let authorEn: String?
    private let title_en: String?
    private let author_en: String?
    var english: EnglishBookMetadata {
        .init(title: titleEn ?? title_en, author: authorEn ?? author_en, volume: volume)
    }
    let totalPages: Int
    let coverUrl: String?
    let volume: Int?
    let categories: [String]?
    let hasSummary: Bool?
    let contentPageOffset: Int?
    let readCount: Int?
}

nonisolated enum NativeLinks {
    // Preserve the original message for sharing, speech and persistence.
    static func answerMarkdown(_ text: String) -> String {
        let label = #"(?:\*{2})?مەنبە(?:لەر)?[ \t]*(?:\*{2})?[:：](?:\*{2})?[ \t]*"#
        return text.replacingOccurrences(of: label, with: "\n**مەنبە**\n", options: .regularExpression)
            .replacingOccurrences(of: #"[ \t]*\n(?:[ \t]*\n)+(?=\*\*مەنبە\*\*)"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"(\*\*مەنبە\*\*)\s*\n\s*"#, with: "$1\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isValidID(_ id: String) -> Bool {
        guard !id.isEmpty, id.count <= 256, id != ".", !id.contains("..") else { return false }
        let forbidden = CharacterSet(charactersIn: "/\\%?#")
            .union(.whitespacesAndNewlines)
            .union(.controlCharacters)
        return id.unicodeScalars.allSatisfy { !forbidden.contains($0) }
    }
    static func isAllowedExternalURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "https" || scheme == "mailto"
    }
    static func cover(_ value: String?, bookID: String, origin: URL = URL(string: "https://kitabim.ai")!) -> URL? {
        let raw = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fallback = origin.appendingPathComponent("api/covers").appendingPathComponent(bookID + ".jpg")
        guard !raw.isEmpty else { return fallback }
        guard let resolved = URL(string: raw, relativeTo: origin)?.absoluteURL,
              let scheme = resolved.scheme?.lowercased(),
              ["https", "http"].contains(scheme) else { return fallback }
        // HTTP is allowed only for loopback development; never downgrade remote cover requests.
        if scheme == "http" && !["localhost","127.0.0.1","::1"].contains(resolved.host?.lowercased() ?? "") { return fallback }
        return resolved
    }
    static func share(bookID: String, page: Int? = nil) -> URL {
        var url = IntegrationConfig.baseURL.appendingPathComponent("share")
        url.appendPathComponent(page == nil ? "book" : "page")
        url.appendPathComponent(bookID)
        if let page { url.appendPathComponent(String(page)) }
        return url
    }
    static func answerShare(_ eval: Int) -> URL {
        let base = IntegrationConfig.baseURL.appendingPathComponent("share/qa")
        guard var c = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return base }
        c.queryItems = [.init(name: "id", value: String(eval))]
        return c.url ?? base
    }
    static func citation(_ url: URL) -> (String, Int)? {
        guard url.scheme?.lowercased() == "ref" else { return nil }
        let pieces = url.absoluteString.dropFirst(4).split(separator: ":", maxSplits: 1)
        guard let rawID = pieces.first else { return nil }
        let id = String(rawID)
        guard isValidID(id) else { return nil }
        let page = pieces.count > 1 ? Int(pieces[1].split(separator: ",").first ?? "1") ?? 1 : 1
        return (id, max(1, page))
    }
}

nonisolated struct NativeUser: Decodable, Sendable {
    let id: String
    let email: String
    let display_name: String
    let avatar_url: String?
    let role: String
    let provider: String?
}

nonisolated struct NativeChatRequest: Encodable, Sendable {
    let question: String
    var bookId: String? = nil
    var isGlobal = true
    var conversationId: String? = nil
    var currentPage: Int? = nil
    var contextBookIds: [String] = []
    var exactPhrase = false
    var fromSampleQuestion = false
    var sampleEvalId: Int? = nil
    static let invalidQuestion = "سوئالنى ئۇيغۇرچە ياكى ئىنگلىزچە 1–500 ھەرپ بىلەن يېزىڭ."

    // Match the backend ChatRequest validator, including its Unicode code point limit.
    static func valid(_ text: String) -> Bool {
        (1...500).contains(text.unicodeScalars.count) && text.unicodeScalars.contains {
            (0x41...0x5a).contains($0.value) || (0x61...0x7a).contains($0.value) ||
            (0x0400...0x04ff).contains($0.value) ||
            (0x0600...0x06ff).contains($0.value) || (0xfb50...0xfdff).contains($0.value) || (0xfe70...0xfeff).contains($0.value)
        }
    }
}

nonisolated struct NativeChatEvent: Decodable, Sendable {
    let type: String?
    let tool: APIValue?
    let found: APIValue?
    let before: APIValue?
    let after: APIValue?

    // Only public activity labels and counts are displayed, never raw model text.
    var activity: String? {
        if chunk?.isEmpty == false || correction?.isEmpty == false { return "جاۋاب ھاسىل قىلىۋاتىمەن" }
        switch type {
        case "planning": return "سوئالىڭىزنى ئانالىز قىلىۋاتىمەن"
        case "agent_thinking": return "ئويلىنىۋاتىمەن"
        case "decompose": return "سوئالىڭىزنى پارچىلاۋاتىمەن"
        case "answer_start": return "جاۋاب ھاسىل قىلىۋاتىمەن"
        case "grading":
            if let kept = after?.int, let total = before?.int { return "\(kept)/\(total) پارچە مەزمۇن تاللاندى" }
            return "ئەڭ مۇۋاپىق مەزمۇننى تاللاۋاتىمەن"
        case "tool_result":
            guard let count = found?.int else { return nil }
            switch tool?.text {
            case "search_chunks", "exact_phrase_search":
                return count == 0 ? "مەزمۇن تېپىلمىدى" : "\(count) پارچە مەزمۇن تاپتىم"
            case "query_knowledge_graph":
                return count == 0 ? "مۇناسىۋەت تېپىلمىدى" : "\(count) مۇناسىۋەت تاپتىم"
            case "search_books_by_summary", "find_books_by_title", "get_books_by_author", "search_catalog":
                return count == 0 ? "كىتاب تېپىلمىدى" : "\(count) پارچە كىتاب تاپتىم"
            case "rewrite_query", "get_current_page": return nil
            default: return "\(count) نەتىجە تېپىلدى"
            }
        case "tool_call":
            switch tool?.text {
            case "search_chunks": return "مۇناسىۋەتلىك مەزمۇنلارنى ئىزدەۋاتىمەن"
            case "search_books_by_summary": return "كىتاب ئىزدەۋاتىمەن"
            case "find_books_by_title": return "كىتاب نامى بويىچە ئىزدەۋاتىمەن"
            case "rewrite_query": return "سوئالىڭىزنى قايتا قۇراشتۇرۋاتىمەن"
            case "get_book_author": return "ئاپتورنى ئىزدەۋاتىمەن"
            case "get_books_by_author": return "ئاپتورنىڭ كىتابلىرىنى ئىزدەۋاتىمەن"
            case "search_catalog": return "كىتابلار تىزىملىكىنى تەكشۈرۋاتىمەن"
            case "get_book_summary": return "قىسقىچە مەزمۇنلارنى ئوقۇۋاتىمەن"
            case "get_sister_volumes": return "كىتابلارنىڭ باشقا توملېرىنى ئىزدەۋاتىمەن"
            case "get_current_page": return "ھازىرقى بەتنى ئوقۇۋاتىمەن"
            case "query_knowledge_graph": return "بىلىم گىرافىنى تەكشۈرۋاتىمەن"
            default: return "مۇناسىۋەتلىك مەزمۇنلارنى ئىزدەۋاتىمەن"
            }
        default: return nil
        }
    }
    let chunk: String?
    let correction: String?
    let done: Bool?
    let error: String?
    let conversationId: String?
    let contextBookIds: [String]?
    let evalId: Int?
    let messageId: String?
    let usage: APIValue?
    let cost: APIValue?
}

// Parse raw bytes: Foundation AsyncSequence.lines drops empty lines, which are
// significant SSE event boundaries. Buffer bytes before decoding UTF-8 so a
// multi-byte Uyghur character can cross any network read boundary safely.
nonisolated struct NativeSSEParser {
    private var lines: [String] = []
    private var lineBytes = Data()
    private var previousWasCR = false
    private var firstLine = true
    private var frameBytes = 0
    private let maximumFrameBytes = 4 * 1024 * 1024

    mutating func consume(_ byte: UInt8) throws -> NativeChatEvent? {
        if previousWasCR {
            previousWasCR = false
            if byte == 10 { return nil } // CRLF is one line ending.
        }
        frameBytes += 1
        guard frameBytes <= maximumFrameBytes else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Chat event exceeded the size limit."))
        }
        if byte == 13 || byte == 10 {
            previousWasCR = byte == 13
            return try finishLine()
        }
        lineBytes.append(byte)
        return nil
    }

    private mutating func finishLine() throws -> NativeChatEvent? {
        guard let line = String(data: lineBytes, encoding: .utf8) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Chat event was not valid UTF-8."))
        }
        lineBytes.removeAll(keepingCapacity: true)
        return try consume(line)
    }

    mutating func consume(_ input: String) throws -> NativeChatEvent? {
        var line = input
        if firstLine {
            firstLine = false
            if line.hasPrefix("\u{FEFF}") { line.removeFirst() }
        }
        if line.isEmpty { return try flush() }
        if line.hasPrefix("data:") {
            var value = String(line.dropFirst(5)); if value.hasPrefix(" ") { value.removeFirst() }
            lines.append(value)
        }
        return nil
    }

    // Flush a final event even if the server closes without a trailing blank line.
    mutating func finish() throws -> NativeChatEvent? {
        if !lineBytes.isEmpty, let event = try finishLine() { return event }
        return try flush()
    }

    mutating func flush() throws -> NativeChatEvent? {
        frameBytes = 0
        guard !lines.isEmpty else { return nil }
        let payload = lines.joined(separator: "\n"); lines.removeAll()
        return try JSONDecoder().decode(NativeChatEvent.self, from: Data(payload.utf8))
    }
}

nonisolated extension APIValue {
    var answerCostLabel: String? {
        guard case .number(let amount) = self["costUsd"], amount >= 0 else { return nil }
        let locale = Locale(identifier: "en_US_POSIX")
        let dollars = amount > 0 && amount < 0.0001 ? "<$0.0001" : String(format: "$%.4f", locale: locale, amount)
        let label = "جاۋاب تەننەرقى: ‎\(dollars)‎"
        guard let input = self["inputTokens"].int, let output = self["outputTokens"].int else { return label }
        let total = input + output
        let tokens = total < 1000 ? String(total) : String(format: "%.1fK", locale: locale, Double(total) / 1000)
        return "\(label)، ‎\(tokens)‎ توكېن"
    }
}

nonisolated enum NativeCatalog {
    static let keyboard = ["چۋېرتيۇڭوپ", "ھسداەىقكل", "زشغۈبنمئ", "ژفگخجۆ"]
    static let alphabet = "ئا ئە ب پ ت ج چ خ د ر ز ژ س ش غ ف ق ك گ ڭ ل م ن ھ ئو ئۇ ئۆ ئۈ ۋ ئې ئى ي".components(separatedBy: " ")
    static let historyGroups = Dictionary(uniqueKeysWithValues: zip(alphabet,
        "A E B P T J CH X D R Z ZH S SH GH F Q K G NG L M N H O U OE UE W EE I Y".components(separatedBy: " ")))

    static func books(query: String, category: String, sort: String, page: Int) -> [URLQueryItem] {
        var items = [URLQueryItem(name: "page", value: String(page)), .init(name: "pageSize", value: "40"),
                     .init(name: "sortBy", value: sort == "shortest" ? "totalPages" : sort), .init(name: "order", value: sort == "shortest" || sort == "title" || sort == "author" ? "1" : "-1")]
        // As on the website, omit groupByWork so each volume counts.
        for (key, raw) in [("q", query), ("category", category)] {
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { items.append(.init(name: key, value: value)) }
        }
        return items
    }

    static func count(_ number: Int) -> String {
        number.formatted(.number.locale(Locale(identifier: "en_US")))
    }

    static func bookmarkGroups(_ items: [APIValue], matching query: String) -> [[APIValue]] {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = items.filter { item in
            key.isEmpty || ["bookTitle", "bookTitleEn", "quoteText", "name"].contains { item[$0].text.localizedCaseInsensitiveContains(key) }
        }
        let grouped = Dictionary(grouping: filtered) { $0["bookId"].text }
        var seen = Set<String>()
        return filtered.compactMap { item in
            let id = item["bookId"].text
            guard seen.insert(id).inserted else { return nil }
            return grouped[id]?.sorted { ($0["pageNumber"].int ?? 0) < ($1["pageNumber"].int ?? 0) }
        }
    }
}
