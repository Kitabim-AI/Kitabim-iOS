import SwiftUI

struct BookSaveButton: View {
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
        }.accessibilityLabel(saved ? "قوشۇلدى" : "خەتكۈشكە قوشۇش")
            .disabled(saved || saving)
            .sheet(isPresented: $signIn) { NativeSignInView() }
            .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("تاقاش") { failure = nil }
            }
    }
}

struct BookPreview: View {
    let bookID: String
    let title: String
    let author: String
    let cover: String?
    @Binding var saved: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var reading = false
    @State private var summary: String?
    @State private var failure: String?
    @State private var retry = 0

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Label("قىسقىچە مەزمۇن", systemImage: "sparkles").font(KitabimStyle.font(18).bold())
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                    .accessibilityLabel("تاقاش")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 16) {
                        NativeCover(bookID: bookID, value: cover).frame(width: 96, height: 136)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(title).font(KitabimStyle.font(21).bold())
                            Text(author).foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                    if let summary {
                        if summary.isEmpty { Text("بۇ كىتابنىڭ قىسقىچە مەزمۇنى يوق.").foregroundStyle(.secondary) }
                        else { NativeMarkdown(text: summary, fontSize: 17) }
                    } else if let failure {
                        Text(failure).foregroundStyle(.secondary)
                        Button("قايتا سىناش") { retry += 1 }
                    } else { ProgressView().frame(maxWidth: .infinity) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                Button { reading = true } label: {
                    Label("ئوقۇش", systemImage: "book").frame(maxWidth: .infinity, minHeight: 48)
                        .foregroundStyle(.white).background(KitabimStyle.blue, in: RoundedRectangle(cornerRadius: 15))
                }
                BookSaveButton(bookID: bookID, title: title, saved: $saved)
                ShareLink(item: NativeLinks.share(bookID: bookID)) {
                    Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44)
                }.accessibilityLabel("ھەمبەھىرلەش")
            }
        }.padding(18).font(KitabimStyle.font(17)).tint(KitabimStyle.blue)
            .environment(\.layoutDirection, .rightToLeft)
            .presentationDetents([.fraction(0.8), .large]).presentationDragIndicator(.visible)
            .fullScreenCover(isPresented: $reading) { NativeReaderView(bookID: bookID) }
            .task(id: retry) {
                guard summary == nil else { return }
                failure = nil
                do {
                    guard NativeServices.validID(bookID) else { throw ConnectionError.invalidResponse }
                    let result = try await NativeServices.value("books/\(bookID)/summary")
                    summary = result.text.isEmpty ? result["summary"].text : result.text
                } catch ConnectionError.http(404, _) { summary = "" }
                catch { if !Task.isCancelled { failure = error.localizedDescription } }
            }
    }
}
