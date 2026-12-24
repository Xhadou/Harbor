import HarborKit
import SwiftUI

struct HomePage: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var width
    @State private var height: CGFloat = 860

    var body: some View {
        let hero = app.shownHero, poster = CardSize.poster(width)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.rows) {
                if !hero.isEmpty { HeroPager(titles: hero, height: max(480, height * 0.68), live: Way.shared.tab == .home && (Way.shared.steps[.home] ?? []).isEmpty && !app.covered && app.pages.isEmpty) }
                if app.homeArrangement.shows(.again) {
                    let items = app.continueWatching(.titles)
                    if !items.isEmpty { Shelf(tr("Continue Watching"), items: items) { ContinueCard(item: $0, width: CardSize.wide(width)) } }
                }
                ForEach(app.home.rows) { r in
                    if r.ranked == true {
                        Shelf(r.title, items: r.items.enumerated().map { Placed(n: $0 + 1, title: $1) }, gap: 4) { RankedCard(title: $0.title, place: $0.n, row: r.id, width: poster) }
                    } else { Shelf(r.title, note: r.addon, items: r.items) { PosterCard(title: $0, row: r.id, width: poster) } }
                }
                if app.homeLoading, app.home.rows.isEmpty { ForEach(0..<3, id: \.self) { _ in ShelfWaiting(title: nil, card: CGSize(width: poster, height: poster * 1.5)) } }
            }
            .padding(.bottom, 40)
        }
        .ignoresSafeArea(edges: hero.isEmpty ? [] : .top).scrollIndicators(.hidden).background(Theme.canvas)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .refreshable { app.refreshHome() }
        .onGeometryChange(for: CGFloat.self) { $0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom } action: { height = $0 }
        .task(id: app.continueWatching(.titles).map(\.videoId)) { await app.extras.continued.learn(app.continueWatching(.titles)) }
    }

    private struct Placed: Identifiable { let n: Int; let title: TitleRef; var id: String { title.id } }
}
