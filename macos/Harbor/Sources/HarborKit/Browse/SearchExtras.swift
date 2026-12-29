import Foundation

// What the search box finds beside titles: the person the words name, film series, addons, and the anime
// a character is in (person-top-match.tsx, tvdb-collections.ts, search-addon-index.ts, anilist/character.ts).

extension [PersonHit] {
    /// The first of them, where the words are that person's name or its beginning.
    public func named(_ query: String) -> PersonHit? {
        guard let p = first, p.photo != nil else { return nil }
        let q = plainLetters(query), n = plainLetters(p.name)
        return q.count >= 3 && !n.isEmpty && (n.hasPrefix(q) || q.hasPrefix(n)) ? p : nil
    }
}

/// A series of films or shows TheTVDB keeps a list of.
public struct SeriesHit: Hashable, Sendable, Identifiable {
    public let id: Int
    public let name: String
    public let art: String?
}

public struct SeriesList: Hashable, Sendable {
    public struct Entry: Hashable, Sendable { public let isMovie: Bool, number: Int }
    public var name: String
    public var story: String?
    public var art: String?
    public var entries: [Entry]
}

extension [SeriesHit] {
    /// The one this title is part of: every word of its name is in the title's.
    public func holding(_ title: String?) -> SeriesHit? {
        guard let title else { return nil }
        let has = Set(plainLetters(title).split(separator: " "))
        return first { h in
            let words = plainLetters(h.name).split(separator: " ").filter { !["collection", "saga", "the"].contains($0) }
            return !words.isEmpty && words.allSatisfy(has.contains)
        }
    }
}

extension Tvdb {
    private static func art(_ path: String?) -> String? {
        path?.nilIfBlank.map { $0.hasPrefix("http") ? $0 : "https://artworks.thetvdb.com" + ($0.hasPrefix("/") ? "" : "/") + $0 }
    }

    /// Six at most.
    public func series(named words: String) async -> [SeriesHit] {
        let q = words.trimmed.lowercased()
        guard q.count >= 3 else { return [] }
        let found = await get("/search?query=\(q.queryEncoded)&type=list&limit=10")?.array ?? []
        return Array(found.compactMap { r in
            guard let id = r["tvdb_id"]?.looseInt, let name = r["name"]?.content?.nilIfBlank else { return nil }
            return SeriesHit(id: id, name: name, art: Self.art(r["image_url"]?.content))
        }.prefix(6))
    }

    public func list(_ id: Int) async -> SeriesList? {
        guard let o = await get("/lists/\(id)/extended")?.object, let name = o.content("name")?.nilIfBlank else { return nil }
        let entries = (o.array("entities") ?? []).stableSorted { ($0["order"]?.looseInt ?? 999) < ($1["order"]?.looseInt ?? 999) }.compactMap { e -> SeriesList.Entry? in
            if let n = e["movieId"]?.looseInt, n > 0 { return .init(isMovie: true, number: n) }
            return e["seriesId"]?.looseInt.flatMap { $0 > 0 ? .init(isMovie: false, number: $0) : nil }
        }
        return SeriesList(name: name, story: o.content("overview")?.nilIfBlank, art: Self.art(o.content("image")), entries: Array(entries.prefix(40)))
    }

    /// One of its titles as a card, under IMDb's number where it has one.
    public func title(_ e: SeriesList.Entry) async -> Meta? {
        guard let o = await get("/\(e.isMovie ? "movies" : "series")/\(e.number)/extended")?.object, let name = o.content("name")?.nilIfBlank else { return nil }
        let imdb = (o.array("remoteIds") ?? []).compactMap { $0["id"]?.content }.first { $0.wholeMatch(of: /tt\d+/) != nil }
        return Meta(id: imdb ?? "tvdb:\(e.isMovie ? "movie" : "series"):\(e.number)", type: e.isMovie ? "movie" : "series", name: name,
                    poster: Self.art(o.content("image")), releaseInfo: o["year"]?.text)
    }
}

extension AddonManager {
    /// The installed addons these words name or describe, the closest name first.
    public static func named(_ words: String, among addons: [JSON.Object], adult: Bool) -> [DirectoryAddon] {
        let q = words.trimmed.lowercased()
        guard q.count >= 2 else { return [] }
        func score(_ a: DirectoryAddon) -> Int { let n = a.name.lowercased(); return n == q ? 5 : n.hasPrefix(q) ? 4 : n.contains(q) ? 3 : 1 }
        return Array(addons.map(DirectoryAddon.init(descriptor:)).filter { a in
            (adult || !a.isAdult) && [a.name, a.description, a.descriptor.object("manifest")?.text("id") ?? "", AddonManager.host(a.descriptor) ?? ""].contains { $0.lowercased().contains(q) }
        }.stableSorted { score($0) > score($1) }.prefix(6))
    }

    /// Where it lives. The rest of its address may hold a sign-in.
    private static func host(_ d: JSON.Object) -> String? { urlOf(d).flatMap { URLComponents(string: $0)?.host } }
}

/// An anime character, and the anime they are in.
public struct CharacterHit: Hashable, Sendable {
    public var name: String
    public var native: String?
    public var picture: String?
    public var anime: [Meta]
}

extension Browsing {
    /// The words may name an anime, whose main character stands for it with what is related, or a character
    /// (anilistCharacterSearch).
    public func character(_ query: String) async -> CharacterHit? {
        let q = query.trimmed
        guard q.count >= 2, !viewer.isKid, !options.hideAnime else { return nil }
        let node = AniListBrowse.fields + " type isAdult startDate { year }", who = "name { full native } image { large }"
        let ask = """
        query ($q: String) { m: Page(perPage: 1) { media(search: $q, type: ANIME, sort: SEARCH_MATCH, isAdult: false) { \(node) \
        characters(role: MAIN, sort: FAVOURITES_DESC, perPage: 1) { nodes { \(who) } } relations { edges { node { \(node) } } } } } \
        c: Page(perPage: 1) { characters(search: $q, sort: SEARCH_MATCH) { \(who) media(sort: POPULARITY_DESC, perPage: 14) { edges { node { \(node) } } } } } }
        """
        guard let data = try? await aniList.ask(ask, ["q": .string(q)]) else { return nil }
        if let m = data["m"]?["media"]?.array?.first, ["TV", "TV_SHORT", "MOVIE"].contains(m["format"]?.string ?? ""),
           [m["title"]?["english"], m["title"]?["romaji"]].contains(where: { related($0?.content ?? "", q) }) {
            let edges = m["relations"]?["edges"]?.array ?? []
            if let hit = character(m["characters"]?["nodes"]?.array?.first, in: [m] + edges.compactMap { $0["node"] }) { return hit }
        }
        guard let c = data["c"]?["characters"]?.array?.first else { return nil }
        return character(c, in: (c["media"]?["edges"]?.array ?? []).compactMap { $0["node"] })
    }

    private func character(_ c: JSON?, in media: [JSON]) -> CharacterHit? {
        let native = c?["name"]?["native"]?.content?.trimmed.nilIfBlank
        guard let c, let name = c["name"]?["full"]?.content?.trimmed.nilIfBlank ?? native else { return nil }
        // Series before films and specials, each name once, three in all.
        let all = media.filter { $0["type"]?.string == "ANIME" && $0["isAdult"]?.looseBool != true }
        let main = all.filter { ["TV", "TV_SHORT", "ONA"].contains($0["format"]?.string ?? "") }, rest = all.filter { !["TV", "TV_SHORT", "ONA"].contains($0["format"]?.string ?? "") }
        var seen = Set<String>()
        let anime = (main + rest).compactMap { j -> Meta? in
            guard var m = AniListBrowse.Media(j, aniList.naming)?.meta, !titleKey(m.name).isEmpty, seen.insert(titleKey(m.name)).inserted else { return nil }
            m.releaseInfo = m.releaseInfo ?? j["startDate"]?["year"]?.looseInt.map(String.init)
            return m
        }.prefix(3)
        return anime.isEmpty ? nil : CharacterHit(name: name, native: native == name ? nil : native, picture: c["image"]?["large"]?.content, anime: Array(anime))
    }

    private func related(_ a: String, _ b: String) -> Bool {
        let x = plainLetters(a), y = plainLetters(b)
        return !x.isEmpty && !y.isEmpty && (x.contains(y) || y.contains(x))
    }
}
