import HarborKit
import Observation
import SwiftUI

/// All of one thing: a genre, a country, a studio, or a row of another page in full.
public enum ListPage: Hashable, Sendable {
    /// `kind` is "movie" or "tv".
    case filter(TitleFilter, kind: String)
    case row(Place, key: String, title: String)
    case catalogue(AddonCatalogue, genre: String?)
    /// One of Home's own rows.
    case home(String, title: String)

    static func brand(_ b: Brand) -> ListPage { .filter(b.kind == "tv" ? .network(id: b.number, name: b.name) : .studio(id: b.number, name: b.name), kind: b.kind) }
}

/// A grid's titles as they come, page after page.
@MainActor
@Observable
final class GridModel {
    private(set) var items: [TitleRef] = []
    private(set) var loading = false
    private(set) var done = false
    private(set) var failure: BrowseFailure?
    @ObservationIgnored private let grid: TitleGrid
    @ObservationIgnored private var task: Task<Void, Never>?

    init(_ grid: TitleGrid) { self.grid = grid }

    /// `more`, back when it is there.
    func next() async {
        more()
        while let task { await task.value }
    }

    func more() {
        guard task == nil, !done else { return }
        loading = true
        task = Task { [weak self, grid] in
            let shown = await grid.more()
            guard let self else { return }
            let had = items.count
            if shown.items.count > had { items += shown.items.dropFirst(had).map(TitleRef.init) }
            done = shown.done
            failure = shown.failure
            loading = false
            task = nil
            // A page can hold nothing new; the reader waits for one that does.
            if !shown.done, shown.failure == nil, items.count == had { more() }
        }
    }
}

/// How many cards the grid has side by side, for the arrow keys. Not observed: nothing is drawn from it.
final class GridShape {
    var columns = 1
    /// Names beside each other in a page's list.
    var lists = 1
}

/// The names of the ways to sort, which HarborKit gives in English.
enum SortNames {
    static func shown(_ s: String) -> String { Words.current.text(s) }
    static let keys = [
        trKey("Popular"), trKey("Top rated"), trKey("Newest"), trKey("Oldest"), trKey("Recent"), trKey("A-Z"), trKey("Year"), trKey("Popularity"), trKey("Rating"),
    ]
}
