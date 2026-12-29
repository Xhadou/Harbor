import Foundation

/// One addon in Stremio's catalogue, and the descriptor Stremio would install for it.
public struct CatalogAddon: Hashable, Sendable {
    public let id: String
    public let name: String
    public let description: String
    public let transportUrl: String
    public let official: Bool
    public let configurable: Bool
    public let needsSetup: Bool
    public let descriptor: JSON.Object

    public init(id: String, name: String, description: String, transportUrl: String, official: Bool, configurable: Bool, needsSetup: Bool, descriptor: JSON.Object) {
        self.id = id
        self.name = name
        self.description = description
        self.transportUrl = transportUrl
        self.official = official
        self.configurable = configurable
        self.needsSetup = needsSetup
        self.descriptor = descriptor
    }

    /// Installed already: by the addon, whatever options its installed address carries.
    public func installedIn(_ installedIds: Set<String>) -> Bool { installedIds.contains(id) }
}

public enum CatalogResult: Sendable {
    case loaded([CatalogAddon])
    /// Neither list could be read: the page says so instead of showing nothing.
    case failed(String)
}

/// Stremio's addon catalogue, as its own apps show it: Cinemeta serves it as two `addon_catalog`
/// lists, Stremio's own addons and the community's. Official first, each addon once.
public enum AddonCatalog {
    private static let base = "https://v3-cinemeta.strem.io/addon_catalog/all"
    private static let lists = [("\(base)/official.json", true), ("\(base)/community.json", false)]

    /// Reads both lists with `get`, which answers a list's text or throws.
    public static func fetch(get: @escaping @Sendable (String) async throws -> String) async -> CatalogResult {
        let results = await withTaskGroup(of: (Int, [CatalogAddon]?).self) { group in
            for (i, (url, official)) in lists.enumerated() {
                group.addTask { (i, try? parse(await get(url), official: official)) }
            }
            var out = [[CatalogAddon]?](repeating: nil, count: lists.count)
            for await (i, r) in group { out[i] = r }
            return out
        }
        if results.allSatisfy({ $0 == nil }) {
            return .failed("Stremio's catalogue can't be reached right now. Check the connection, then try again.")
        }
        var seen = Set<String>()
        var out: [CatalogAddon] = []
        for a in results.compactMap({ $0 }).joined() where seen.insert(a.id).inserted { out.append(a) }
        return .loaded(out)
    }

    public struct NotACatalogue: Error {}

    /// One list's addons; throws when the text isn't a catalogue at all.
    public static func parse(_ text: String, official: Bool) throws -> [CatalogAddon] {
        guard let addons = (try? JSON(parsing: text))?.object?["addons"]?.array else { throw NotACatalogue() }
        return addons.compactMap { el in
            guard let d = el.object, let url = AddonManager.urlOf(d), let m = d["manifest"]?.object, let id = AddonManager.idOf(d) else { return nil }
            return CatalogAddon(
                id: id, name: AddonManager.nameOf(d),
                description: shortly(m["description"]?.text ?? ""),
                transportUrl: url, official: official,
                configurable: AddonManager.configurable(d), needsSetup: AddonManager.needsSetup(d),
                descriptor: d
            )
        }
    }

    // A row's line, not a page: the first sentence, and no more than a line and a half of it.
    private static func shortly(_ s: String) -> String {
        let one = collapsed(s)
        let sentence = firstSentence(one) ?? one
        return sentence.length <= 110 ? sentence : sentence.take(108).substringBeforeLast(" ") + "…"
    }

    private static func isSpace(_ u: UInt8) -> Bool { u == 0x20 || (0x09...0x0D).contains(u) }

    /// `replace(Regex("\\s+"), " ").trim()`
    private static func collapsed(_ s: String) -> String {
        var out: [UInt8] = []
        var gap = false
        for b in s.utf8 {
            if isSpace(b) { gap = true; continue }
            if gap { out.append(0x20); gap = false }
            out.append(b)
        }
        if gap { out.append(0x20) }
        return String(decoding: out, as: UTF8.self).trimmed
    }

    /// `^(.+?[.!?])(\s|$)`, group 1: up to the first of `.!?` that is followed by a space or the end.
    /// `.` stops at a line terminator, and `$` also stands before one that ends the text.
    private static func firstSentence(_ s: String) -> String? {
        let u = Array(s.unicodeScalars)
        func lineEnd(_ c: Unicode.Scalar) -> Bool { [0x0A, 0x0D, 0x85, 0x2028, 0x2029].contains(c.value) }
        guard u.count > 1 else { return nil }
        for i in 1..<u.count {
            if lineEnd(u[i - 1]) { return nil }
            guard [".", "!", "?"].contains(u[i]) else { continue }
            let rest = u.count - i - 1
            let after = rest > 0 ? u[i + 1] : nil
            if rest == 0 || (after.map { $0.value < 0x80 && isSpace(UInt8($0.value)) } ?? false) || (rest == 1 && after.map(lineEnd) == true) {
                var out = String.UnicodeScalarView()
                out.append(contentsOf: u[0...i])
                return String(out)
            }
        }
        return nil
    }
}
