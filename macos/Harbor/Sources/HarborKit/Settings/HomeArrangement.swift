import Foundation

/// How a profile arranged its Home (the `home` document, home-customization.ts): the order of the
/// rows, the hidden ones and the renamed ones, by the current app's row keys.
public struct HomeArrangement: Hashable, Sendable {
    public var order: [String] = []
    public var hidden: Set<String> = []
    public var renamed: [String: String] = [:]
    public var addonNames = false

    public init(_ doc: JSON.Object?) {
        guard let doc else { return }
        order = doc.strings("order") ?? []
        hidden = Set(doc.strings("hidden") ?? [])
        for (k, v) in doc["renamed"]?.object ?? JSON.Object() { if let name = v.string, !name.isEmpty { renamed[k] = name } }
        addonNames = addonNamesOn(doc)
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

    /// A blank name gives the row its own back.
    public static func rename(_ doc: JSON.Object, _ key: String, _ name: String) -> JSON.Object {
        var renamed = doc["renamed"]?.object ?? JSON.Object()
        renamed[key] = name.nilIfBlank.map { .string($0.trimmed) }
        return doc.setting([("renamed", .object(renamed))])
    }
}
