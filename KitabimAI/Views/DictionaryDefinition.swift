import SwiftUI

/// Keep definitions selectable as one paragraph, including the original brackets.
struct DictionaryDefinition: View {
    @Environment(\.kitabimLanguage) private var lang
    let text: String

    static func formatted(_ value: String) -> AttributedString {
        let plain = value.replacingOccurrences(of: "[CRLF]", with: "\n", options: .caseInsensitive)
        var result = AttributedString(plain)
        for match in plain.matches(of: #/\[[^\[\]\r\n]+\]/#) {
            guard let range = Range(match.range, in: result) else { continue }
            result[range].inlinePresentationIntent = .stronglyEmphasized
            result[range].foregroundColor = Color.primary
        }
        return result
    }

    var body: some View {
        Text(Self.formatted(lang.display(text)))
            .foregroundStyle(.secondary)
            .lineSpacing(6)
    }
}
