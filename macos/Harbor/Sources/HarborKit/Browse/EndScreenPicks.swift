import Foundation

// What an anime's end recommends, and whether its story goes on (anime-recommendations.ts, series-finale.ts).

extension Browsing {
    private func kitsu(_ path: String) async -> JSON? {
        let r = try? await http.send(HTTPRequest("GET", "https://kitsu.io/api/edge\(path)", headers: ["Accept": "application/vnd.api+json"]))
        return r?.ok == true ? r?.json : nil
    }

    /// Its neighbours on Kitsu, with what each is to it.
    private func kin(of kitsuId: Int) async -> [(role: String, show: JSON)] {
        guard let j = await kitsu("/anime/\(kitsuId)/media-relationships?include=destination&page%5Blimit%5D=12") else { return [] }
        var shows: [String: JSON] = [:]
        for i in j["included"]?.array ?? [] where i["type"]?.string == "anime" { if let id = i["id"]?.text { shows[id] = i } }
        return (j["data"]?.array ?? []).compactMap { e in
            guard let to = e["relationships"]?["destination"]?["data"]?["id"]?.text, let show = shows[to] else { return nil }
            return (e["attributes"]?["role"]?.string?.lowercased() ?? "related", show)
        }
    }

    /// What AniList's viewers recommend after it, then what is most watched of its genre; nothing of its own story.
    public func likeAnime(kitsu n: Int, most: Int = 18) async -> [Meta] {
        async let related = kin(of: n)
        async let picks = recommended(kitsu: n)
        async let similar = sameGenre(as: n)
        var seen = Set(["kitsu:\(n)"] + (await related).compactMap { $0.show["id"]?.text.map { "kitsu:\($0)" } }), names = Set<String>()
        let all = await picks + similar
        return Array(all.filter { m in
            guard !seen.contains(m.id), !options.hideAdult || !AdultText.matches(m.name), names.insert(m.name.trimmed.lowercased()).inserted else { return false }
            return seen.insert(m.id).inserted
        }.prefix(most))
    }

    private func recommended(kitsu n: Int) async -> [Meta] {
        guard let id = await animeIds(Meta(id: "kitsu:\(n)", type: "series", name: ""), nil)?.aniList,
              let data = try? await aniList.ask(
                "query ($id: Int) { Media(id: $id, type: ANIME) { recommendations(sort: RATING_DESC, perPage: 24) { nodes { mediaRecommendation { \(AniListBrowse.fields) } } } } }", ["id": JSON(id)]) else { return [] }
        return (data["Media"]?["recommendations"]?["nodes"]?.array ?? []).compactMap { $0["mediaRecommendation"].flatMap { AniListBrowse.Media($0, options.animeNaming)?.meta } }
    }

    private func sameGenre(as n: Int) async -> [Meta] {
        let genre = await kitsu("/anime/\(n)?include=genres")?["included"]?.array?.first { $0["type"]?.string == "genres" }?["attributes"]
        guard let slug = genre?["slug"]?.string ?? genre?["name"]?.string.map(Self.slug), !slug.isEmpty,
              let q = slug.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return [] }
        let age = options.hideAdult ? "&filter%5BageRating%5D=G,PG,R" : ""
        return (await kitsu("/anime?filter%5Bgenres%5D=\(q)\(age)&sort=-userCount&page%5Blimit%5D=20")?["data"]?.array ?? []).compactMap { AnimeHit(kitsu: $0)?.meta }
    }

    static func slug(_ genre: String) -> String {
        genre.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.joined(separator: "-")
    }

    /// A sequel of it is out, so its last episode is no end.
    public func goesOn(kitsu n: Int, now: Int) async -> Bool {
        await kin(of: n).contains { role, show in role == "sequel" && Self.isOut(show["attributes"], now: now) }
    }

    static func isOut(_ show: JSON?, now: Int) -> Bool {
        if ["finished", "current"].contains(show?["status"]?.string) { return true }
        return show?["startDate"]?.string.flatMap(ISODate.dateMs).map { $0 <= now } ?? false
    }
}
