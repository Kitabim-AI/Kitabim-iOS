import SwiftUI

private enum WebNavigationStyle {
    static let blue = Color(red: 3/255, green: 105/255, blue: 161/255)
    static let cyan = Color(red: 56/255, green: 189/255, blue: 248/255)
    static let slate = Color(red: 74/255, green: 85/255, blue: 104/255)
}

struct NativeNavigationHeader: View {
    @Environment(\.kitabimLanguage) private var lang
    @Binding var menuOpen: Bool
    @Binding var dark: Bool
    let home: () -> Void
    let search: () -> Void
    private var blue: Color { dark ? WebNavigationStyle.cyan : WebNavigationStyle.blue }
    var body: some View {
        HStack(spacing: 8) {
            Button(action: home) {
                HStack(spacing: 8) {
                    Image("KitabimLogo").resizable().scaledToFit().frame(width: 36, height: 36)
                    Text("\(Text("Kitabim").foregroundColor(dark ? .white : Color(red: 0.102, green: 0.102, blue: 0.102)))\(Text(".AI").foregroundColor(blue))")
                        .font(KitabimStyle.font(24)).padding(.top, 6)
                        .environment(\.layoutDirection, .leftToRight)
                        .lineLimit(1).minimumScaleFactor(0.75)
                }
            }.buttonStyle(.plain).accessibilityLabel(lang.label("باش بەت"))
            Spacer(minLength: 4)
            HStack(spacing: 8) {
                control("search", label: "كىتاب ئىزدەش", action: search)
                LanguagePicker().foregroundStyle(blue)
                control(dark ? "moon" : "sun", label: "رەڭ") { dark.toggle() }
                control(menuOpen ? "x" : "menu", label: menuOpen ? "تىزىملىكنى تاقاش" : "تىزىملىك") { menuOpen.toggle() }
            }
        }
        .padding(.horizontal, 16).frame(height: 60)
        .background(.regularMaterial)
        .overlay(alignment: .bottom) {
            LinearGradient(colors: [.clear, Color.purple.opacity(0.3), Color.yellow.opacity(0.5), .clear], startPoint: .leading, endPoint: .trailing).frame(height: 1)
        }
        .environment(\.layoutDirection, lang.direction)
    }
    private func control(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            NativeMenuIcon(name: icon, size: 22).foregroundStyle(blue)
                .frame(width: 36, height: 36)
                .background(dark ? Color(red: 15/255, green: 23/255, blue: 42/255).opacity(0.5) : Color.white.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(blue.opacity(0.1), lineWidth: 1))
                .shadow(color: .black.opacity(0.06), radius: 1, y: 1)
                .frame(height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(lang.label(label))
    }
}

struct NativeNavigationPanel: View {
    @Environment(\.kitabimLanguage) private var lang
    let selected: Int
    let navigate: (Int) -> Void
    @ObservedObject private var session = NativeSession.shared
    @Environment(\.colorScheme) private var scheme
    @State private var accountOpen = false
    @State private var signInOpen = false
    @ScaledMetric private var rowHeight = 48
    private var blue: Color { scheme == .dark ? WebNavigationStyle.cyan : WebNavigationStyle.blue }
    private let entries: [(Int, String, String)] = [
        (0, "nav.home", "house"),
        (1, "nav.library", "library-big"),
        (2, "nav.globalChat", "bot"),
        (6, "nav.graph", "network"),
        (3, "nav.dictionary", "book-a"),
        (8, "nav.quran", "book-open"),
        (7, "nav.joinUs", "heart-handshake")
    ]
    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(entries, id: \.0) { item in
                        Button { navigate(item.0) } label: {
                            HStack(spacing: 12) {
                                NativeMenuIcon(name: item.2, size: item.0 == 2 ? 24 : 20)
                                Text(lang.string(item.1)).font(KitabimStyle.font(16))
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 16).frame(minHeight: rowHeight)
                            .foregroundStyle(selected == item.0 ? Color.white : (scheme == .dark ? Color(red: 203/255, green: 213/255, blue: 225/255) : WebNavigationStyle.slate))
                            .background(selected == item.0 ? blue : .clear, in: RoundedRectangle(cornerRadius: 16))
                            .shadow(color: selected == item.0 ? .black.opacity(0.13) : .clear, radius: 7, y: 6)
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityAddTraits(selected == item.0 ? .isSelected : [])
                    }
                    Rectangle().fill(blue.opacity(0.1)).frame(height: 1)
                    LanguagePicker(compact: true)
                    accountControl.padding(.top, 8)
                }.padding(.horizontal, 16).padding(.vertical, 24)
            }
            .frame(height: min(geometry.size.height, rowHeight * 7 + 218))
            .background(scheme == .dark ? Color(red: 15/255, green: 23/255, blue: 42/255).opacity(0.98) : Color.white.opacity(0.97))
            .shadow(color: .black.opacity(0.16), radius: 20, y: 15)
        }
        .environment(\.layoutDirection, lang.direction)
        .sheet(isPresented: $signInOpen) {
            NavigationStack {
                NativeSignInView().frame(maxHeight: .infinity, alignment: .top)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button(lang.label("تاقاش")) { signInOpen = false } } }
            }.environment(\.layoutDirection, lang.direction)
        }
    }
    @ViewBuilder private var accountControl: some View {
        if let user = session.user {
            Button { accountOpen.toggle() } label: {
                accountLabel(user.display_name, icon: "person.crop.circle")
            }.buttonStyle(.plain)
                .popover(isPresented: $accountOpen, arrowEdge: .top) {
                    VStack(spacing: 0) {
                        accountAction("ھېسابات", "person.crop.circle") { navigate(5) }
                        Divider()
                        accountAction("خەتكۈشلېرىم", "bookmark") { navigate(4) }
                        Divider()
                        accountAction("چىقىش", "rectangle.portrait.and.arrow.right", destructive: true) {
                            Task { await session.logout(); navigate(0) }
                        }
                    }.frame(idealWidth: 235)
                        .environment(\.layoutDirection, lang.direction)
                        .presentationCompactAdaptation(.popover)
                }
        } else {
            Button { signInOpen = true } label: { accountLabel("كىرىڭ", icon: "log-in") }.buttonStyle(.plain)
        }
    }
    private func accountAction(_ title: String, _ icon: String, destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            accountOpen = false
            action()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).frame(width: 20)
                Text(lang.label(title)).font(KitabimStyle.font(16))
                Spacer()
            }.padding(.horizontal, 16).frame(minHeight: 50).contentShape(Rectangle())
                .foregroundStyle(destructive ? Color.red : Color.primary)
        }.buttonStyle(.plain)
    }
    private func accountLabel(_ title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            if icon == "log-in" { NativeMenuIcon(name: icon, size: 18) }
            else { Image(systemName: icon) }
            Text(icon == "log-in" ? lang.label(title) : title).font(KitabimStyle.font(14)).lineLimit(1)
            NativeMenuIcon(name: "chevron-down", size: 14)
        }.foregroundStyle(.white).padding(.horizontal, 12).frame(minHeight: 42)
            .background(LinearGradient(colors: [WebNavigationStyle.blue, Color(red: 2/255, green: 132/255, blue: 199/255)], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 19))
            .shadow(color: WebNavigationStyle.blue.opacity(0.3), radius: 7, y: 6)
    }
}
