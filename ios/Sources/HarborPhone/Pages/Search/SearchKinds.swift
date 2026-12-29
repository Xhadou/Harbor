import HarborKit
import SwiftUI

/// A tile's two colours: a deep one the shadows run into, and a light one.
struct Tones: Hashable {
    let deep: UInt32, light: UInt32
    init(_ deep: UInt32, _ light: UInt32) { self.deep = deep; self.light = light }

    /// Too much the same to stand side by side.
    func isLike(_ other: Tones) -> Bool {
        [16, 8, 0].map { (s: UInt32) -> Int in let d = Int((deep >> s) & 0xFF) - Int((other.deep >> s) & 0xFF); return d * d }.reduce(0, +) <= 70 * 70
    }
}

/// A kind of title to browse by before anything is typed.
struct SearchKind: Identifiable, Hashable {
    /// Where it leads.
    enum Goes: Hashable { case list(ListPage), place(Place), kind(KindList) }
    let id: String
    let name: String
    let tones: Tones
    /// What its picture is of; nil for a shelf of a child's, which has titles there.
    var shows: TitleKind?
    var goes: Goes
    /// Its picture is of a film, or, where films are held, of a show.
    var of = "movie"

    /// It without what is held; nil where that leaves nothing to see.
    @MainActor func open(_ held: Set<Place>) -> SearchKind? {
        let left = switch goes {
        case .list(.filter(let f, _)): held.leaves(f.kinds)
        case .kind(let l): l.kinds(held)
        // A place's own row; the only one here is films in black and white.
        case .list, .place: held.leaves(["movie"])
        }
        guard let first = left.first else { return nil }
        var k = self
        k.of = first
        if case .list(.filter(let f, _)) = goes { k.goes = .list(.filter(f, kind: first)) }
        return k
    }
}

extension TitleFilter {
    /// Whether there are films of it, shows, or both.
    var kinds: [String] {
        switch self {
        case .genre(_, let name): [Genres.movieId(name) != nil ? "movie" : nil, Genres.tvId(name) != nil ? "tv" : nil].compactMap { $0 }
        case .runtime: ["movie"]
        case .network: ["tv"]
        case .studio, .year, .country, .language: ["movie", "tv"]
        }
    }
}

/// A list no other page has: the best known of a cinema or of ten years.
enum KindList: Hashable {
    case bollywood, regionalIndian, decade(Int), awards

    @MainActor var name: String {
        switch self {
        case .bollywood: tr("Bollywood")
        case .regionalIndian: tr("Regional Indian")
        case .decade(1970): tr("From the 70s")
        case .decade(1980): tr("From the 80s")
        case .decade(1990): tr("From the 90s")
        case .decade(2000): tr("From the 2000s")
        case .decade(2010): tr("From the 2010s")
        case .decade(let y): decadeShown(y)
        case .awards: tr("Award Winning")
        }
    }

    /// Tamil, Telugu, Malayalam, Kannada, Bengali, Marathi, Punjabi, Gujarati.
    static let regional = "ta|te|ml|kn|bn|mr|pa|gu"

    var filter: TitleFilter? {
        switch self {
        case .bollywood: .language(iso: "hi", name: "Hindi")
        case .regionalIndian: .language(iso: Self.regional, name: "Regional Indian")
        case .decade, .awards: nil
        }
    }

    /// A cinema's list is of films, or of its shows where films are held.
    func kinds(_ held: Set<Place>) -> [String] {
        let left = held.leaves(["movie", "tv"])
        return filter == nil ? left : Array(left.prefix(1))
    }
}

/// The tiles under the field. Each kind keeps its colours, chosen so that no tile stands beside one like it.
@MainActor
enum SearchKinds {
    /// `held`: what a PIN holds, of which no tile shows or leads to anything. `shelves`: a child's own, which are its only kinds. Without a TMDB key what
    /// Cinemeta, MyAnimeList and the app itself have stays.
    static func offered(_ places: Set<Place>, held: Set<Place>, kid: Bool, key: Bool, shelves: [FeedModel.Row]) -> [SearchKind] {
        if kid { return apart(shelves.map(shelf)) }
        var out = all.filter { k in
            if k.id == "Animation" { return places.contains(.anime) }
            return key || !keyed(k)
        }.compactMap { $0.open(held) }
        if places.contains(.anime) { out.insert(SearchKind(id: "anime", name: tr("Anime"), tones: Tones(0x8A6A12, 0xF3E3B0), shows: .anime, goes: .place(.anime)), at: min(12, out.count)) }
        // Its lists don't follow what is held.
        if !key, places.contains(.catalogs), held.isDisjoint(with: [.movies, .shows, .anime]) { out.append(SearchKind(id: "catalogs", name: tr("nav.catalogs"), tones: Tones(0x1268C8, 0xBFE3FF), goes: .place(.catalogs))) }
        return apart(out)
    }

    /// In their order, but that no tile is like the one beside or above it, three or four in a row: where some are left
    /// out, the next that isn't comes first.
    static func apart(_ kinds: [SearchKind]) -> [SearchKind] {
        var steps = 0
        func go(_ out: [SearchKind], _ rest: [SearchKind]) -> [SearchKind]? {
            steps += 1
            guard !rest.isEmpty, steps < 2000 else { return rest.isEmpty ? out : nil }
            let n = out.count, beside = [n % 12 == 0 ? -1 : n - 1, n - 3, n - 4].filter { $0 >= 0 }.map { out[$0].tones }
            for (i, k) in rest.enumerated() where !beside.contains(where: k.tones.isLike) {
                var left = rest
                left.remove(at: i)
                if let all = go(out + [k], left) { return all }
            }
            return nil
        }
        return go([], kinds) ?? kinds
    }

    /// What only TMDB can list.
    private static func keyed(_ k: SearchKind) -> Bool {
        switch k.goes {
        case .kind(.awards): false
        case .kind: true
        case .list(.filter(.genre(_, let name), _)): name == "Music"
        case .list(.filter): true
        default: false
        }
    }

    private static func genre(_ name: String, _ deep: UInt32, _ light: UInt32) -> SearchKind {
        SearchKind(id: name, name: GenreNames.shown(name), tones: Tones(deep, light), shows: .genre(name), goes: .list(.filter(.genre(id: Genres.movieId(name) ?? 0, name: name), kind: "movie")))
    }

    /// Its page is called by the language, and so is the tile.
    private static func language(_ iso: String, _ english: String, _ deep: UInt32, _ light: UInt32) -> SearchKind {
        SearchKind(id: "lang-\(iso)", name: TileList.languages.first { $0.id == "lang-\(iso)" }?.name ?? english, tones: Tones(deep, light), shows: .languages(iso), goes: .list(.filter(.language(iso: iso, name: english), kind: "movie")))
    }

    private static func own(_ id: String, _ list: KindList, _ shows: TitleKind?, _ deep: UInt32, _ light: UInt32) -> SearchKind {
        SearchKind(id: id, name: list.name, tones: Tones(deep, light), shows: shows, goes: .kind(list))
    }

    private static var all: [SearchKind] {
        [
            own("bollywood", .bollywood, .languages("hi"), 0x5B2BE0, 0xFFC07A), own("regional", .regionalIndian, .languages(KindList.regional), 0xB8860B, 0xFFF0A8), genre("Action", 0xE0430F, 0xF2E2A0),
            genre("Adventure", 0x7FA80A, 0xF0EE96), genre("Comedy", 0x1FA85C, 0x66EBFA), genre("Drama", 0x1268C8, 0xD8D3CB),
            genre("Horror", 0xA8101F, 0xFFC27A), genre("Romance", 0xC2456E, 0xF7C3CF), genre("Family", 0xE08A00, 0xFFF3B0),
            genre("Sci-Fi", 0x4A2FD8, 0x7FE3FF), genre("Thriller", 0xF26B1D, 0xFFE45C), genre("Crime", 0x6B4E9E, 0xEBD9C0),
            language("ko", "Korean", 0x0F7A5A, 0xD9E8B0), genre("Fantasy", 0xA922C9, 0xF5B8FF),
            genre("Mystery", 0x0B6E80, 0xC7F0DC), genre("Documentary", 0xD0700C, 0xFFD27A), genre("Animation", 0xE0218A, 0xFFD9A0),
            own("awards", .awards, nil, 0x1552E0, 0xFFB3C7), genre("History", 0xB4246E, 0xFFB638), genre("War", 0x5C7A2E, 0xE3E0B4),
            genre("Music", 0x8C2BD9, 0xFF8FD0), genre("Western", 0xC4561A, 0xFFD08A), language("fr", "French", 0x2352C9, 0xFF9E9E),
            own("2010s", .decade(2010), .decade(2010), 0x12A38F, 0xD2FFC9), own("2000s", .decade(2000), .decade(2000), 0xC41E7F, 0xFFC98F), own("90s", .decade(1990), .decade(1990), 0x4FAE12, 0xFFF27A),
            own("80s", .decade(1980), .decade(1980), 0x6A1FE0, 0xFF7AC8), own("70s", .decade(1970), .decade(1970), 0xB85C14, 0xFFD98A),
            SearchKind(id: "black-and-white", name: tr("In Black and White"), tones: Tones(0x5E5E5E, 0xFFFFFF), shows: .blackAndWhite, goes: .list(.row(.movies, key: "black-and-white", title: tr("In Black and White")))),
        ]
    }

    /// By the shelf's own name in the list, so one that is missing today changes no other's colours.
    private static let kids: [String: Tones] = [
        "kids-trending-for-kids": Tones(0xF2551D, 0xFFE45C), "kids-animated-movies": Tones(0x0E8FD8, 0xFFF0A0), "kids-family-movies": Tones(0xD42A7C, 0xFFD27A), "kids-g-and-pg-picks": Tones(0xD42A7C, 0xFFD27A),
        "kids-kids-tv": Tones(0x4FAE12, 0xFFF27A), "kids-family-tv-nights": Tones(0x6A3BE0, 0xFFB3E0), "kids-adventures": Tones(0xE08A00, 0xFFF3B0), "kids-sing-along-and-musicals": Tones(0x0FA39A, 0xD8FFB0),
        "cinemeta-animation": Tones(0x0E8FD8, 0xFFF0A0), "cinemeta-family": Tones(0xD42A7C, 0xFFD27A),
    ]

    private static func shelf(_ r: FeedModel.Row) -> SearchKind {
        SearchKind(id: r.key, name: r.title, tones: kids[r.key] ?? Tones(0x1268C8, 0xBFE3FF), goes: .list(.row(.kids, key: r.key, title: r.title)))
    }
}
