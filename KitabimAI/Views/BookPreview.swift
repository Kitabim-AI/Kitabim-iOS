import SwiftUI

struct BookSaveButton: View {
    @Environment(\.kitabimLanguage) private var lang
    let bookID: String
    let title: String
    @Binding var saved: Bool
    @State private var saving = false
    @State private var signIn = false
    @State private var failure: String?

    var body: some View {
        Button {
            guard NativeSession.shared.user != nil else { signIn = true; return }
            saving = true
            Task {
                defer { saving = false }
                do {
                    try await NativeServices.bookmark(bookID, page: 1, name: title, quote: "")
                    saved = true
                } catch { failure = error.localizedDescription }
            }
        } label: {
            ZStack {
                if saving { ProgressView() }
                else { Image(systemName: saved ? "bookmark.fill" : "bookmark") }
            }.frame(width: 44, height: 44)
        }.accessibilityLabel(lang.label(saved ? "قوشۇلدى" : "خەتكۈشكە قوشۇش"))
            .disabled(saved || saving)
            .sheet(isPresented: $signIn) { NativeSignInView() }
            .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button(lang.label("تاقاش")) { failure = nil }
            }
    }
}

struct BookPreview: View {
    @Environment(\.kitabimLanguage) private var lang
    let bookID: String
    let title: String
    let author: String
    var english = EnglishBookMetadata()
    let cover: String?
    @Binding var saved: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var reading = false
    @State private var summary: BookSummary?
    @State private var failure: String?
    @State private var retry = 0

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Label(lang.label("قىسقىچە مەزمۇن"), systemImage: "sparkles").font(KitabimStyle.font(18).bold())
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                    .accessibilityLabel(lang.label("تاقاش"))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    BookSummaryView(bookID: bookID, title: title, author: author, english: english,
                                    cover: cover, summary: summary)
                    if let failure {
                        Text(lang.label(failure)).foregroundStyle(.secondary)
                        Button(lang.label("قايتا سىناش")) { retry += 1 }
                    } else if summary == nil { ProgressView().frame(maxWidth: .infinity) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                Button { reading = true } label: {
                    Label(lang.label("ئوقۇش"), systemImage: "book").frame(maxWidth: .infinity, minHeight: 48)
                        .foregroundStyle(.white).background(KitabimStyle.blue, in: RoundedRectangle(cornerRadius: 15))
                }
                BookSaveButton(bookID: bookID, title: title, saved: $saved)
                ShareLink(item: NativeLinks.share(bookID: bookID)) {
                    Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44)
                }.accessibilityLabel(lang.label("ھەمبەھىرلەش"))
            }
        }.padding(18).font(KitabimStyle.font(17)).tint(KitabimStyle.blue)
            .environment(\.layoutDirection, lang.direction)
            .presentationDetents([.fraction(0.8), .large]).presentationDragIndicator(.visible)
            .fullScreenCover(isPresented: $reading) { NativeReaderView(bookID: bookID) }
            .task(id: retry) {
                guard summary == nil else { return }
                failure = nil
                do {
                    guard NativeServices.validID(bookID) else { throw ConnectionError.invalidResponse }
                    let result = try await NativeServices.value("books/\(bookID)/summary")
                    summary = BookSummary(result)
                } catch ConnectionError.http(404, _) { summary = BookSummary(.null) }
                catch { if !Task.isCancelled { failure = error.localizedDescription } }
            }
    }
}
