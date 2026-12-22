import SwiftUI

struct KitabimSearchResultsView: View {
    @ObservedObject var store: KitabimSearchStore
    let mode: KitabimMode
    let query: String
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if query.trimmingCharacters(in: .whitespacesAndNewlines).count < mode.minimumQueryLength {
                Text("كەم دېگەندە \(mode.minimumQueryLength) ھەرپ كىرگۈزۈڭ.")
                    .foregroundStyle(.secondary)
            } else if store.isLoading {
                ProgressView("ئىزدەۋاتىدۇ...").frame(maxWidth: .infinity)
            } else {
                if let notice = store.notice {
                    Text(notice).foregroundStyle(.secondary)
                }
                if !store.rows.isEmpty {
                    Text("\(store.total) نەتىجە").font(KitabimStyle.font(12, relativeTo: .caption)).foregroundStyle(.secondary)
                    if mode == .book {
                        CatalogGrid {
                            ForEach(store.rows) { row in
                                if let id = row.bookID {
                                    CatalogBookCard(bookID: id, cover: row.coverURL, title: row.title,
                                                    author: row.detail, pages: row.totalPages, reads: row.readCount)
                                }
                            }
                        }
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(store.rows) { row in
                                if let bookID = row.bookID {
                                    NavigationLink {
                                        NativeReaderView(bookID: bookID, initialPage: row.pageNumber, resume: false)
                                    } label: {
                                        resultCard(row, opensBook: true)
                                    }.buttonStyle(.plain)
                                } else {
                                    resultCard(row, opensBook: false)
                                        .textSelection(.enabled)
                                }
                            }
                        }
                    }
                } else if store.hasSearched && store.error == nil && mode != .spelling {
                    Label("نەتىجە تېپىلمىدى. باشقا سۆز بىلەن سىناڭ.", systemImage: "magnifyingglass")
                        .foregroundStyle(.secondary)
                }
                if let error = store.error {
                    Text(error).foregroundStyle(.red).accessibilityIdentifier("search.error")
                    Button("قايتا سىناڭ") {
                        if store.rows.isEmpty { retry() }
                        else { Task { await store.loadMore() } }
                    }.buttonStyle(.bordered)
                }
                if store.hasMore {
                    Button {
                        Task { await store.loadMore() }
                    } label: {
                        if store.isLoadingMore { ProgressView() }
                        else { Text("تېخىمۇ كۆپ") }
                    }.buttonStyle(.bordered).disabled(store.isLoadingMore)
                }
            }
        }
        .font(KitabimStyle.font(16))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("search.results")
    }

    private func resultText(_ value: String) -> Text {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard mode == .content, !term.isEmpty else { return Text(verbatim: value) }
        var text = AttributedString(value)
        var start = value.startIndex
        while let match = value.range(of: term, options: .caseInsensitive, range: start..<value.endIndex) {
            guard match.upperBound > start else { break }
            if let range = Range(match, in: text) {
                text[range].backgroundColor = Color(red: 1, green: 0.90, blue: 0.53)
                text[range].foregroundColor = Color.black
            }
            start = match.upperBound
        }
        return Text(text)
    }

    private func resultCard(_ row: KitabimResultRow, opensBook: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                resultText(row.title).font(KitabimStyle.font(19)).fontWeight(.semibold)
                    .environment(\.layoutDirection, row.titleIsEnglish ? .leftToRight : .rightToLeft)
                    .frame(maxWidth: .infinity, alignment: row.titleIsEnglish ? .trailing : .leading)
                if opensBook, let id = row.bookID { NativeCover(bookID: id, value: row.coverURL).frame(width: 66, height: 94) }
            }
            if let badge = row.badge { Text(badge).font(KitabimStyle.font(12, relativeTo: .caption)).foregroundStyle(.secondary) }
            if row.arabic != nil { QuranVerse(row: row, compact: true) }
            if !row.detail.isEmpty { resultText(row.detail).lineSpacing(5).foregroundStyle(.secondary) }
            if let english = row.english {
                Text(english).font(.body).environment(\.layoutDirection, .leftToRight)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }
}


struct CatalogGrid<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder let content: () -> Content

    var body: some View {
        let column = GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 260 : 145, maximum: typeSize.isAccessibilitySize ? 420 : 220), spacing: 12)
        LazyVGrid(columns: [column], spacing: 22, content: content)
    }
}

struct CatalogBookCard: View {
    let bookID: String
    let cover: String?
    let title: String
    let author: String
    let pages: Int?
    let reads: Int?
    @ScaledMetric(relativeTo: .body) private var countHeight: CGFloat = 20
    @State private var preview = false
    @State private var reading = false
    @State private var chat = false
    @State private var hovering = false
    @State private var pinned = false
    @State private var saved = false

    var body: some View {
        Button { pinned = false; preview = true } label: { face }
            .buttonStyle(.plain)
            .overlay(alignment: .topTrailing) {
                Button { pinned.toggle() } label: {
                    Image(systemName: pinned ? "xmark" : "ellipsis")
                        .font(.system(size: 16, weight: .bold)).frame(width: 32, height: 32)
                        .background(.regularMaterial, in: Circle()).frame(width: 44, height: 44)
                }.buttonStyle(.plain).padding(9).accessibilityLabel("كىتاب تاللانمىلىرى")
            }
            .overlay {
                if hovering || pinned {
                    HStack(spacing: 0) {
                        Button { pinned = false; reading = true } label: {
                            Image(systemName: "book").frame(width: 44, height: 44)
                        }.accessibilityLabel("ئوقۇش")
                        Button { pinned = false; chat = true } label: {
                            NativeMenuIcon(name: "bot", size: 21).frame(width: 44, height: 44)
                        }.accessibilityLabel("زېرەكچاق")
                        BookSaveButton(bookID: bookID, title: title, saved: $saved)
                    }.environment(\.layoutDirection, .rightToLeft)
                        .foregroundStyle(.white).buttonStyle(.plain)
                        .background(KitabimStyle.blue, in: Capsule()).shadow(radius: 5)
                }
            }
            .onHover { hovering = $0 }
            .onDisappear { hovering = false; pinned = false }
            .sheet(isPresented: $preview) {
                BookPreview(bookID: bookID, title: title, author: author, cover: cover, saved: $saved)
            }
            .sheet(isPresented: $chat) {
                NativeChatView(bookID: bookID).environment(\.layoutDirection, .rightToLeft)
            }
            .fullScreenCover(isPresented: $reading) { NativeReaderView(bookID: bookID) }
    }

    private var face: some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.clear.aspectRatio(5.0 / 7.0, contentMode: .fit)
                .overlay { NativeCover(bookID: bookID, value: cover, style: .grid) }
            Text(title).font(KitabimStyle.font(15)).lineLimit(2, reservesSpace: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            writer.frame(maxWidth: .infinity, alignment: .leading)
            counts.lineLimit(1).minimumScaleFactor(0.75).frame(height: countHeight)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .multilineTextAlignment(.leading).padding(10)
        .background(Color(uiColor: .secondarySystemGroupedBackground).opacity(0.92), in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
    }

    private var writer: some View {
        Text(author.isEmpty ? " " : author).font(KitabimStyle.font(12)).foregroundStyle(KitabimStyle.blue).lineLimit(1, reservesSpace: true)
    }

    private var counts: some View {
        HStack(spacing: 6) {
            if let reads, reads > 0 {
                HStack(spacing: 3) {
                    Image(systemName: "eye")
                    Text("\(reads)")
                }.accessibilityElement(children: .ignore).accessibilityLabel("\(reads) قېتىم ئوقۇلدى")
            }
            Text(pages.map { "\($0) بەت" } ?? " ").lineLimit(1, reservesSpace: true)
        }.font(KitabimStyle.font(11)).foregroundStyle(.secondary)
    }
}
