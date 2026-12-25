import HarborKit
import SwiftUI

/// A collection of the profile's own: its picture, Play, and its titles in their order.
struct CollectionPage: View {
    let id: String
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var width

    private var tall: CGFloat { min(480, width * 1.05) }

    var body: some View {
        if let b = app.browse, let c = b.mine.first(where: { $0.id == id }) { page(c, b) }
        else { Nothing(symbol: "rectangle.stack", title: tr("This collection is no longer here."), action: tr("Back")) { Way.shared.back() }.background(Theme.canvas).transition(.opacity) }
    }

    private func page(_ whole: TitleCollection, _ b: BrowseSession) -> some View {
        // Like search: what a PIN holds is neither listed nor played here.
        let c = whole.open(app.heldPlaces), places = Dictionary(whole.titles.enumerated().map { ($1.id, $0 + 1) }) { a, _ in a }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                head(c, b).padding(.bottom, 4)
                if let d = c.description?.nilIfBlank { StoryPart(words: d) }
                if whole.items.isEmpty { Nothing(symbol: "plus.rectangle.on.rectangle", title: tr("This collection is empty."), action: tr("Add titles")) { app.edit(whole) }.frame(maxWidth: .infinity) }
                else if c.items.isEmpty { Nothing(symbol: "lock", title: tr("Locked by this profile's PIN")).frame(maxWidth: .infinity) }
                ForEach(c.titles) { t in
                    TitleRow(title: t, row: "collection", line: TitleLine.joined([LineWords.of(t), b.isWatched(t) ? tr("Watched") : nil]), number: c.numbered ? places[t.id] : nil) {
                        Divider()
                        Button(tr("Take out of this collection"), systemImage: "minus.circle", role: .destructive) { app.takeOut(t.id, of: whole) }
                    }
                    .padding(.horizontal, Theme.inset)
                }
            }
            .padding(.bottom, 40)
        }
        .artPage(c.name, until: tall - 210)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button(tr("Edit"), systemImage: "pencil") { app.edit(whole) }
                Menu(tr("More"), systemImage: "ellipsis") { CollectionMenu(collection: whole) { Way.shared.back() } }
            }
        }
        .seeksArt(of: c.coverImage == nil && c.bgImage == nil ? c.titles.first : nil)
        .animation(Motion.open, value: c)
    }

    private func head(_ c: TitleCollection, _ b: BrowseSession) -> some View {
        Banner(url: c.bgImage ?? c.coverImage ?? c.titles.first.flatMap { Portraits.shared.wide($0, b) }, or: c.cover, height: tall) {
            VStack(spacing: 10) {
                Text(verbatim: c.name).font(.largeTitle.bold()).foregroundStyle(Theme.ink).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                Text(titleCount(c.titles.count)).font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.72))
                if let next = c.titles.first(where: { !b.isWatched($0) }) ?? c.titles.first {
                    MainButton(tr("Play {name}", ["name": next.name]), symbol: "play.fill") { app.playTitle(next) }.padding(.top, 4)
                }
            }
            .padding(.horizontal, Theme.inset).frame(maxWidth: 520)
        }
    }
}
