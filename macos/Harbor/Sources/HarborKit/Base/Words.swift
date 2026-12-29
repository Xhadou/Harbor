import Foundation
import Synchronization

/// The words the app shows, in the language the person picked in Harbor (not the Mac's).
/// A port of `src/lib/i18n/translate.ts`: the key is the English text, `{name}` is filled in,
/// and a table may hold `key#one`, `key#few` and `key#many` beside the plain key.
public struct Words: Sendable {
    public typealias Vars = [String: any CustomStringConvertible & Sendable]

    public struct Language: Sendable, Equatable, Identifiable {
        public let code: String
        /// Its name in English, which is also the key of its translated name.
        public let label: String
        public let nativeLabel: String
        public var id: String { code }
        public var isRightToLeft: Bool { code == "ar" }
    }

    /// Every language, in the order the current app lists them.
    public static let languages: [Language] = [
        .init(code: "en", label: trKey("English"), nativeLabel: "English"),
        .init(code: "ar", label: trKey("Arabic"), nativeLabel: "العربية"),
        .init(code: "zh", label: trKey("Chinese (Simplified)"), nativeLabel: "简体中文"),
        .init(code: "fr", label: trKey("French"), nativeLabel: "Français"),
        .init(code: "de", label: trKey("German"), nativeLabel: "Deutsch"),
        .init(code: "hi", label: trKey("Hindi"), nativeLabel: "हिन्दी"),
        .init(code: "id", label: trKey("Indonesian"), nativeLabel: "Bahasa Indonesia"),
        .init(code: "it", label: trKey("Italian"), nativeLabel: "Italiano"),
        .init(code: "ja", label: trKey("Japanese"), nativeLabel: "日本語"),
        .init(code: "ko", label: trKey("Korean"), nativeLabel: "한국어"),
        .init(code: "pl", label: trKey("Polish"), nativeLabel: "Polski"),
        .init(code: "pt", label: trKey("Portuguese (Brazil)"), nativeLabel: "Português"),
        .init(code: "ru", label: trKey("Russian"), nativeLabel: "Русский"),
        .init(code: "es", label: trKey("Spanish"), nativeLabel: "Español"),
        .init(code: "tr", label: trKey("Turkish"), nativeLabel: "Türkçe"),
        .init(code: "vi", label: trKey("Vietnamese"), nativeLabel: "Tiếng Việt"),
    ]

    /// `pt-BR` and `PT_br` are `pt`; anything Harbor has no words for is English.
    public static func normalize(_ code: String?) -> String {
        let first = (code ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? ""
        return languages.contains { $0.code == first } ? first : "en"
    }

    public let language: String
    let table: [String: String]
    let english: [String: String]

    public init(language: String, table: [String: String], english: [String: String]) {
        self.language = language
        self.table = table
        self.english = english
    }

    /// Reads `en.json` and the language's own table. A missing table leaves English.
    public init(language: String, folder: URL) {
        func read(_ code: String) -> [String: String] {
            guard let data = try? Data(contentsOf: folder.appending(path: "\(code).json")) else { return [:] }
            return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
        }
        let english = read("en")
        self.init(language: language, table: language == "en" ? english : read(language), english: english)
    }

    public func text(_ key: String, _ vars: Vars = [:]) -> String {
        var out = template(key, vars)
        for (name, value) in vars { out = out.replacingOccurrences(of: "{\(name)}", with: value.description) }
        return out
    }

    private func template(_ key: String, _ vars: Vars) -> String {
        if language != "en", let n = Self.count(key, vars), let form = Self.pluralForm(language, n),
            let variant = table["\(key)#\(form)"]
        {
            return variant
        }
        return table[key] ?? english[key] ?? key
    }

    /// The first `{placeholder}` of the key that holds a number decides the plural.
    private static func count(_ key: String, _ vars: Vars) -> Double? {
        if vars.isEmpty { return nil }
        for match in key.matches(of: /\{([A-Za-z0-9_]+)\}/) {
            switch vars[String(match.1)] {
            case let i as Int: return Double(i)
            case let d as Double where d.isFinite: return d
            default: continue
            }
        }
        return nil
    }

    static func pluralForm(_ language: String, _ n: Double) -> String? {
        let whole = n.rounded() == n
        let abs = Swift.abs(n)
        let mod10 = abs.truncatingRemainder(dividingBy: 10)
        let mod100 = abs.truncatingRemainder(dividingBy: 100)
        let slavicFew = (2...4).contains(mod10) && !(12...14).contains(mod100)
        switch language {
        case "de", "es", "it": return whole && abs == 1 ? "one" : "many"
        case "fr", "hi", "pt": return whole && abs <= 1 ? "one" : "many"
        case "ar": return !whole ? "many" : abs == 1 ? "one" : (2...10).contains(mod100) ? "few" : "many"
        case "pl": return !whole ? "many" : abs == 1 ? "one" : slavicFew ? "few" : "many"
        case "ru": return !whole ? "many" : mod10 == 1 && mod100 != 11 ? "one" : slavicFew ? "few" : "many"
        case "id", "ja", "ko", "tr", "vi", "zh": return "many"
        default: return nil
        }
    }

    private static let shared = Mutex(Words(language: "en", table: [:], english: [:]))

    public static var current: Words {
        get { shared.withLock { $0 } }
        set { shared.withLock { $0 = newValue } }
    }
}

/// The words for `key` in the picked language: `tr("Season {n}", ["n": 2])`.
/// `scripts/native-strings.mjs` finds keys by looking for this call, so the key is a literal.
public func tr(_ key: String, _ vars: Words.Vars = [:]) -> String { Words.current.text(key, vars) }

/// Marks a key that is looked up later by a variable, so the script finds it too.
public func trKey(_ key: String) -> String { key }
