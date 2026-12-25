import SwiftUI

nonisolated enum BookBlock: Sendable {
    case heading(Int, String), paragraph(String), quote(String), rule
    case table([[String]]), entry(String, Int), code(String)

    static func number(_ value: String) -> Int? {
        let digits = value.compactMap(\.wholeNumberValue)
        guard !digits.isEmpty, digits.count <= 5, digits.allSatisfy({ $0 < 10 }) else { return nil }
        let n = digits.reduce(0) { $0 * 10 + $1 }
        return n > 0 ? n : nil
    }

    static func target(_ line: String, offset: Int) -> Int? {
        let clean = line.trimmingCharacters(in: CharacterSet(charactersIn: " |*•+-\t"))
        let cells = clean.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        let cell = cells.reversed().first { !$0.isEmpty && $0.allSatisfy(\.isNumber) }
        let suffix = clean.reversed().prefix { $0.isNumber }
        let prefix = clean.prefix { $0.isNumber }
        let first = clean.dropFirst(prefix.count).first
        let candidate = cell ?? (!suffix.isEmpty ? String(suffix.reversed()) : (first?.isWhitespace == true ? String(prefix) : ""))
        guard let page = number(candidate), offset >= 0, page <= Int.max - offset else { return nil }
        return page + offset
    }

    static func parse(_ source: String, toc: Bool, offset: Int) -> [Self] {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let leaders = #"(?:[.·•∙⋅。]\s*){4,}|…{2,}|_{4,}|-{4,}"#
        let nonempty = lines.filter { !$0.isEmpty }
        let tableNumbers = nonempty.filter { $0.range(of: #"^\|.*\|\s*\d+\s*\|?$"#, options: .regularExpression) != nil }.count
        let contents = toc || source.contains("مۇندەرىجە") ||
            nonempty.filter { !$0.hasPrefix("|") && $0.range(of: leaders, options: .regularExpression) != nil }.count >= 2 ||
            (tableNumbers >= 3 && tableNumbers * 10 >= nonempty.count * 3)
        var blocks: [Self] = []
        var i = 0
        while i < lines.count {
            var line = lines[i]
            i += 1
            if line.isEmpty { continue }
            if line.hasPrefix("```") {
                let start = i
                while i < lines.count && !lines[i].hasPrefix("```") { i += 1 }
                blocks.append(.code(lines[start..<i].joined(separator: "\n")))
                i += 1
                continue
            }
            let level = line.prefix { $0 == "#" }.count
            if (1...6).contains(level) {
                blocks.append(.heading(level, String(line.dropFirst(level)).trimmingCharacters(in: .whitespaces)))
                continue
            }
            if line.range(of: #"^(-{3,}|\*{3,}|_{3,})$"#, options: .regularExpression) != nil {
                blocks.append(.rule); continue
            }
            if line.hasPrefix("|") || (line.contains("|") && i < lines.count &&
                lines[i].contains("|") && lines[i].allSatisfy({ "-: |".contains($0) })) {
                var rows = [[String]]()
                i -= 1
                while i < lines.count && lines[i].contains("|") {
                    let row = lines[i].trimmingCharacters(in: CharacterSet(charactersIn: "|"))
                    i += 1
                    if row.allSatisfy({ "-: |".contains($0) }) { continue }
                    let cells = row.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                    if contents, let page = target(row, offset: offset) {
                        if !rows.isEmpty { blocks.append(.table(rows)); rows = [] }
                        blocks.append(.entry(cells.joined(separator: "    "), page))
                    } else { rows.append(cells) }
                }
                if !rows.isEmpty { blocks.append(.table(rows)) }
                continue
            }
            if contents {
                if i < lines.count, !lines[i].isEmpty, lines[i].allSatisfy(\.isNumber),
                   line.range(of: leaders, options: .regularExpression) != nil {
                    line += " " + lines[i]; i += 1
                }
                if let page = target(line, offset: offset), !line.allSatisfy(\.isNumber) {
                    blocks.append(.entry(line, page)); continue
                }
            }
            if line.hasPrefix(">") { blocks.append(.quote(String(line.dropFirst()))); continue }
            if ["- ", "* ", "+ "].contains(String(line.prefix(2))) { line = "• " + line.dropFirst(2) }
            blocks.append(.paragraph(line))
        }
        return blocks
    }
}

struct BookMarkdown: View {
    @Environment(\.kitabimLanguage) private var lang
    let blocks: [BookBlock]
    let size: CGFloat
    let bookID: String
    let limit: Int
    let jump: (Int) -> Void

    private func inline(_ value: String) -> Text {
        let value = lang.readingScript.display(value, markdown: true)
        let parsed = try? AttributedString(markdown: value, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
        return Text(parsed ?? AttributedString(value))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(blocks.indices, id: \.self) { index in
                switch blocks[index] {
                case let .heading(level, title):
                    inline(title).font(KitabimStyle.font(size * [1.55, 1.35, 1.2, 1.12, 1.06, 1][level - 1]).bold())
                        .padding(.top, 10).accessibilityAddTraits(.isHeader)
                case let .paragraph(value): inline(value)
                case let .quote(value):
                    inline(value).padding(12).background(KitabimStyle.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                case .rule: Divider()
                case let .code(value): Text(verbatim: value).font(.system(.body, design: .monospaced))
                case let .entry(title, page):
                    Button { jump(page) } label: {
                        HStack {
                            inline(title).underline().multilineTextAlignment(.leading)
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.forward").font(.caption)
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }.disabled(!(1...limit).contains(page))
                case let .table(rows):
                    ScrollView(.horizontal) {
                        Grid(alignment: .leading, horizontalSpacing: 1, verticalSpacing: 1) {
                            ForEach(rows.indices, id: \.self) { r in
                                GridRow {
                                    ForEach(rows[r].indices, id: \.self) { c in
                                        inline(rows[r][c]).fontWeight(r == 0 ? .bold : .regular)
                                            .frame(minWidth: 88, maxWidth: 240, alignment: .leading).padding(8)
                                            .background(KitabimStyle.blue.opacity(r == 0 ? 0.15 : 0.05))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }.font(KitabimStyle.font(size)).lineSpacing(8).tint(KitabimStyle.blue)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, lang.readingScript.direction)
            .environment(\.openURL, OpenURLAction { url in
                let link = url.absoluteString
                for prefix in ["ref:\(bookID):", "#page-", "#page=", "page:"] where link.hasPrefix(prefix) {
                    if let page = Int(link.dropFirst(prefix.count).prefix(while: \.isNumber)), (1...limit).contains(page) {
                        jump(page)
                    }
                    return .handled
                }
                return NativeLinks.isAllowedExternalURL(url) ? .systemAction : .discarded
            })
    }
}
