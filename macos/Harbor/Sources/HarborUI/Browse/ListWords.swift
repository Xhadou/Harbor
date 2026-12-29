import Foundation
import HarborKit

/// What a list's page says over its rows (filter/header.tsx `describe`): of what sort it is, and a line about it.
@MainActor
enum ListWords {
    static func kicker(_ f: TitleFilter) -> String? {
        switch f {
        case .studio: tr("Studio")
        case .network: tr("Network")
        case .country: tr("Country")
        default: nil
        }
    }

    static func line(_ f: TitleFilter, kind: String, name: String) -> String {
        let media = kind == "movie" ? tr("Movies") : tr("Shows")
        return switch f {
        case .year(let y): tr("Everything from {year}, sorted across trending, top rated, and hidden gems.", ["year": String(y)])
        case .runtime(let m): { r in tr("{media} between {lo}-{hi} minutes. Pick a length, not a wall of options.", ["media": media, "lo": r.0, "hi": r.1]) }(TitleFilter.runtimes(m))
        case .studio: tr("{media} produced by {name}, ranked from biggest hits to overlooked gems.", ["media": media, "name": name])
        case .country: tr("{media} from {name}: popular, acclaimed, and hidden alike.", ["media": media, "name": name])
        case .language: tr("Everything originally in {name}: movies and series across every genre, era, and hidden gems.", ["name": name])
        // Films of one are asked for by the company of its name.
        case .network: kind == "movie" ? tr("{media} produced by {name}, ranked from biggest hits to overlooked gems.", ["media": media, "name": name])
            : tr("Series from {name}: current hits, classics, and the deep cuts.", ["name": name])
        case .genre:
            tr("The best {genre} {media}, layered by mood. Browse trending, dive into a director's run, sort by decade, find quiet gems.", ["genre": inside(name), "media": inside(media)])
        }
    }

    /// A word within a sentence: small, save in German, where a noun never is.
    private static func inside(_ w: String) -> String { Words.current.language == "de" ? w : w.lowercased(with: Locale(identifier: Words.current.language)) }

    /// "1,204 titles · 1934–2026"
    static func facts(_ h: BrandHead?) -> String {
        guard let h else { return " " }
        let n = h.count.formatted(.number.locale(Locale(identifier: Words.current.language)))
        let years = h.years.map { $0.lowerBound == $0.upperBound ? String($0.lowerBound) : "\($0.lowerBound)–\($0.upperBound)" }
        return [h.count > 0 ? tr("{n} titles", ["n": n]) : nil, years].compactMap { $0 }.joined(separator: " · ").nilIfBlank ?? " "
    }
}
