import Foundation

/// An addon's own collections: cards of a catalogue that stand for several titles
/// (addons.ts `isCollectionCatalog`, addon-collection.tsx).
public enum AddonCollections {
    /// By the word in the catalogue's type, id or name.
    static func isOne(type: String?, id: String?, name: String?) -> Bool {
        "\(type ?? "") \(id ?? "") \(name ?? "")".range(of: #"\bcollections\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// A member's kind by its id, or the collection's own.
    static func type(_ id: String, _ own: String) -> String {
        if id.hasPrefix("tmdb:tv:") { return "series" }
        if id.hasPrefix("tmdb:movie:") { return "movie" }
        if ["kitsu:", "mal:", "anilist:", "anidb:"].contains(where: id.hasPrefix) { return "series" }
        return own == "movie" ? "movie" : "series"
    }

    /// The addon lists a collection's titles as if they were its episodes.
    static func members(_ videos: [Video], of type: String) -> [Meta] {
        videos.compactMap { v in
            guard !v.id.isEmpty else { return nil }
            return Meta(id: v.id, type: Self.type(v.id, type), name: v.name ?? v.title ?? v.id, poster: v.poster ?? v.thumbnail, background: v.background, releaseInfo: v.released.map { String($0.prefix(4)) })
        }
    }

    /// Each once, without the collection itself.
    static func distinct(_ titles: [Meta], except id: String) -> [Meta] {
        var seen: Set<String> = [id]
        return titles.filter { !$0.id.isEmpty && seen.insert($0.id).inserted }
    }
}

extension [Meta] {
    /// As the cards of a catalogue of collections: each with the titles its addon told of already.
    func collections(_ are: Bool) -> [Meta] {
        guard are else { return self }
        return map { m in var m = m; m.members = AddonCollections.distinct(AddonCollections.members(m.videos, of: m.type), except: m.id); return m }
    }
}

extension Browsing {
    public struct AddonCollection: Hashable, Sendable {
        public var background: String?
        public var story: String?
        public var members: [Meta] = []
    }

    /// What is in an addon's collection: from its own page there, else from the catalogue of its
    /// name. Empty when neither has a title, and it is an ordinary one after all.
    public func collection(at base: String, type: String, id: String) async throws -> AddonCollection {
        var c = AddonCollection()
        let r = try? await http.send(HTTPRequest("GET", addonURL(base, "meta/\(type)/\(id).json"), headers: ["Accept": "application/json"]))
        try Task.checkCancellation()
        if let r, r.ok, let m = r.json?["meta"].flatMap(Meta.init(json:)) {
            c.background = m.background; c.story = m.description
            c.members = AddonCollections.distinct(AddonCollections.members(m.videos, of: type), except: id)
        }
        if c.members.isEmpty {
            c.members = AddonCollections.distinct((try? await catalogues.titles(addonURL(base, "catalog/\(type)/\(id).json"))) ?? [], except: id)
            try Task.checkCancellation()
        }
        c.members = await gate.allowed(shown(c.members.from(base)))
        return c
    }
}
