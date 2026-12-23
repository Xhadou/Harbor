import Foundation

/// A look the viewer named (player/sub-presets.ts).
public struct SavedLook: Identifiable, Hashable, Sendable {
    /// As it is kept, with whatever another version put beside.
    var raw: JSON.Object
    public var id: String { raw.string("id") ?? "" }
    public var name: String { raw.string("name") ?? "" }
    /// The settings it puts in place.
    public var values: [String: JSON] {
        let o = raw.object("values") ?? .init()
        return Dictionary(uniqueKeysWithValues: SavedLooks.fields.compactMap { f in o[f].map { (f, $0) } })
    }

    init?(_ json: JSON) {
        guard let o = json.object, o.string("id")?.isEmpty == false, o.string("name") != nil, o.object("values") != nil else { return nil }
        raw = o
    }

    init(id: String, name: String, values: JSON.Object) { raw = ["id": .string(id), "name": .string(name), "values": .object(values)] }

    /// Whether the settings look like this now.
    public func matches(_ settings: JSON.Object?) -> Bool {
        let now = SavedLooks.snapshot(settings)
        return values.allSatisfy { f, v in
            if let a = v.double, let b = now[f]?.double { return a == b }
            return v == now[f]
        }
    }
}

/// The saved looks of this Mac, for all profiles, under the released app's key.
public struct SavedLooks: Sendable {
    public static let key = "harbor.sub.presets.v1"
    public static let most = 12
    public static let fields = [
        "subStyle", "subFontFamily", "subFontSize", "subFontColor", "subBorderColor", "subBorderSize", "subMarginY", "subAlignX",
        "subAssOverride", "subBoxOpacity", "subBoxColor", "subOpacity", "subLineSpacing",
    ]
    private let store: any Store

    public init(_ store: any Store) { self.store = store }

    /// There until the viewer first changes the list.
    static let seeds: [SavedLook] = {
        func look(_ id: String, _ name: String, _ changes: JSON.Object) -> SavedLook {
            var v: JSON.Object = [
                "subStyle": "outline", "subFontFamily": "inter", "subFontSize": 40, "subFontColor": "#FFFFFF", "subBorderColor": "#000000",
                "subBorderSize": 2, "subMarginY": 14, "subAlignX": "center", "subAssOverride": "scale", "subBoxOpacity": 0.6,
                "subBoxColor": "#000000", "subOpacity": 1, "subLineSpacing": 0,
            ]
            for (k, c) in changes { v[k] = c }
            return SavedLook(id: id, name: name, values: v)
        }
        return [
            look("english", "English", ["subStyle": "shadow", "subFontSize": 28, "subBorderSize": 0, "subMarginY": 10]),
            look("foreign", "Foreign", [:]),
            look("arabic", "Arabic", ["subFontFamily": "arabic", "subAssOverride": "force"]),
        ]
    }()

    public var all: [SavedLook] {
        guard let kept = store.string(Self.key).flatMap({ try? JSON(parsing: $0) })?.array else { return Self.seeds }
        return kept.compactMap(SavedLook.init)
    }

    /// The settings a look is made of, as they are now.
    static func snapshot(_ settings: JSON.Object?) -> JSON.Object {
        JSON.Object(fields.map { f in (f, settings?[f] ?? macDefaultSettings[f] ?? .null) })
    }

    /// Adds the present look under a name; nil when there is no name or no room.
    public func add(_ name: String, _ settings: JSON.Object?) -> SavedLook? {
        let name = JS.trim(name), all = all
        guard !name.isEmpty, all.count < Self.most else { return nil }
        let base = String(JS.lowercased(name).split(whereSeparator: \.isWhitespace).joined(separator: "-").prefix(24))
        var n = all.count
        while all.contains(where: { $0.id == "\(base)-\(n)" }) { n += 1 }
        let look = SavedLook(id: "\(base)-\(n)", name: name, values: Self.snapshot(settings))
        write(all + [look])
        return look
    }

    /// Puts the present look in the place of a saved one.
    public func replace(_ id: String, _ settings: JSON.Object?) {
        write(all.map { l in
            guard l.id == id else { return l }
            var l = l, v = l.raw.object("values") ?? .init()
            for (k, now) in Self.snapshot(settings) { v[k] = now }
            l.raw["values"] = .object(v)
            return l
        })
    }

    public func remove(_ id: String) { write(all.filter { $0.id != id }) }

    private func write(_ looks: [SavedLook]) { store.set(JSON.array(looks.map { .object($0.raw) }).serialized, for: Self.key) }
}
