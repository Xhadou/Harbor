import HarborKit
import SwiftUI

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
