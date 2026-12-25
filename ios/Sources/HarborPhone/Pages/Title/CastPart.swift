import HarborKit
import SwiftUI

/// Who is in it: whole portraits, so no face is cut.
struct CastPart: View {
    let title: TitleModel

    var body: some View {
        if let first = title.people.first {
            if first.number == 0 {
                // Only their names are known.
                VStack(alignment: .leading, spacing: 8) {
                    ShelfHead(title: tr("Cast"))
                    Text(title.people.map(\.name).joined(separator: " · ")).font(.subheadline).foregroundStyle(Theme.inkMuted).padding(.horizontal, Theme.inset)
                }
                .transition(.opacity)
            } else { PeopleShelf(title: tr("Cast"), people: title.people, row: "cast \(title.ref.id)").transition(.opacity) }
        }
        if let all = title.anime?.characters, !all.isEmpty {
            Shelf(tr("Characters · {n}", ["n": all.count]), items: all) { c in Portrait(name: c.name, note: c.role.map { Words.current.text($0) }, photo: c.photo) }.transition(.opacity)
        }
    }
}

/// A row of people, each of whom has a page.
struct PeopleShelf: View {
    let title: String
    let people: [PersonRef]
    /// Whose row it is: somebody may stand in the rows of several open pages.
    let row: String

    var body: some View {
        Shelf(title, items: people) { p in
            let from = "\(row)|\(p.id)"
            Button { Way.shared.open(.person(p), from: from) } label: { Portrait(name: p.name, note: p.note, photo: p.photo, grows: from) }
                .buttonStyle(.sinks).disabled(p.number == 0).accessibilityLabel(TitleLine.joined([p.name, p.note]))
        }
    }
}

struct Portrait: View {
    let name: String
    let note: String?
    let photo: String?
    /// What the person's page grows out of.
    var grows: String?
    @Environment(\.zoom) private var zoom
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .footnote) private var width: CGFloat = 104

    var body: some View {
        let w = min(width, 150)
        VStack(alignment: .leading, spacing: 6) {
            PortraitArt(name: name, photo: photo, width: w).growsPage(grows ?? name, grows == nil ? nil : zoom)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(note?.nilIfBlank ?? " ").font(.caption).foregroundStyle(Theme.inkMuted)
            }
            .lineLimit(type.isAccessibilitySize ? 2 : 1)
        }
        .frame(width: w, alignment: .leading)
    }
}

/// Two by three, as portraits are taken; its top stays where one isn't.
struct PortraitArt: View {
    let name: String
    let photo: String?
    let width: CGFloat

    var body: some View {
        Art(url: photo, side: width * 1.5, keeps: .top)
            .overlay { if photo == nil { Image(systemName: "person.fill").font(.system(size: width * 0.34)).foregroundStyle(Theme.inkSubtle) } }
            .frame(width: width, height: width * 1.5).clipShape(.rect(cornerRadius: Theme.poster))
    }
}
