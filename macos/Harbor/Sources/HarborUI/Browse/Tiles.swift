import HarborKit
import Observation
import SwiftUI

/// The tiles Discover browses by: genres, languages, countries, studios and networks, in the
/// released app's order.
enum TileList {
    struct Tile: Identifiable, Equatable {
        var id: String
        var name: String
        var note: String?
        var hue: Double
        var filter: TitleFilter
        var kind: String
    }

    static var genres: [Tile] {
        let hues: [String: Double] = [
            "Action": 0.02, "Adventure": 0.36, "Animation": 0.52, "Comedy": 0.11, "Crime": 0.07, "Documentary": 0.40, "Drama": 0.61, "Family": 0.20,
            "Fantasy": 0.83, "History": 0.10, "Horror": 0.99, "Music": 0.86, "Mystery": 0.15, "Romance": 0.95, "Sci-Fi": 0.72, "Thriller": 0.56, "War": 0.09, "Western": 0.06,
        ]
        return Genres.movie.map { Tile(id: $0.name, name: GenreNames.shown($0.name), hue: hues[$0.name] ?? 0.6, filter: .genre(id: $0.id, name: $0.name), kind: "movie") }
    }

    static var languages: [Tile] {
        let list: [(String, String, String, Double)] = [
            ("ko", "Korean", "한국어", 0.03), ("ja", "Japanese", "日本語", 0.95), ("es", "Spanish", "Español", 0.12), ("fr", "French", "Français", 0.66),
            ("zh", "Chinese", "中文", 0.0), ("hi", "Hindi", "हिन्दी", 0.82), ("de", "German", "Deutsch", 0.08), ("it", "Italian", "Italiano", 0.36),
            ("pt", "Portuguese", "Português", 0.32), ("tr", "Turkish", "Türkçe", 0.5), ("sv", "Swedish", "Svenska", 0.58), ("da", "Danish", "Dansk", 0.98),
            ("no", "Norwegian", "Norsk", 0.62), ("ru", "Russian", "Русский", 0.92), ("pl", "Polish", "Polski", 0.45), ("th", "Thai", "ไทย", 0.86),
            ("nl", "Dutch", "Nederlands", 0.18), ("ar", "Arabic", "العربية", 0.42),
        ]
        let locale = Locale(identifier: Words.current.language)
        return list.map { iso, name, own, hue in
            let shown = locale.localizedString(forLanguageCode: iso).map { $0.prefix(1).uppercased(with: locale) + $0.dropFirst() } ?? name
            return Tile(id: "lang-\(iso)", name: shown, note: own, hue: hue, filter: .language(iso: iso, name: name), kind: "tv")
        }
    }

    static var countries: [Tile] {
        let list: [(String, String)] = [
            ("JP", "Japan"), ("KR", "South Korea"), ("EG", "Egypt"), ("IN", "India"), ("FR", "France"), ("RU", "Russia"), ("TR", "Turkey"), ("IT", "Italy"),
            ("IR", "Iran"), ("MX", "Mexico"), ("BR", "Brazil"), ("ES", "Spain"), ("HK", "Hong Kong"), ("DE", "Germany"), ("SE", "Sweden"), ("NG", "Nigeria"),
            ("AR", "Argentina"), ("DK", "Denmark"), ("PL", "Poland"), ("TH", "Thailand"),
        ]
        return list.enumerated().map { i, c in
            Tile(id: "country-\(c.0)", name: countryName(c.0, c.1), hue: Double((i * 7) % 20) / 20, filter: .country(iso: c.0, name: c.1), kind: "movie")
        }
    }

    static let studios: [Tile] = [
        (174, "Warner Bros."), (33, "Universal Pictures"), (2, "Walt Disney Pictures"), (3, "Pixar"), (420, "Marvel Studios"), (4, "Paramount Pictures"), (5, "Columbia Pictures"),
        (41077, "A24"), (10342, "Studio Ghibli"), (25, "20th Century Studios"), (521, "DreamWorks Animation"), (923, "Legendary Pictures"), (12, "New Line Cinema"),
        (127_928, "Searchlight Pictures"), (10146, "Focus Features"), (3172, "Blumhouse"), (1632, "Lionsgate"), (43, "Fox Searchlight"),
    ].enumerated().map { i, s in Tile(id: "studio-\(s.0)", name: s.1, hue: Double((i * 5) % 18) / 18, filter: .studio(id: s.0, name: s.1), kind: "movie") }

    static let networks: [Tile] = [
        (49, "HBO"), (213, "Netflix"), (2552, "Apple TV+"), (2739, "Disney+"), (1024, "Prime Video"), (453, "Hulu"), (174, "AMC"), (88, "FX"), (4, "BBC One"),
        (67, "Showtime"), (6, "NBC"), (2, "ABC"), (16, "CBS"), (19, "FOX"), (3353, "Peacock"), (4330, "Paramount+"), (71, "The CW"), (26, "Channel 4"),
    ].enumerated().map { i, s in Tile(id: "network-\(s.0)", name: s.1, hue: Double((i * 7 + 3) % 18) / 18, filter: .network(id: s.0, name: s.1), kind: "tv") }

    static func countryName(_ iso: String, _ fallback: String) -> String {
        Locale(identifier: Words.current.language).localizedString(forRegionCode: iso) ?? fallback
    }
}

/// A picture for each tile, from a title it leads to; no two tiles share one.
@MainActor
@Observable
final class TileArt {
    private var found: [String: String] = [:]
    @ObservationIgnored private var asked: Set<String> = []
    @ObservationIgnored private var taken: Set<String> = []
    @ObservationIgnored private let browsing: Browsing

    init(_ browsing: Browsing) { self.browsing = browsing }

    func known(_ id: String) -> String? { found[id] }

    func ask(_ tile: TileList.Tile) async {
        guard asked.insert(tile.id).inserted else { return }
        let shown = await browsing.grid(by: tile.filter, kind: tile.kind).more()
        if shown.failure != nil || Task.isCancelled { asked.remove(tile.id); return }
        guard let pick = shown.items.first(where: { $0.background != nil && !taken.contains($0.id) }) ?? shown.items.first(where: { $0.background != nil }) else { return }
        taken.insert(pick.id)
        found[tile.id] = pick.background
    }
}

struct ArtTile: View {
    let tile: TileList.Tile
    let art: TileArt
    let width: CGFloat
    let lit: Bool

    var body: some View {
        TileCard(name: tile.name, note: tile.note, art: art.known(tile.id), hue: tile.hue, width: width, lit: lit)
            .task { await art.ask(tile) }
    }
}
