import Foundation

nonisolated struct BookSummary {
    let original: String
    let english: String
    let updated: Date?

    init(_ result: APIValue) {
        original = result.text.isEmpty ? result["summary"].text : result.text
        english = ["summary_en", "summaryEn"].map { result[$0].text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? ""
        let stamp = [result["generated_at"].text, result["generatedAt"].text].first { !$0.isEmpty }
        updated = stamp.flatMap(Self.date)
    }

    private static func date(_ value: String) -> Date? {
        let parser = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [[.withInternetDateTime, .withFractionalSeconds], .withInternetDateTime] {
            parser.formatOptions = options
            if let date = parser.date(from: value) ?? parser.date(from: value + "Z") { return date }
        }
        return nil
    }

    struct Line {
        var number: String?
        var heading: String?
        var bullet = false
        var body = ""
    }

    static func lines(_ text: String) -> [Line] {
        text.split(whereSeparator: \.isNewline).compactMap { raw -> Line? in
            var line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { return nil }
            let heading = line.hasPrefix("#")
            if heading { line = String(line.drop(while: { $0 == "#" })).trimmingCharacters(in: .whitespaces) }
            let numberText = line.hasPrefix("**") ? line.dropFirst(2) : line[...]
            let digits = numberText.prefix(while: \.isNumber)
            let rest = numberText.dropFirst(digits.count)
            let numbered = !digits.isEmpty && (rest.hasPrefix(". ") || rest.hasPrefix(".** "))
            let bullet = ["- ", "* ", "• ", "+ "].contains { line.hasPrefix($0) }
            if numbered { line = String(rest.dropFirst()).trimmingCharacters(in: .whitespaces) }
            if bullet { line = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
            let number = numbered ? String(digits) : nil
            if numbered || bullet || heading, let colon = line.prefix(80).firstIndex(where: { $0 == ":" || $0 == "：" }),
               !line[colon...].hasPrefix("://") {
                let prefix = String(line[..<colon])
                let title = prefix.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
                var body = String(line[line.index(after: colon)...])
                if body.hasPrefix("**") { body.removeFirst(2) }
                body = body.trimmingCharacters(in: .whitespaces)
                if bullet { return Line(bullet: true, body: "**" + title + ":** " + body) }
                return Line(number: number, heading: title, body: body)
            }
            if heading || (numbered && (line.count < 55 || line.hasSuffix("**"))) {
                return Line(number: number, heading: line.replacingOccurrences(of: "**", with: ""))
            }
            return Line(number: number, bullet: bullet, body: line)
        }
    }
}
