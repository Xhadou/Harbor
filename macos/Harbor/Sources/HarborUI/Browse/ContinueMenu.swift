import HarborKit
import SwiftUI

extension AppModel {
    /// A card has faded out where it stood by the time the ones after it move.
    var closesUp: Animation { Motion.pick(.timingCurve(0.4, 0, 0.2, 1, duration: 0.52).delay(0.42), reduce: reduceMotion) }

    /// The page of what was left part-way, at its episode.
    func openContinued(_ item: ContinueItem, from: PageOrigin? = nil) {
        if !item.title.isMovie { asked = (item.title.id, item.videoId) }
        open(item.title, from: from)
    }

    /// The list of sources, nothing starting by itself; what is at home already is offered first.
    func chooseSource(_ item: ContinueItem) {
        guard mayPlay(item) else { return }
        let r = SourcesRequest(title: item.title, videoId: item.videoId, startMs: flag("resumePlayback") && item.offsetMs > 5_000 ? item.offsetMs : nil)
        let who = active?.syncId
        Task {
            let held = extras.party.joined ? [] : await held(r), online: @MainActor () -> Void = { [self] in showSources(r) }
            guard isStillIn(who) else { return }
            if held.isEmpty { online() } else { chooseCopy(of: r, held, online: online) }
        }
    }

    /// Off Continue Watching at once; back again where it couldn't be saved.
    func removeFromContinue(_ item: ContinueItem) {
        guard let p = active, let at = home.continueWatching.firstIndex(where: { $0.id == item.id }) else { return }
        withAnimation(closesUp) { _ = home.continueWatching.remove(at: at) }
        home.keep(p.syncId)
        forgetAtTrackers(item)
        Task {
            let done = await forgetPlace(names(item.title.id), videoId: item.videoId)
            guard active?.syncId == p.syncId else { return }
            if done == false { say(tr("Removed on this device. Stremio synchronization is pending."), "clock.arrow.circlepath") }
            guard done == nil else { return }
            if !home.continueWatching.contains(where: { $0.id == item.id }) {
                withAnimation(reads) { home.continueWatching.insert(item, at: min(at, home.continueWatching.count)) }
                home.keep(p.syncId)
            }
            say(tr("Couldn't save. Check your internet connection and try again."), "exclamationmark.triangle")
        }
    }

    /// Finds out whether a tracker has the show, for its card's menu; nothing is asked while none is connected.
    func askDroppable(_ t: TitleRef) {
        guard let b = browse, !b.isKid, !t.isMovie, b.menuAsks("drop \(t.id)") else { return }
        Task {
            await b.lists.connect()
            guard !b.lists.connected.isEmpty, let m = try? await meta(t) else { return }
            let s = await b.lists.lists.standing(await b.browsing.trackedIds(of: m, facts: nil)), now = s.canDrop ? s : nil
            if b.droppable[t.id] != now { b.droppable[t.id] = now }
        }
    }
}
