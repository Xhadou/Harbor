import Foundation

/// Episodes a profile doesn't want in a show's list (hidden-episodes.ts): "tt0903747|1|2", each
/// profile its own.
public struct HiddenEpisodes: Sendable {
    public static func key(_ profile: String) -> String { "harbor.hiddenepisodes.\(profile)" }
    private let store: Store
    private let profile: String

    public init(_ store: Store, profile: String) { self.store = store; self.profile = profile }

    private var all: [String] { store.string(Self.key(profile)).flatMap { try? JSON(parsing: $0) }?.array?.compactMap(\.string) ?? [] }

    /// By season and episode, as watched ones are listed: "1:2".
    public func of(_ title: String) -> Set<String> {
        Set(all.compactMap { k in
            let p = k.split(separator: "|")
            guard p.count == 3, p[0] == title, Int(p[1]) != nil, Int(p[2]) != nil else { return nil }
            return "\(p[1]):\(p[2])"
        })
    }

    public func set(_ title: String, _ e: Video, hidden: Bool) {
        let k = "\(title)|\(e.season)|\(e.episode)"
        var list = all.filter { $0 != k }
        if hidden { list.append(k) }
        store.set(JSON.array(list.map(JSON.string)).serialized, for: Self.key(profile))
    }
}

/// A part of a show's story, whatever seasons its episodes are in.
public struct StoryArc: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// "1:2"
    public var episodes: [String]
}

/// The scores and larger pictures of a season's episodes, by episode number.
public struct SeasonScores: Hashable, Sendable {
    public var scores: [Int: Double] = [:]
    /// IMDb's rather than TMDB's.
    public var imdb = false
}

extension Browsing {
    /// A season's scores: OMDb's with a key, else TMDB's (omdb.ts `performSeasonFetch`).
    public func episodeScores(imdb: String?, tmdb id: String?, season: Int, omdbKey: String?) async -> SeasonScores {
        if let imdb, imdb.hasPrefix("tt"), season > 0, let k = omdbKey?.trimmed.nilIfBlank,
           let o = await Ratings.omdbObject(http, "i=\(imdb)&Season=\(season)", key: k) {
            var out: [Int: Double] = [:]
            for e in (o["Episodes"]?.array ?? []).compactMap(\.object) { if let n = e["Episode"]?.looseInt, let v = e["imdbRating"]?.looseDouble, v > 0 { out[n] = v } }
            if !out.isEmpty { return SeasonScores(scores: out, imdb: true) }
        }
        guard let n = id.flatMap(Tmdb.tmdbId)?.id, tmdb.hasKey, let o = try? await tmdb.get("tv/\(n)/season/\(season)") else { return SeasonScores() }
        var out: [Int: Double] = [:]
        for e in (o["episodes"]?.array ?? []).compactMap(\.object) { if let n = e["episode_number"]?.looseInt, let v = e["vote_average"]?.looseDouble, v > 0 { out[n] = v } }
        return SeasonScores(scores: out)
    }

    /// Pictures to stand behind a title one after another, the ones without words first voted.
    public func backdrops(tmdb id: String) async -> [String] {
        guard tmdb.hasKey, let t = Tmdb.tmdbId(id), let all = try? await tmdb.get("\(t.kind)/\(t.id)/images", ["include_image_language": "null"])["backdrops"]?.array else { return [] }
        return all.compactMap(\.object).filter { ($0["width"]?.looseInt ?? 0) >= 1280 }.prefix(8).compactMap { $0.content("file_path").map { "https://image.tmdb.org/t/p/original\($0)" } }
    }

    /// The show's story arcs, where TMDB has them.
    public func arcs(tmdb id: String) async -> [StoryArc] {
        guard tmdb.hasKey, let n = Tmdb.tmdbId(id)?.id, let groups = try? await tmdb.get("tv/\(n)/episode_groups")["results"]?.array?.compactMap(\.object),
              let group = StoryArc.pick(groups), let o = try? await tmdb.get("tv/episode_group/\(group)") else { return [] }
        return StoryArc.read(o)
    }
}

extension StoryArc {
    /// Of a show's groupings, the one by story arc (type 5) with the most parts.
    static func pick(_ groups: [JSON.Object]) -> String? {
        groups.filter { $0["type"]?.looseInt == 5 }.max { ($0["group_count"]?.looseInt ?? 0) < ($1["group_count"]?.looseInt ?? 0) }?.content("id")
    }

    static func read(_ o: JSON.Object) -> [StoryArc] {
        (o["groups"]?.array ?? []).compactMap(\.object).stableSorted { ($0["order"]?.looseInt ?? 0) < ($1["order"]?.looseInt ?? 0) }.compactMap { g in
            let list = (g["episodes"]?.array ?? []).compactMap(\.object).stableSorted { ($0["order"]?.looseInt ?? 0) < ($1["order"]?.looseInt ?? 0) }.compactMap { e -> String? in
                guard let s = e["season_number"]?.looseInt, let n = e["episode_number"]?.looseInt else { return nil }
                return "\(s):\(n)"
            }
            guard let id = g.content("id"), !list.isEmpty else { return nil }
            return StoryArc(id: id, name: g.content("name") ?? "", episodes: list)
        }
    }
}

/// An episode's still at the size it is shown: TMDB and Stremio's art service keep several.
public func episodeStill(_ url: String?, sharp: Bool) -> String? {
    let t = tmdbSize(url, sharp ? "w780" : "w300")
    guard sharp, let t, t.contains("episodes.metahub.space") else { return t }
    return t.replacing(/\/w\d+\.jpg$/, with: "/w780.jpg")
}
