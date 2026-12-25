import HarborKit
import SwiftUI

extension TitleCollection.Item {
    init(ref t: TitleRef) { self.init(id: t.id, type: t.type, name: t.name, poster: t.poster) }
}

extension TitleCollection {
    var titles: [TitleRef] { items.compactMap(\.meta).map(TitleRef.init) }
    /// The picture its owner chose, or the first title's.
    var cover: String? { coverImage ?? bgImage ?? titles.lazy.compactMap(\.backdrop).first }
}

/// Why a change to a collection didn't happen, in words.
enum CollectionWords {
    static func why(_ f: MyCollections.Failure) -> String {
        switch f {
        case .unreadable: tr("Your collections couldn't be read, so nothing was changed.")
        case .missing: tr("This collection is no longer here.")
        case .full: tr("It is full. Take something out first.")
        case .invalid: tr("Give it a name first.")
        case .pageFull: tr("This page already has {n} collections as rows.", ["n": CollectionRows.most])
        case .unsaved: tr("Could not save. Try again.")
        }
    }

    static func kind(_ type: String) -> String { type == "movie" ? tr("Movie") : type == "manga" ? tr("Manga") : tr("Series") }

    static func kind(_ k: CollectionSearch.Kind) -> String {
        switch k { case .all: tr("All"); case .movies: tr("Movies"); case .series: tr("Series") }
    }

    static func page(_ p: CollectionRows.Page) -> String {
        switch p { case .home: tr("Home"); case .movies: tr("Movies"); case .shows: tr("Shows"); case .anime: tr("Anime") }
    }
}
