import SwiftUI
import AuthenticationServices
import UIKit
import ImageIO

struct NativeSignInView: View {
    @ObservedObject private var session = NativeSession.shared
    var body: some View {
        VStack(spacing: 20) {
            KitabimWordmark(size: 30)
            if let user = session.user {
                Text(user.display_name).font(KitabimStyle.font(22, relativeTo: .title2))
                Text(user.email).foregroundStyle(.secondary)
                Button("چىقىش") { Task { await session.logout() } }.buttonStyle(.bordered)
            } else {
                SignInWithAppleButton(.signIn, onRequest: session.prepareApple) { result in
                    Task { await session.apple(result) }
                }.frame(height: 48).disabled(session.busy)
                Button("Google بىلەن كىرىش") { Task { await session.google() } }
                    .buttonStyle(.borderedProminent).disabled(session.busy)
            }
            if session.busy { ProgressView() }
            if let error = session.error { Text(error).font(KitabimStyle.font(13, relativeTo: .footnote)).foregroundStyle(.red).textSelection(.enabled) }
        }.padding(24).environment(\.layoutDirection, .rightToLeft)
    }
}

// Serialize decoding so a fast scroll cannot inflate many source images at once.
private actor CoverDecoder {
    static let shared = CoverDecoder()

    func thumbnail(_ data: Data, maxPixels: Int) throws -> CGImage {
        try Task.checkCancellation()
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw ConnectionError.invalidResponse }
        return image
    }
}

struct NativeCover: View {
    let bookID: String
    var value: String? = nil
    enum Style { case fit, grid, reader }
    var style: Style = .fit
    @Environment(\.colorScheme) private var scheme
    @State private var image: UIImage?
    @State private var failed = false
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 32 * 1024 * 1024
        cache.countLimit = 64
        return cache
    }()
    var body: some View {
        Group {
            if style == .reader {
                if let image { readerCover(image) }
                else if !failed { ProgressView().frame(maxWidth: .infinity, minHeight: 360) }
            } else {
                RoundedRectangle(cornerRadius: 8).fill(KitabimStyle.blue.opacity(0.08))
                    .overlay {
                        if let image {
                            Image(uiImage: image).resizable()
                                .aspectRatio(contentMode: style == .grid ? .fill : .fit)
                        } else if failed {
                            Image(systemName: "book.closed").font(.title).foregroundStyle(.secondary)
                        } else { ProgressView() }
                    }.clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .accessibilityLabel("كىتاب مۇقاۋىسى")
        .task(id: "\(bookID)|\(value ?? "")|\(style)") { await load() }
        .onDisappear { if style != .reader { image = nil } }
    }

    private func readerCover(_ scan: UIImage) -> some View {
        let dark = scheme == .dark
        let tint = dark ? Color(red: 0.03, green: 0.05, blue: 0.09) : Color.white
        return Image(uiImage: scan).resizable().scaledToFit()
            .overlay {
                LinearGradient(stops: [
                    .init(color: .white.opacity(0.24), location: 0),
                    .init(color: .black.opacity(0.28), location: 0.022),
                    .init(color: .white.opacity(0.10), location: 0.04),
                    .init(color: .clear, location: 0.10)
                ], startPoint: .trailing, endPoint: .leading)
                // Keep the Uyghur binding on the physical right, independent of UI direction.
                .environment(\.layoutDirection, .leftToRight)
                .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .shadow(color: .black.opacity(dark ? 0.55 : 0.24), radius: 20, x: -6, y: 12)
            .containerRelativeFrame(.horizontal) { width, _ in min(360, max(1, width - 72) * 0.82) }
            .padding(.vertical, 28)
            .frame(maxWidth: .infinity, minHeight: 360)
            .background {
                GeometryReader { geo in
                    Image(uiImage: scan).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .scaleEffect(1.22).blur(radius: 40).saturation(1.18)
                        .overlay {
                            RadialGradient(colors: [tint.opacity(dark ? 0.29 : 0.66), tint.opacity(dark ? 0.66 : 0.76)],
                                           center: UnitPoint(x: 0.5, y: 0.45), startRadius: 0,
                                           endRadius: max(geo.size.width, geo.size.height) * 0.72)
                        }
                }.allowsHitTesting(false).accessibilityHidden(true)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.primary.opacity(0.1)))
            .padding(.horizontal, 16).padding(.bottom, 16)
    }

    private func load() async {
        guard !Task.isCancelled else { return }
        failed = false
        let base = NativeConnection.shared.baseURL
        guard let origin = URL(string: "/", relativeTo: base)?.absoluteURL,
              let url = NativeLinks.cover(value, bookID: bookID, origin: origin) else { failed = true; return }
        let maxPixels = style == .reader ? 1800 : 768
        let key = "\(maxPixels)|\(url.absoluteString)" as NSString
        if let cached = Self.cache.object(forKey: key) { image = cached; return }
        image = nil
        do {
            // Skip uncached covers that only flash past during a fling.
            try await Task.sleep(for: .milliseconds(75))
            if let cached = Self.cache.object(forKey: key) { image = cached; return }
            let data: Data
            let maxBytes = 20 * 1024 * 1024
            if url.host?.lowercased() == base.host?.lowercased(),
               url.scheme?.lowercased() == base.scheme?.lowercased(),
               url.port == base.port,
               url.path.hasPrefix("/api/covers/") {
                data = try await NativeConnection.shared.send(String(url.path.dropFirst(5)), query: URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
            } else {
                // Storage/CDN requests receive no bearer or App Attest credentials.
                var request = URLRequest(url: url); request.httpShouldHandleCookies = false
                let (bytes, response) = try await NativeHTTP.session.bytes(for: request)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                      http.expectedContentLength <= Int64(maxBytes) else { throw ConnectionError.invalidResponse }
                var buffer = Data()
                if http.expectedContentLength > 0 { buffer.reserveCapacity(Int(http.expectedContentLength)) }
                for try await byte in bytes {
                    try Task.checkCancellation()
                    buffer.append(byte)
                    guard buffer.count <= maxBytes else { throw ConnectionError.invalidResponse }
                }
                data = buffer
            }
            guard data.count <= maxBytes else { throw ConnectionError.invalidResponse }
            try Task.checkCancellation()
            let thumbnail = try await CoverDecoder.shared.thumbnail(data, maxPixels: maxPixels)
            try Task.checkCancellation()
            let decoded = UIImage(cgImage: thumbnail)
            Self.cache.setObject(decoded, forKey: key, cost: thumbnail.bytesPerRow * thumbnail.height)
            image = decoded
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}

struct NativeMarkdown: View {
    let text: String
    var fontSize: CGFloat = 20
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                if line.hasPrefix("|") {
                    ScrollView(.horizontal) {
                        HStack(alignment: .top) {
                            ForEach(Array(line.split(separator: "|").enumerated()), id: \.offset) { _, cell in
                                Text(inline(String(cell))).font(KitabimStyle.font(fontSize)).frame(minWidth: 100, alignment: .leading).padding(4)
                            }
                        }
                    }
                } else {
                    let heading = line.prefix(while: { $0 == "#" }).count
                    Text(inline(heading > 0 ? String(line.dropFirst(heading)).trimmingCharacters(in: .whitespaces) : line))
                        .font(KitabimStyle.font(heading > 0 ? fontSize * 1.25 : fontSize))
                        .fontWeight(heading > 0 ? .bold : .regular)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }.lineSpacing(8).textSelection(.enabled)
    }
    private func inline(_ value: String) -> AttributedString {
        var result = (try? AttributedString(markdown: value, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(value)
        for run in result.runs where run.link != nil {
            result[run.range].underlineStyle = .single
        }
        return result
    }
}
