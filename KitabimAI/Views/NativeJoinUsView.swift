import SwiftUI
import SafariServices

private extension KitabimLanguage {
    func join(_ path: String) -> String { string("joinUs." + path) }
}

private struct CommunityURL: Identifiable { let url: URL; var id: URL { url } }
private struct CommunityBrowser: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

struct NativeJoinUsView: View {
    @Environment(\.kitabimLanguage) private var lang
    @State private var interest = "other"
    @State private var showContact = false
    @State private var website: CommunityURL?
    private let blue = KitabimStyle.blue

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 50) {
                VStack(spacing: 14) {
                    Label(lang.join("hero.badge"), systemImage: "heart")
                        .font(KitabimStyle.font(13).bold()).foregroundStyle(.white)
                        .padding(.horizontal, 18).padding(.vertical, 9)
                        .background(blue.gradient, in: Capsule()).shadow(color: blue.opacity(0.22), radius: 9, y: 5)
                    Text(lang.join("hero.title")).font(KitabimStyle.font(30).bold())
                    Text(lang.join("hero.subtitle")).foregroundStyle(.secondary)
                }.multilineTextAlignment(.center).padding(.top, 36)
                info("whoWeAre", "book", .yellow, .orange)
                VStack(spacing: 24) {
                    info("spellingMistakes", "exclamationmark.circle", .orange, .pink)
                    info("smartLibrary", "bot", .cyan, blue)
                }
                VStack(spacing: 24) {
                    heading("howToHelp")
                    role("editor", "square.and.pencil", .purple)
                    role("developer", "chevron.left.forwardslash.chevron.right", blue)
                    role("donate", "heart.fill", .pink)
                }
                VStack(spacing: 22) {
                    heading("sponsors")
                    HStack(spacing: 14) {
                        sponsor("Dallas Uyghur Community", "https://kitabim.ai/duc-logo.png", "https://www.dallasuyghurcommunity.org")
                        sponsor("Uyghurs Foundation", "https://uyghursfoundation.org/en/wp-content/uploads/2021/07/upf-150x150.jpg", "https://uyghursfoundation.org")
                    }
                }
                contact
            }.font(KitabimStyle.font(17)).lineSpacing(6).padding(.horizontal, 16).padding(.bottom, 48)
        }.environment(\.layoutDirection, lang.direction)
            .sheet(isPresented: $showContact) { NativeContactForm(initialInterest: interest) }
            .sheet(item: $website) { CommunityBrowser(url: $0.url).ignoresSafeArea() }
    }

    private func heading(_ key: String) -> some View {
        VStack(spacing: 8) {
            Text(lang.join(key + ".title")).font(KitabimStyle.font(24).bold()).accessibilityAddTraits(.isHeader)
            Text(lang.join(key + ".subtitle")).foregroundStyle(.secondary)
        }.multilineTextAlignment(.center)
    }

    private func info(_ key: String, _ icon: String, _ start: Color, _ end: Color) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Group {
                    if icon == "bot" { NativeMenuIcon(name: icon, size: 28) }
                    else { Image(systemName: icon).font(.system(size: 26)) }
                }.frame(width: 56, height: 56).foregroundStyle(.white)
                    .background(LinearGradient(colors: [start, end], startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 17)).shadow(color: end.opacity(0.24), radius: 7, y: 4)
                Text(lang.join(key + ".title")).font(KitabimStyle.font(22).bold()).accessibilityAddTraits(.isHeader)
            }
            Text(lang.join(key + ".paragraph1"))
            Text(lang.join(key + ".paragraph2"))
        }.frame(maxWidth: .infinity, alignment: .leading).padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 32))
            .overlay(RoundedRectangle(cornerRadius: 32).stroke(start.opacity(0.2)))
    }

    private func role(_ key: String, _ icon: String, _ color: Color) -> some View {
        let prefix = "howToHelp." + key + "."
        return VStack(spacing: 16) {
            Image(systemName: icon).font(.system(size: 26)).foregroundStyle(color)
                .frame(width: 60, height: 60).background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
            Text(lang.join(prefix + "title")).font(KitabimStyle.font(21).bold())
            VStack(alignment: .leading, spacing: 10) {
                Text(lang.join(prefix + "description"))
                Text(lang.join(prefix + "benefit1")).bold()
                ForEach(2...3, id: \.self) { n in
                    HStack(alignment: .firstTextBaseline) {
                        Text("•").foregroundStyle(color)
                        Text(lang.join(prefix + "benefit\(n)")).font(KitabimStyle.font(15))
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button {
                if key == "donate" { website = .init(url: KitabimStyle.donate) }
                else { interest = key; showContact = true }
            } label: {
                Text(lang.join(prefix + "button")).bold().frame(maxWidth: .infinity, minHeight: 50)
                    .foregroundStyle(.white).background(color, in: RoundedRectangle(cornerRadius: 16))
            }
        }.padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(color.opacity(0.15)))
    }

    private func sponsor(_ name: String, _ image: String, _ url: String) -> some View {
        Button { website = .init(url: URL(string: url)!) } label: {
            VStack {
                AsyncImage(url: URL(string: image)) { phase in
                    if let logo = phase.image { logo.resizable().scaledToFit() }
                    else { Image(systemName: "heart.circle").font(.largeTitle) }
                }.frame(width: 74, height: 74).clipShape(Circle())
                Text(name).font(.caption).lineLimit(2, reservesSpace: true).multilineTextAlignment(.center)
            }.padding(12).frame(maxWidth: .infinity).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        }.buttonStyle(.plain)
    }

    private var contact: some View {
        VStack(spacing: 15) {
            Text(lang.join("contact.title")).font(KitabimStyle.font(24).bold())
            Text(lang.join("contact.description")).foregroundStyle(.secondary)
            Text(lang.join("contact.emailLabel")).font(KitabimStyle.font(14))
            Text("contact@kitabim.ai").textSelection(.enabled).environment(\.layoutDirection, .leftToRight)
            Button { interest = "other"; showContact = true } label: {
                Label(lang.join("contact.button"), systemImage: "envelope").frame(maxWidth: .infinity, minHeight: 46)
            }.buttonStyle(.borderedProminent).tint(blue)
            Button(lang.join("contact.github")) { website = .init(url: URL(string: "https://github.com/omarjan/kitabim-ai")!) }
        }.multilineTextAlignment(.center).padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28))
    }
}

private struct NativeContactForm: View {
    @Environment(\.kitabimLanguage) private var lang
    let initialInterest: String
    @State private var name = ""
    @State private var email = ""
    @State private var interest = "other"
    @State private var message = ""
    @State private var submitting = false
    @State private var succeeded = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss
    private var request: NativeContactRequest {
        .init(name: name.trimmingCharacters(in: .whitespacesAndNewlines), email: email.trimmingCharacters(in: .whitespacesAndNewlines), interest: interest, message: message.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    var body: some View {
        NavigationStack {
            Form {
                if succeeded {
                    Section {
                        Label(lang.join("contactModal.successTitle"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        Text(lang.join("contactModal.successMessage"))
                    }
                } else {
                    Section {
                        Text(lang.join("contactModal.interest")).foregroundStyle(.secondary)
                        KitabimDropdown(label: lang.join("contactModal.interest"), selection: $interest, options: [
                            ("editor", lang.join("contactModal.interestEditor")),
                            ("developer", lang.join("contactModal.interestDeveloper")),
                            ("other", lang.join("contactModal.interestOther"))
                        ])
                        TextField(lang.join("contactModal.name"), text: $name).textContentType(.name)
                        TextField(lang.join("contactModal.email"), text: $email).keyboardType(.emailAddress).textContentType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled().environment(\.layoutDirection, .leftToRight)
                        TextField(lang.join("contactModal.messagePlaceholder"), text: $message, axis: .vertical).lineLimit(6...12)
                        Text("\(message.count) / 5000").font(KitabimStyle.font(12, relativeTo: .caption)).foregroundStyle(.secondary)
                    }.disabled(submitting)
                    if let error { Text(lang.label(error)).foregroundStyle(.red) }
                    Button { Task { await send() } } label: {
                        if submitting { ProgressView() } else { Text(lang.join("contactModal.submit")) }
                    }.disabled(submitting || !request.isValid)
                }
            }.kitabimNavigationTitle(lang.join("contactModal.title"))
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(lang.label("تاقاش")) { dismiss() }.disabled(submitting) } }
        }.environment(\.layoutDirection, lang.direction)
            .interactiveDismissDisabled(submitting)
            .onAppear { interest = initialInterest }
    }
    private func send() async {
        guard request.isValid, !submitting else { return }
        submitting = true; error = nil; defer { submitting = false }
        do {
            let result = try await NativeConnection.shared.json(APIValue.self, "contact/submit", method: "POST", body: JSONEncoder().encode(request))
            guard result["id"].int != nil, !result["status"].text.isEmpty else { throw ConnectionError.invalidResponse }
            succeeded = true
        } catch { self.error = error.localizedDescription }
    }
}
