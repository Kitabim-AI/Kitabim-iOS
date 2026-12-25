import Foundation

enum KitabimMode: Int, CaseIterable, Identifiable, Sendable {
    case question, book, content, history, dictionary, quran, proverb, name, synonym, spelling, english
    var id: Int { rawValue }
    var title: String {
        ["سوئال", "كىتاب", "مەزمۇن", "تارىخ", "لۇغەت", "قۇرئان", "ماقال-تەمسىل", "ئىسىم", "مەنىداش", "ئىملا", "ئىنگلىزچە"][rawValue]
    }
    var placeholder: String {
        ["كۇتۇپخانىمىزدىكى كىتابلار ھەققىدە سوئال سوراڭ...",
         "كىتاب نامى، ئاپتورى ياكى تۈرى بويىچە كىتاب ئىزدەڭ...",
         "تېكىست ئۈزۈندىسى بويىچە كىتاب ئىزدەڭ...",
         "تارىخىي ئاتالغۇلار، شەخسلەر ياكى ۋەقەلەرنى ئىزدەڭ...",
         "ئۇيغۇرچە ئىزاھلىق لۇغەتتىن سۆز-ئىبارىلەرنى ئىزدەڭ...",
         "قۇرئان كەرىمدىن ھالقىلىق سۆز بويىچە سۈرە ياكى ئايەت ئىزدەڭ...",
         "ماقال-تەمسىللەر ياكى ھېكمەتلىك سۆزلەرنى ئىزدەڭ...",
         "ئۇيغۇر كىشى ئىسىملېرىنى ئىزدەڭ...",
         "مەنىداش سۆزلەر لۇغىتىدىن سۆز-ئىبارىلەرنى ئىزدەڭ...",
         "سۆز-ئىبارىلەرنى كىرگۈزۈپ ئىملا تەكشۈرۈڭ...",
         "...ئىنگلىزچە سۆز كىرگۈزۈپ تەرجىمىسىنى ئىزدەڭ"][rawValue]
    }
    var minimumQueryLength: Int {
        switch self {
        case .book: return 3
        case .content, .quran: return 2
        default: return 1
        }
    }
    var website: URL {
        let path: String
        switch self {
        case .question: path = "chat"
        case .book, .content: path = "library"
        case .quran: path = "quran"
        default: path = "dictionary"
        }
        return URL(string: "https://kitabim.ai/\(path)")!
    }
}

// An optional UI integration callback, NOT an assumed server/API contract.
// Your existing service can receive these values and present its own results.
struct KitabimSearchRequest {
    let text: String
    let mode: KitabimMode
}

struct KitabimResultRow: Identifiable, Sendable {
    let id: String
    let title: String
    var detail: String = ""
    var arabic: String? = nil
    var ayah: Int? = nil
    var surah: Int? = nil
    var surahName: String? = nil
    var verseCaption: String {
        guard let surah, let surahName, let ayah else { return title }
        return "\(surah)-سۈرە: \(surahName) — \(ayah)-ئايەت"
    }

    // Match the website's display shaping without changing the source verse.
    var verseDisplay: String {
        guard let arabic, !arabic.isEmpty else { return "" }
        var text = ""
        for scalar in arabic.unicodeScalars {
            switch scalar.value {
            case 0x06E1: text += "\u{0652}"
            case 0x0671: text += "ا"
            case 0x06D6...0x06DC, 0x06DF...0x06E0, 0x06E2...0x06ED: continue
            default: text.unicodeScalars.append(scalar)
            }
        }
        guard let ayah, ayah > 0, !text.hasSuffix("﴾") else { return text }
        let digits = String(ayah).compactMap { $0.wholeNumberValue }.map { String(UnicodeScalar(0x0660 + $0)!) }.joined()
        return "\(text) ﴿\(digits)﴾"
    }

    var english: String? = nil
    var badge: String? = nil
    var bookID: String? = nil
    var pageNumber: Int = 1
    var totalPages: Int? = nil
    var coverURL: String? = nil
    var readCount: Int? = nil
    var titleIsEnglish = false
    var englishBook = EnglishBookMetadata()
}

struct KitabimResultPage: Sendable {
    var rows: [KitabimResultRow]
    let total: Int
    let page: Int
    let hasMore: Bool
    var notice: String? = nil
}

struct KitabimBookPage: Decodable, Sendable {
    let pageNumber: Int
    let text: String?
    let status: String
}

enum KitabimAPIError: LocalizedError {
    case signInRequired, forbidden, rateLimited, server(Int), invalidResponse, invalidQuery
    var errorDescription: String? {
        switch self {
        case .signInRequired: return "بۇ ئىقتىدار ئۈچۈن تىزىملىتىپ كىرىڭ."
        case .forbidden: return "بۇ مەزمۇننى كۆرۈش ھوقۇقى يوق ياكى مېھمان ئوقۇش چېكىگە يەتتىڭىز."
        case .rateLimited: return "تەلەپلەر بەك كۆپ. سەل ساقلاپ قايتا سىناڭ."
        case .server(let status): return "مۇلازىمېتىر خاتالىقى (\(status)). قايتا سىناڭ."
        case .invalidResponse: return "مۇلازىمېتىرنىڭ جاۋابىنى ئوقۇغىلى بولمىدى."
        case .invalidQuery: return "ئىزدەش تېكىستى 500 ھەرپتىن ئېشىپ كەتمىسۇن."
        }
    }
}

extension KitabimMode {
    static let homeTabs: [Self] = [.question, .book, .content, .history, .proverb, .dictionary, .quran]
    static let dictionarySources: [Self] = [.dictionary, .name, .synonym, .spelling, .english]
    var homeTab: Self { Self.dictionarySources.contains(self) ? .dictionary : self }
    static func savedSource(_ value: Int) -> Self {
        guard let item = Self(rawValue: value), dictionarySources.contains(item) else { return .dictionary }
        return item
    }
    var translationKey: String {
        switch self {
        case .question: "ask"
        case .book: "books"
        case .content: "content"
        case .history: "history"
        case .dictionary: "dictionary"
        case .quran: "quran"
        case .proverb: "proverbs"
        case .name: "names"
        case .synonym: "synonyms"
        case .spelling: "spellCheck"
        case .english: "enUg"
        }
    }
}
