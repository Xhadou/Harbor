import HarborKit
import SwiftUI

/// The Letterboxd watchlist, as the address the profile has installed gives it.
struct LetterboxdPage: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        if let b = app.browse { LetterboxdWall(lists: b.lists).id(ObjectIdentifier(b)) } else { WaitingPage() }
    }
}

private struct LetterboxdWall: View {
    let lists: ListsModel

    var body: some View {
        let phase = lists.phase(.letterboxd), films = lists.sites.films.map { TitleRef($0.item) }
        ScrollView {
            switch phase {
            case .loading: TitleWall(id: "letterboxd", items: [], going: true)
            case .failed: Failed(why: .unreachable) { Task { await lists.load(.letterboxd) } }.frame(minHeight: 340)
            case .ready where films.isEmpty:
                Nothing(symbol: "bookmark", title: lists.sites.desk.watchlist == nil ? tr("Your stremboxd.com address has no watchlist.") : tr("Your Letterboxd watchlist is empty.")).frame(minHeight: 340)
            case .ready: TitleWall(id: "letterboxd", items: films).transition(.opacity)
            }
        }
        .background(Theme.canvas).navigationTitle("Letterboxd").navigationBarTitleDisplayMode(.large)
        .animation(Motion.quick, value: phase).animation(Motion.open, value: films.map(\.id))
        .refreshes { await lists.load(.letterboxd) }
        .task { await lists.load(.letterboxd) }
    }
}
