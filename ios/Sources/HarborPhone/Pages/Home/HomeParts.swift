import HarborKit
import SwiftUI

/// What stands on Home, from the top down. The model has the rows in the profile's order already, without the
/// hidden and the empty ones; what isn't a row of titles finds its place among them here.
enum HomePart: Hashable, Identifiable {
    case hero, again, episodes, series
    case row(ShelfRow), folders(ShelfRow)

    var id: String {
        switch self {
        case .hero: "hero"
        case .again: "again"
        case .episodes: "episodes"
        case .series: "series"
        case .row(let r), .folders(let r): r.id
        }
    }

    /// The row that has "See all" under it: the first of titles that is neither numbered nor about what was watched.
    static func seeAllAfter(_ parts: [HomePart]) -> String? {
        parts.lazy.compactMap { if case .row(let r) = $0, r.ranked != true, r.id != Because.key { r.id } else { nil } }.first
    }
}

extension AppModel {
    var homeParts: [HomePart] {
        let look = homeArrangement
        // What was kept for the launch may still have them.
        let rows = home.rows.filter { !System.notOnHome.contains($0.id) }
        let again: [HomePart] = (look.shows(.again) && !continueWatching(.titles).isEmpty ? [.again] : []) + (look.shows(.newEpisodes) && !newEpisodes.isEmpty ? [.episodes] : [])
        let hero: [HomePart] = shownHero.isEmpty ? [] : [.hero]
        // Groups are for watching together, which the phone hasn't yet.
        var list = rows.filter { !$0.isGroups && !$0.items.isEmpty }
            .compactMap { r in r.id == Because.key ? BecauseRow.shown(r, self).map(HomePart.row) : r.isFolders ? .folders(r) : .row(r) }
        if curatesHome, look.shows(.collections), let b = browse, b.hasKey, !b.isKid, !b.sagas.front.isEmpty {
            let after = rows.prefix(seriesPlace).filter { !$0.isGroups && !$0.items.isEmpty }.count
            list.insert(.series, at: min(after, list.count))
        }
        return (continueLeads ? again + hero : hero + again) + Because.place(list, look: look)
    }
}

/// Names of Home's own rows as pages of their own.
enum OwnList {
    static let episodes = "new-episodes", services = "services"

    /// Continue Watching, of the kind the row it is opened from has.
    static func again(_ kind: ContinueKind) -> String { "continue-\(kind)" }
    static func again(_ key: String) -> ContinueKind? { [.all, .titles, .anime, .shows].first { again($0) == key } }
}
