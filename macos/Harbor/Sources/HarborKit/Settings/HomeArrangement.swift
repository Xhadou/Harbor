import Foundation

/// How a profile arranged its Home (the `home` document, home-customization.ts): the order of the
/// rows, the hidden ones and the renamed ones, by the current app's row keys.
public struct HomeArrangement: Hashable, Sendable {
    public var order: [String] = []
    public var hidden: Set<String> = []
    public var renamed: [String: String] = [:]
    public var addonNames = false
    /// The rows numbered 1, 2, 3 like the Top 10.
    public var numerals: Set<String> = []
    /// The row the big picture takes its titles from; Settings' own choice without one.
    public var heroSource: String?
    /// Continue Watching stands over the big picture.
    public var continueFirst = false
    /// The rows of folders the profile brought.
    public var sources: [SourceRow] = []

    /// What isn't one of the rows, by the released app's keys: what can be hidden of it.
    public enum Part: String, CaseIterable, Sendable { case hero, again = "cw", newEpisodes = "new-episodes", topTen = "top10", collections }
    public func shows(_ p: Part) -> Bool { !hidden.contains(p.rawValue) }

    public init(_ doc: JSON.Object?) {
        guard let doc else { return }
        order = doc.strings("order") ?? []
        hidden = Set(doc.strings("hidden") ?? [])
        for (k, v) in doc["renamed"]?.object ?? JSON.Object() { if let name = v.string, !name.isEmpty { renamed[k] = name } }
        addonNames = addonNamesOn(doc)
        numerals = Set(doc.strings("numerals") ?? [])
        heroSource = doc["heroSource"]?.string
        continueFirst = doc["cwTop"]?.looseBool ?? false
        sources = SourceRow.all(doc)
    }

    /// The key of an addon's catalogue (addons.ts `buildHomeRows`).
    public static func key(addonId: String, type: String, catalog: String) -> String { "\(addonId)-\(type)-\(catalog)" }

    /// `keys` in the profile's order; one it never placed follows, where it stood.
    public func ordered(_ keys: [String]) -> [String] {
        let live = Set(keys)
        var seen = Set<String>()
        return order.filter { live.contains($0) && seen.insert($0).inserted } + keys.filter { seen.insert($0).inserted }
    }

    // Each change is made to the document itself, so the numerals, the hero's source and what a
    // newer build added stay as they came.

    /// `key` one place up or down among `keys`, the rows there are now.
    public static func move(_ doc: JSON.Object, _ key: String, by: Int, among keys: [String]) -> JSON.Object {
        var order = HomeArrangement(doc).ordered(keys)
        guard let i = order.firstIndex(of: key), order.indices.contains(i + by) else { return doc }
        order.swapAt(i, i + by)
        return doc.setting([("order", .array(order.map(JSON.string)))])
    }

    public static func hide(_ doc: JSON.Object, _ key: String, _ on: Bool) -> JSON.Object {
        var hidden = (doc.strings("hidden") ?? []).filter { $0 != key }
        if on { hidden.append(key) }
        return doc.setting([("hidden", .array(hidden.map(JSON.string)))])
    }

    public static func number(_ doc: JSON.Object, _ key: String, _ on: Bool) -> JSON.Object {
        doc.setting([("numerals", .array(((doc.strings("numerals") ?? []).filter { $0 != key } + (on ? [key] : [])).map(JSON.string)))])
    }

    /// Nil lets Settings choose again.
    public static func feature(_ doc: JSON.Object, _ key: String?) -> JSON.Object { doc.setting([("heroSource", key.map(JSON.string) ?? .null)]) }

    /// `key` to where `other` stands, everything between making room.
    public static func place(_ doc: JSON.Object, _ key: String, at other: String, among keys: [String]) -> JSON.Object {
        var order = HomeArrangement(doc).ordered(keys)
        guard key != other, let from = order.firstIndex(of: key), let to = order.firstIndex(of: other) else { return doc }
        order.remove(at: from)
        order.insert(key, at: to)
        return doc.setting([("order", .array(order.map(JSON.string)))])
    }

    public static func nameAddons(_ doc: JSON.Object, _ on: Bool) -> JSON.Object { doc.setting([(addonNamesKey, .bool(on))]) }
    public static func leadWithContinue(_ doc: JSON.Object, _ on: Bool) -> JSON.Object { doc.setting([("cwTop", .bool(on))]) }

    /// Everything as it came, save for what isn't about the rows; what the profile brought stays, as nothing else has it.
    public static func reset(_ doc: JSON.Object) -> JSON.Object {
        doc.setting([("order", []), ("hidden", []), ("renamed", .object(JSON.Object())), ("numerals", []), ("heroSource", .null), ("cwTop", false)])
    }

    /// A blank name gives the row its own back.
    public static func rename(_ doc: JSON.Object, _ key: String, _ name: String) -> JSON.Object {
        var renamed = doc["renamed"]?.object ?? JSON.Object()
        renamed[key] = name.nilIfBlank.map { .string($0.trimmed) }
        return doc.setting([("renamed", .object(renamed))])
    }
}
