import HarborKit
import SwiftUI

/// What couldn't be done of dropping a show, and what was.
struct DropLeft {
    var done: String?
    var wrong: [String]
}

extension AppModel {
    /// A card has faded out where it stood by the time the ones after it move.
    var closesUp: Animation { Motion.pick(.timingCurve(0.4, 0, 0.2, 1, duration: 0.52).delay(0.42), reduce: reduceMotion) }

    /// Nil when all of it was done, else what was and the lines that say what wasn't.
    func drop(_ t: TitleRef, _ standing: TitleStanding) async -> DropLeft? {
        guard let w = presser, let lists = browse?.lists.lists else { return .init(wrong: [tr("Couldn't save. Check your internet connection and try again.")]) }
        var ids = names(t.id)
        for id in [standing.ids.imdb, standing.ids.kitsu.map { "kitsu:\($0)" }, standing.ids.mal.map { "mal:\($0)" }, standing.ids.aniList.map { "anilist:\($0)" }] { if let id, !ids.contains(id) { ids.append(id) } }
        guard await forgetPlace(ids, dropped: true, by: w) != nil else { return .init(wrong: [tr("Couldn't save. Check your internet connection and try again.")]) }
        if isOn(w) {
            withAnimation(closesUp) { home.continueWatching.removeAll { ids.contains($0.title.id) } }
            home.keep(w.profile.syncId)
        }
        let outcomes = await lists.drop(standing)
        let wrong = outcomes.filter { $0.result != .dropped }
        guard !wrong.isEmpty else { return nil }
        let did = outcomes.filter { $0.result == .dropped }.map(\.tracker.label)
        return .init(done: did.isEmpty ? nil : tr("Dropped on: {services}", ["services": did.joined(separator: ", ")]), wrong: wrong.map { o in
            o.result == .failed ? tr("{service} didn't confirm the change.", ["service": o.tracker.label]) : tr("{service} doesn't have this title.", ["service": o.tracker.label])
        })
    }
}
