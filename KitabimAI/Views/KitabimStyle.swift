import SwiftUI
import UIKit
import CoreText

// Shared typography for app-authored content. Quran verses set their own font.
enum KitabimStyle {
    static let blue = Color(red: 0.20, green: 0.43, blue: 0.61)
    static let website = URL(string: "https://kitabim.ai/")!
    static let chat = URL(string: "https://kitabim.ai/chat")!
    static let donate = URL(string: "https://www.paypal.com/donate/?hosted_button_id=TKHXS8HCDUEJA")!
    static let uyghurFontName = "ALKATIPBasma"
    static let fontURL = Bundle.main.url(forResource: "KitabimMenuFont", withExtension: "ttf")
    private static let registerFont: Void = {
        if let fontURL { CTFontManagerRegisterFontsForURL(fontURL as CFURL, .process, nil) }
    }()

    static func font(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        _ = registerFont
        return .custom(uyghurFontName, size: size, relativeTo: style)
    }
}

extension View {
    func kitabimNavigationTitle(_ title: String) -> some View {
        navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title).font(KitabimStyle.font(17, relativeTo: .headline))
                        .lineLimit(1).accessibilityAddTraits(.isHeader)
                }
            }
    }
}

struct KitabimBackground: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        LinearGradient(colors: scheme == .dark
            ? [Color(red: 0.04, green: 0.07, blue: 0.13), Color(red: 0.09, green: 0.08, blue: 0.16)]
            : [Color(red: 0.996, green: 0.961, blue: 0.906), Color(red: 0.910, green: 0.965, blue: 0.973), Color(red: 0.961, green: 0.941, blue: 0.984)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
            .ignoresSafeArea()
    }
}

struct KitabimWordmark: View {
    var size: CGFloat = 25

    var body: some View {
        Text("\(Text("Kitabim").foregroundColor(.primary))\(Text(".AI").foregroundColor(KitabimStyle.blue))")
            .font(.system(size: size, weight: .semibold, design: .serif))
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityLabel("Kitabim AI")
    }
}

struct KitabimIconButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20))
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(.primary.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .foregroundStyle(KitabimStyle.blue)
        .accessibilityLabel(label)
    }
}


extension View {
    func kitabimResultSurface() -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return background(Color(uiColor: .systemBackground).opacity(0.96), in: shape)
            .overlay(shape.strokeBorder(KitabimStyle.blue.opacity(0.23)).allowsHitTesting(false))
            .shadow(color: .black.opacity(0.07), radius: 4, y: 2)
    }

    func kitabimInput() -> some View {
        self.frame(minHeight: 44)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 32))
            .overlay(RoundedRectangle(cornerRadius: 32).stroke(KitabimStyle.blue, lineWidth: 2))
            .shadow(color: KitabimStyle.blue.opacity(0.16), radius: 10, y: 6)
    }
}

struct QuranVerse: View {
    let row: KitabimResultRow
    var compact = false
    private static let face: String = {
        guard let url = Bundle.main.url(forResource: "kfgqpc-uthmanic-script-hafs", withExtension: "woff2") else {
            return "NotoNaskhArabic-Regular"
        }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        let name = "KFGQPCHAFSUthmanicScript-Regula"
        return UIFont(name: name, size: 30) == nil ? "NotoNaskhArabic-Regular" : name
    }()

    var body: some View {
        Text(verbatim: row.verseDisplay)
            .font(.custom(Self.face, size: compact ? 20 : 30, relativeTo: compact ? .body : .title))
            .lineSpacing(compact ? 5 : 7)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.layoutDirection, .rightToLeft)
            .environment(\.locale, Locale(identifier: "ar"))
    }
}

struct DropdownField: View {
    let title: String
    var icon: String? = nil
    var active = false
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let accent = scheme == .dark ? Color.cyan : KitabimStyle.blue
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        HStack(spacing: 8) {
            if let icon { Image(systemName: icon).foregroundStyle(accent) }
            Text(title).font(KitabimStyle.font(16)).lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(accent).rotationEffect(.degrees(active ? 180 : 0))
        }
        .foregroundStyle(.primary).padding(.horizontal, 14).padding(.vertical, 6)
        .frame(minHeight: 52)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: shape)
        .overlay(shape.strokeBorder(active ? accent : accent.opacity(0.14), lineWidth: active ? 2 : 1))
        .shadow(color: .black.opacity(0.05), radius: 2, y: 2)
        .contentShape(shape)
    }
}

struct KitabimDropdown<Value: Hashable>: View {
    @Environment(\.kitabimLanguage) private var lang
    let label: String
    @Binding var selection: Value
    let options: [(Value, String)]
    @State private var open = false
    @State private var filter = ""
    @ScaledMetric private var rowHeight: CGFloat = 50
    @Environment(\.colorScheme) private var scheme

    private var matches: [(Value, String)] {
        filter.isEmpty ? options : options.filter { lang.label($0.1).localizedStandardContains(filter) }
    }
    var body: some View {
        let title = options.first { $0.0 == selection }?.1 ?? label
        Button { filter = ""; open = true } label: {
            DropdownField(title: lang.label(title), active: open)
        }
        .buttonStyle(.plain).disabled(options.isEmpty)
        .accessibilityLabel(Text(label)).accessibilityValue(Text(title))
        .popover(isPresented: $open, arrowEdge: .top) {
            VStack(spacing: 0) {
                if options.count > 8 {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField(lang.label("ئىزدەش..."), text: $filter)
                            .autocorrectionDisabled().textInputAutocapitalization(.never)
                    }.padding(12)
                    Divider()
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            if matches.isEmpty { Text(lang.label("نەتىجە يوق")).foregroundStyle(.secondary).padding() }
                            ForEach(matches, id: \.0) { item in
                                let selected = item.0 == selection
                                let accent = scheme == .dark ? Color.cyan : KitabimStyle.blue
                                Button {
                                    open = false
                                    selection = item.0
                                } label: {
                                    HStack {
                                        Text(lang.label(item.1)).multilineTextAlignment(.leading)
                                        Spacer(minLength: 4)
                                        if selected { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)) }
                                    }
                                    .foregroundStyle(selected ? accent : Color.primary)
                                    .padding(.horizontal, 14).padding(.vertical, 6)
                                    .frame(minHeight: rowHeight)
                                    .background(selected ? accent.opacity(0.12) : Color.clear)
                                    .contentShape(Rectangle())
                                    .overlay(alignment: .bottom) { Divider().opacity(0.4) }
                                }.buttonStyle(.plain).id(item.0)
                                    .accessibilityAddTraits(selected ? .isSelected : [])
                            }
                        }
                    }
                    .onAppear { proxy.scrollTo(selection, anchor: .center) }
                    .onChange(of: filter) { if let first = matches.first { proxy.scrollTo(first.0, anchor: .top) } }
                }
                .frame(idealHeight: min(320, rowHeight * CGFloat(min(options.count, 6))))
            }
            .frame(idealWidth: 260)
            .font(KitabimStyle.font(16))
            .environment(\.layoutDirection, lang.direction)
            .presentationCompactAdaptation(.popover)
        }
    }
}
