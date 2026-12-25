import Foundation

/// A studio's, a network's or a country's own look at the top of its page
/// (brand-hero.tsx, tmdb-companies.ts `tmdbCompanyArt`).
public struct BrandHead: Hashable, Sendable {
    public var logo: String?
    /// From the best known of its titles that has one.
    public var backdrop: String?
    /// That title's number at TMDB.
    public var pictured: Int?
    public var count = 0
    /// The years of its best known titles, the first and the last.
    public var years: ClosedRange<Int>?

    init(images: JSON.Object?, top: JSON.Object?) {
        logo = (images?.array("logos") ?? []).lazy.compactMap { $0["file_path"]?.content }.first.map { tmdbImage($0, "w500") }
        let titles = (top?.array("results") ?? []).compactMap(\.object)
        let best = titles.first { $0.bool("adult") != true && $0.content("backdrop_path") != nil }
        backdrop = best?.content("backdrop_path").map { tmdbImage($0, "w1280") }
        pictured = best?.int("id")
        count = top?.int("total_results") ?? 0
        let when = titles.compactMap { ($0.content("release_date") ?? $0.content("first_air_date"))?.take(4).toInt }.filter { $0 > 1880 }
        if let a = when.min(), let b = when.max() { years = a...b }
    }

    public var isEmpty: Bool { logo == nil && backdrop == nil && count == 0 }
}

extension Browsing {
    public func head(of f: TitleFilter, kind: String) async -> BrandHead? {
        guard !viewer.isKid, f.hasFacts, tmdb.hasKey else { return nil }
        let pictures: String?, votes: String
        switch f {
        case .studio(let id, _): pictures = "company/\(id)/images"; votes = "50"
        case .network(let id, _): pictures = "network/\(id)/images"; votes = "50"
        default: pictures = nil; votes = "10"
        }
        async let images = pictures == nil ? nil : try? await tmdb.get(pictures!)
        async let top = try? await tmdb.get("discover/\(kind)", f.params(kind).merging(["sort_by": "popularity.desc", "vote_count.gte": votes]) { $1 })
        let head = await BrandHead(images: images, top: top)
        return head.isEmpty ? nil : head
    }

    /// The films of a network. TMDB keeps networks for shows alone and would answer with everyone's
    /// films, so they are those of the company with the network's name; nil where there is none, or
    /// it made no film.
    public func films(of network: String) async -> TitleFilter? {
        guard !viewer.isKid, tmdb.hasKey else { return nil }
        let want = network.trimmed.lowercased()
        let found = ((try? await tmdb.get("search/company", ["query": network]))?.array("results") ?? []).compactMap(\.object)
            .filter { $0.content("name")?.trimmed.lowercased() == want }
        guard let o = found.first(where: { $0.content("logo_path") != nil }) ?? found.first, let id = o.int("id") else { return nil }
        let studio = TitleFilter.studio(id: id, name: network)
        return await head(of: studio, kind: "movie").map(\.count) ?? 0 > 0 ? studio : nil
    }
}

/// The search over a studio's or a country's whole list (brand-browse.tsx): by name, among what has come of it.
public enum BrandSearch {
    public static func narrowed<T>(_ all: [T], _ text: String, name: (T) -> String) -> [T] {
        let q = text.trimmed.lowercased()
        return q.isEmpty ? all : all.filter { name($0).lowercased().contains(q) }
    }

    /// Whether to go on reading: until a page of them is found, and not for ever.
    public static func goesOn(_ text: String, found: Int, read: Int) -> Bool { !text.isBlank && found < 24 && read < 2_000 }
}
