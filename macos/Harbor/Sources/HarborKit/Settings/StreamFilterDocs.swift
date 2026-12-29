import Foundation

/// The saved stream filters as settings hold them (`customStreamFilters`, `activeStreamFilterId`).
extension CustomStreamFilter {
    public init?(_ o: JSON.Object) {
        guard let id = o.string("id") else { return nil }
        self.init(id: id, name: o.string("name") ?? "", resolution: o.strings("resolution"), source: o.strings("source"), codec: o.strings("codec"),
                  audio: o.strings("audio"), requireHdr: o.bool("requireHdr"), cachedOnly: o.bool("cachedOnly"),
                  minSeeders: o.double("minSeeders"), maxSizeGb: o.double("maxSizeGb"))
    }

    /// The filter over `kept`, what was stored for it, so a field a newer build added stays.
    public func json(kept: JSON.Object? = nil) -> JSON.Object {
        func list(_ v: [String]?) -> JSON { .array((v ?? []).map(JSON.string)) }
        func number(_ v: Double?) -> JSON { v.map { $0 == $0.rounded() ? JSON(Int($0)) : .number(String($0)) } ?? .null }
        return (kept ?? JSON.Object()).setting([
            ("id", .string(id)), ("name", .string(name)), ("resolution", list(resolution)), ("source", list(source)), ("codec", list(codec)),
            ("audio", list(audio)), ("requireHdr", .bool(requireHdr ?? false)), ("cachedOnly", .bool(cachedOnly ?? false)),
            ("minSeeders", number(minSeeders)), ("maxSizeGb", number(maxSizeGb)),
        ])
    }
}

extension CustomStreamFilters {
    public static let field = "customStreamFilters", activeField = "activeStreamFilterId"

    public static func saved(_ settings: JSON.Object?) -> [CustomStreamFilter] {
        (settings?[field]?.array ?? []).compactMap { $0.object.flatMap(CustomStreamFilter.init) }
    }

    /// The filter in use: the picked one, unless it asks for nothing.
    public static func active(_ settings: JSON.Object?) -> CustomStreamFilter? {
        guard let id = settings?.string(activeField) else { return nil }
        return saved(settings).first { $0.id == id && !isEmpty($0) }
    }

    /// Saves `filter`, which is then the one in use; an empty one never is.
    public static func saving(_ filter: CustomStreamFilter, in settings: JSON.Object?) -> [String: JSON?] {
        var list = settings?[field]?.array ?? []
        let at = list.firstIndex { $0["id"]?.string == filter.id }
        let doc = JSON.object(filter.json(kept: at.flatMap { list[$0].object }))
        if let at { list[at] = doc } else { list.append(doc) }
        let now = active(settings)?.id
        let next = isEmpty(filter) ? (now == filter.id ? nil : now) : filter.id
        return [field: .array(list), activeField: next.map(JSON.string) ?? .null]
    }

    public static func removing(_ id: String, in settings: JSON.Object?) -> [String: JSON?] {
        var changes: [String: JSON?] = [field: .array((settings?[field]?.array ?? []).filter { $0["id"]?.string != id })]
        if settings?.string(activeField) == id { changes[activeField] = .some(.null) }
        return changes
    }
}

/// `streamPriority`: the addons the viewer put in order, by key and name.
public enum StreamPriorityList {
    public static let field = "streamPriority"
    public struct Entry: Hashable, Sendable, Identifiable {
        public var key: String
        public var name: String
        public var id: String { key }
        public init(key: String, name: String) { self.key = key; self.name = name }
    }

    public static func read(_ settings: JSON.Object?) -> [Entry] {
        (settings?[field]?.array ?? []).compactMap { e in e["key"]?.string.map { Entry(key: $0, name: e["name"]?.string ?? $0) } }
    }

    public static func json(_ list: [Entry]) -> JSON {
        .array(list.prefix(64).map { .object(["key": .string($0.key), "name": .string($0.name)]) })
    }
}

extension Addon {
    public var givesStreams: Bool { resources.contains { $0.name == "stream" } }

    /// The addon as the ranking knows it.
    public var ranked: AddonDescriptor {
        AddonDescriptor(manifestId: id.isEmpty ? nil : id, manifestName: name, resourceNames: resources.map(\.name), transportUrl: base)
    }
}
