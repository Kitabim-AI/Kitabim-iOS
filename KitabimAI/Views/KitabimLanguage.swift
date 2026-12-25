import SwiftUI
import JavaScriptCore

enum KitabimLanguage: String, CaseIterable, Identifiable {
    case ug, uly, cyr, en
    var id: String { rawValue }
    var readingScript: Self { self == .en ? .ug : self }
    var direction: LayoutDirection { self == .ug ? .rightToLeft : .leftToRight }
    var title: String {
        switch self {
        case .ug: "ئۇيغۇرچە"
        case .uly: "Uyghurche"
        case .cyr: "Уйғурчә"
        case .en: "English"
        }
    }
    var compactTitle: String { self == .en || self == .uly ? rawValue.uppercased() : title }
    nonisolated static let preference = "kitabim_language"
    nonisolated static var requestLanguage: String {
        let saved = UserDefaults.standard.string(forKey: preference) ?? "ug"
        return KitabimLanguage(rawValue: saved)?.rawValue ?? "ug"
    }
    private static let translations: [String: [String: String]] = {
        guard let url = Bundle.main.url(forResource: "KitabimLanguages", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let values = try? JSONDecoder().decode([String:[String:String]].self, from: data) else {
            assertionFailure("KitabimLanguages.json is missing or invalid")
            return [:]
        }
        return values
    }()

    func string(_ key: String) -> String {
        Self.translations[rawValue]?[key] ?? Self.translations["ug"]?[key] ?? key
    }

    // Existing native-only labels use their original Uyghur string as the key.
    func label(_ original: String) -> String {
        guard self != .ug else { return original }
        return Self.translations[rawValue]?[original] ?? display(original)
    }

    // Use the web category map for display only. API filters use the original name.
    func categoryName(_ raw: String) -> String {
        guard self == .en else { return display(raw) }
        let clean = raw.filter { !"\u{200B}\u{200D}\u{FEFF}".contains($0) }
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Self.translations["en"]?["category." + clean] ?? raw
    }

    func display(_ value: String, markdown: Bool = false) -> String {
        guard self == .uly || self == .cyr, !value.isEmpty else { return value }
        return Self.convert(markdown ? "convertUyghurMarkdownForDisplay" : "convertUyghurForDisplay", value, rawValue)
    }

    func input(_ value: String) -> String {
        guard self == .uly || self == .cyr, !value.isEmpty else { return value }
        return Self.convert("inputToUey", value, rawValue)
    }

    // Bundled, offline web converters. User input is always a function argument.
    private static let scripts: JSContext? = {
        guard let url = Bundle.main.url(forResource: "KitabimScripts", withExtension: "txt"),
              let script = try? String(contentsOf: url, encoding: .utf8),
              let context = JSContext() else { return nil }
        context.evaluateScript(script)
        return context
    }()
    private static let cache: NSCache<NSString, NSString> = {
        let cache = NSCache<NSString, NSString>()
        cache.countLimit = 600
        return cache
    }()
    private static func convert(_ function: String, _ text: String, _ code: String) -> String {
        let key = "\(function):\(code):\(text)" as NSString
        if let hit = cache.object(forKey: key) { return hit as String }
        guard let api = scripts?.objectForKeyedSubscript("KitabimScripts"),
              let result = api.invokeMethod(function, withArguments: [text, code]),
              result.isString, let output = result.toString() else { return text }
        if text.count < 512 { cache.setObject(output as NSString, forKey: key) }
        return output
    }
}

private struct KitabimLanguageKey: EnvironmentKey {
    static let defaultValue = KitabimLanguage.ug
}

extension EnvironmentValues {
    var kitabimLanguage: KitabimLanguage {
        get { self[KitabimLanguageKey.self] }
        set { self[KitabimLanguageKey.self] = newValue }
    }
}

struct LanguagePicker: View {
    @AppStorage(KitabimLanguage.preference) private var selection: KitabimLanguage = .ug
    var compact = false
    var body: some View {
        if compact {
            HStack(spacing: 6) {
                ForEach(KitabimLanguage.allCases) { item in
                    Button { selection = item } label: {
                        Text(item.compactTitle).font(.subheadline).lineLimit(1).minimumScaleFactor(0.72)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(selection == item ? Color.white : KitabimStyle.blue)
                            .background(selection == item ? KitabimStyle.blue : KitabimStyle.blue.opacity(0.09),
                                        in: RoundedRectangle(cornerRadius: 12))
                    }.accessibilityLabel(item.title)
                        .accessibilityAddTraits(selection == item ? .isSelected : [])
                }
            }.buttonStyle(.plain)
        } else {
            Menu {
                Picker(selection.string("nav.switchLanguage"), selection: $selection) {
                    ForEach(KitabimLanguage.allCases) { item in
                        Text("\(item.title)  \(item.rawValue.uppercased())").tag(item)
                    }
                }
            } label: {
                Image(systemName: "globe").font(.system(size: 19, weight: .medium))
                    .frame(width: 36, height: 36)
                    .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 11))
                    .overlay(RoundedRectangle(cornerRadius: 11).stroke(KitabimStyle.blue.opacity(0.12)))
            }.accessibilityLabel(selection.string("nav.switchLanguage")).accessibilityValue(selection.title)
        }
    }
}
