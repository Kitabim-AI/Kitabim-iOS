import SwiftUI

struct BookSummaryView: View {
    @Environment(\.kitabimLanguage) private var lang
    @Environment(\.colorScheme) private var scheme
    let bookID: String
    let title: String
    let author: String
    let english: EnglishBookMetadata
    let cover: String?
    let summary: BookSummary?
    var fontSize: CGFloat = 17

    private var accent: Color { scheme == .dark ? .cyan : KitabimStyle.blue }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                NativeCover(bookID: bookID, value: cover)
                    .frame(width: 94, height: 134).clipShape(RoundedRectangle(cornerRadius: 9))
                    .shadow(color: .black.opacity(0.3), radius: 6, y: 4)
                VStack(alignment: .leading, spacing: 8) {
                    Text(lang.bookTitle(title, english))
                        .font(lang == .ug ? KitabimStyle.font(21).bold() : .title3.bold())
                        .foregroundStyle(.white).accessibilityAddTraits(.isHeader)
                    Text(lang.bookAuthor(author, english))
                        .font(lang == .ug ? KitabimStyle.font(16) : .subheadline.weight(.semibold))
                        .foregroundStyle(Color(red: 1, green: 0.84, blue: 0.47))
                }.fixedSize(horizontal: false, vertical: true)
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [Color(red: 0.07, green: 0.12, blue: 0.21), KitabimStyle.blue],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 18))
            if let summary {
                let useEnglish = lang == .en && !summary.english.isEmpty
                let script = useEnglish ? lang : lang.readingScript
                let text = script.display(useEnglish ? summary.english : summary.original, markdown: true)
                if text.isEmpty {
                    Text(lang.label("بۇ كىتابنىڭ قىسقىچە مەزمۇنى يوق.")).foregroundStyle(.secondary)
                } else {
                    let lines = BookSummary.lines(text)
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(lines.indices, id: \.self) { index in
                            line(lines[index], script: script)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                        .multilineTextAlignment(.leading).padding(16).kitabimResultSurface()
                        .environment(\.layoutDirection, script.direction).textSelection(.enabled)
                }
                if let updated = summary.updated {
                    Label {
                        Text("\(lang.string("common.lastUpdated")): \(updated.formatted(date: .abbreviated, time: .shortened))")
                    } icon: { Image(systemName: "clock") }
                    .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ item: BookSummary.Line, script: KitabimLanguage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let heading = item.heading {
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    if let number = item.number {
                        Text(number).font(.subheadline.bold()).padding(6).frame(minWidth: 28)
                            .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    }
                    Text(heading).font(script == .ug ? KitabimStyle.font(fontSize + 4).bold() : .system(size: fontSize + 4, weight: .bold))
                }.foregroundStyle(accent).accessibilityAddTraits(.isHeader).padding(.top, 4)
            }
            if !item.body.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if item.bullet { Text("•").foregroundStyle(accent).bold() }
                    else if item.heading == nil, let number = item.number { Text("\(number).").bold() }
                    let parsed = try? AttributedString(markdown: item.body, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
                    Text(parsed ?? AttributedString(item.body)).lineSpacing(5)
                }.font(script == .ug ? KitabimStyle.font(fontSize) : .system(size: fontSize))
            }
        }
    }
}
