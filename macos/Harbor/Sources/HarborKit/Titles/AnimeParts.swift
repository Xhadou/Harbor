import Foundation

/// Anime whose seasons are titles of their own, as one list: the entry that plays with those before and after it
/// (player/episode-panel/use-anime-entries.ts, anime-entry.ts). The Kitsu addon's details name each one's neighbours.
public actor AnimeParts {
    public struct Part: Sendable, Hashable, Identifiable {
        public var id: String
        /// Its number where the parts are known by one, as Bleach's last four are.
        public var season: Int?
        public var meta: Meta
    }

    private struct Page: Sendable { var meta: Meta, before: String?, after: String? }

    private let http: HTTPClient
    private var pages: [String: Page?] = [:]
    private var chains: [String: [Part]] = [:]

    public init(http: HTTPClient) { self.http = http }

    /// The entry a video of the anime listings belongs to: "kitsu:1" for "kitsu:1:3".
    public static func entry(video: String, title: String) -> String? {
        for id in [video, title] where SourceHistory.isAnimeListing(id) {
            let p = id.split(separator: ":")
            if p.count >= 2, Int(p[1]) != nil { return "\(p[0]):\(p[1])" }
        }
        return nil
    }

    /// All of them in order, the one asked about among them; alone where it has no neighbours.
    public func chain(of id: String, _ now: Meta) async -> [Part] {
        if let had = chains[id] { return had }
        var seen: Set<String> = [id], before: [Part] = [], after: [Part] = [], at = id
        for _ in 0..<10 {
            guard let p = await previous(at), seen.insert(p).inserted else { break }
            before.insert(await part(p), at: 0)
            at = p
        }
        at = id
        for _ in 0..<20 {
            guard let n = await page(at)?.after, seen.insert(n).inserted else { break }
            after.append(await part(n))
            at = n
        }
        guard !Task.isCancelled else { return [] }
        let own = Part(id: id, season: Self.season(id), meta: now.id == id ? now : await page(id)?.meta ?? now)
        let all = before + [own] + after
        chains[id] = all
        return all
    }

    private static func number(_ id: String) -> Int? { id.hasPrefix("kitsu:") ? Int(id.dropFirst(6)) : nil }
    private static func season(_ id: String) -> Int? { AnimeCore.splitFranchiseDisplaySeason(number(id).map(Double.init)) }

    private func part(_ id: String) async -> Part {
        Part(id: id, season: Self.season(id), meta: await page(id)?.meta ?? Meta(id: id, type: "series", name: id))
    }

    private func page(_ id: String) async -> Page? {
        if let had = pages[id] { return had }
        var failed = false
        for type in ["series", "movie"] {
            guard let r = try? await http.send(HTTPRequest("GET", "\(Anime.kitsuMeta)/meta/\(type)/\(id).json")) else { failed = true; continue }
            if !r.ok, r.status != 404, r.status != 410 { failed = true }
            guard r.ok, let raw = r.json?["meta"], var m = Meta(json: raw), !m.id.isEmpty else { continue }
            m.id = id
            let p = Page(meta: m, before: Self.link(raw, "prequel"), after: Self.link(raw, "sequel"))
            pages[id] = .some(p)
            return p
        }
        if !failed { pages[id] = .some(nil) }
        return nil
    }

    /// The first of that kind the details name, where it is a series' page.
    private static func link(_ meta: JSON, _ kind: String) -> String? {
        let hit = meta["links"]?.array?.first {
            guard $0["category"]?.string?.lowercased() == "franchise", let name = $0["name"]?.string?.lowercased(), name.hasPrefix(kind) else { return false }
            return name.dropFirst(kind.count).first.map { !($0.isLetter || $0.isNumber || $0 == "_") } ?? true
        }
        guard let url = hit?["url"]?.string, let from = url.range(of: "/detail/series/") else { return nil }
        return String(url[from.upperBound...].prefix { !"/?#".contains($0) }).removingPercentEncoding.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Where the details don't name it: from the first entry, as Kitsu relates them, on to this one.
    private func previous(_ id: String) async -> String? {
        if let p = await page(id)?.before, p != id { return p }
        guard let n = Self.number(id) else { return nil }
        let root = "kitsu:\(await first(n))"
        guard root != id else { return nil }
        var at = root
        for _ in 0..<20 {
            guard let next = await page(at)?.after else { return nil }
            if next == id { return at }
            at = next
        }
        return nil
    }

    private func first(_ start: Int) async -> Int {
        var now = start, seen: Set<Int> = [start]
        for _ in 0..<8 {
            guard let r = try? await http.send(HTTPRequest("GET", "https://kitsu.io/api/edge/anime/\(now)/media-relationships?include=destination&page%5Blimit%5D=12", headers: ["Accept": "application/vnd.api+json"])),
                  r.ok, let body = r.json else { break }
            var shows: [String: JSON] = [:]
            for i in body["included"]?.array ?? [] where i["type"]?.string == "anime" { if let id = i["id"]?.text { shows[id] = i["attributes"] } }
            let before = (body["data"]?.array ?? []).compactMap { e -> (film: Int, year: Int, id: Int)? in
                guard e["attributes"]?["role"]?.string?.lowercased() == "prequel", let to = e["relationships"]?["destination"]?["data"]?["id"]?.text, let a = shows[to],
                      let id = Int(to), !seen.contains(id) else { return nil }
                return (a["subtype"]?.string == "movie" ? 1 : 0, a["startDate"]?.string.flatMap { Int($0.prefix(4)) } ?? 9999, id)
            }
            guard let next = before.min(by: { $0 < $1 }) else { break }
            now = next.id
            seen.insert(now)
        }
        return now
    }
}
