import Foundation

nonisolated struct EnglishBookMetadata: Sendable {
    var title: String?
    var author: String?
    var volume: Int?
}

extension KitabimLanguage {
    func preferred(_ original: String, english: String?) -> String {
        guard self == .en, let translation = english?.trimmingCharacters(in: .whitespacesAndNewlines),
              !translation.isEmpty else { return original }
        return translation
    }

    func bookTitle(_ original: String, _ metadata: EnglishBookMetadata) -> String {
        let title = preferred(original, english: metadata.title)
        if self == .en, let volume = metadata.volume { return "\(title) (Volume \(volume))" }
        return display(title)
    }

    func bookAuthor(_ original: String, _ metadata: EnglishBookMetadata) -> String {
        display(preferred(original, english: metadata.author))
    }

    func bookTitle(_ item: APIValue) -> String {
        bookTitle(item["bookTitle"].text, .init(title: item["bookTitleEn"].text, volume: item["bookVolume"].int))
    }
}
