import HarborKit
import SwiftUI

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

/// A genre's name, which opens the others (header.tsx `GenreSwitcher`).
struct GenreHeading: View {
    let name: String
    let note: String
    let open: (String) -> Void
    @State private var over = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            PanelMenu {
                ForEach(Genres.movie, id: \.name) { g in PanelChoice(GenreNames.shown(g.name), on: g.name == name) { if g.name != name { open(g.name) } } }
            } label: {
                HStack(spacing: 12) {
                    Text(GenreNames.shown(name)).font(.system(size: 34, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold)).foregroundStyle(over ? Theme.ink : Theme.inkMuted)
                        .frame(width: 30, height: 30).background(over ? Theme.fillHover : Theme.fillWell, in: .circle)
                }
                .contentShape(Rectangle())
                .onHover { over = $0 }
                .animation(Motion.quick, value: over)
            }
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityHint(tr("Genre"))
            Text(note).font(Typeface.lead).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 760, alignment: .leading)
        .padding(.horizontal, Theme.pageInset)
        .padding(.top, 76)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Whom a row is about.
struct RowPerson: Equatable {
    let person: PersonRef
    /// "Westerns"
    let what: String
    let open: (CGRect?) -> Void

    /// As one of the row's cards.
    var card: TitleRef { TitleRef(id: "about-\(person.name)", type: "person", name: person.name, poster: person.photo) }
    static func == (a: RowPerson, b: RowPerson) -> Bool { a.person == b.person && a.what == b.what }
}

/// Their portrait, as wide as two posters (spotlight-section.tsx).
struct RowPersonCard: View {
    let person: RowPerson
    let width: CGFloat
    let height: CGFloat
    let lit: Bool
    @Environment(\.cardLook) private var look

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Theme.elevated
            if let photo = person.person.photo {
                CardPicture(photo, width: width, height: width * 1.5, anchor: .face).frame(width: width, height: height, alignment: .top).transition(.opacity)
            }
            LinearGradient(stops: [.init(color: .black.opacity(0.85), location: 0), .init(color: .black.opacity(0.5), location: 0.3), .init(color: .clear, location: 0.72)], startPoint: .bottom, endPoint: .top)
            VStack(alignment: .leading, spacing: 3) {
                Text(person.what).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.72))
                Text(person.person.name).font(.system(size: 22, weight: .bold)).foregroundStyle(.white).minimumScaleFactor(0.7)
            }
            .lineLimit(1)
            .padding(16)
        }
        .frame(width: width, height: height)
        .clipShape(.rect(cornerRadius: look.radius))
        .lift(lit, width: width)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
