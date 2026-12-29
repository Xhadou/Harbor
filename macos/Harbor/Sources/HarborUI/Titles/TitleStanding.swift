import HarborKit
import SwiftUI

extension TitleModel {
    /// How it stands on the trackers the profile has connected; asked again each time the page is come back to.
    func track(_ model: AppModel) async {
        async let lists: Void = trackLists(model)
        async let sites: Void = trackSites(model)
        _ = await (lists, sites)
    }

    private func trackLists(_ model: AppModel) async {
        guard let m = meta, let b = model.browse, !b.isKid else { return }
        await b.lists.connect()
        let talks = model.flag(isAnime ? "showAnilistComments" : "showTraktComments")
        if !talks { withAnimation(Motion.quick) { talk = nil; threads = nil } }
        guard talks || !b.lists.connected.isEmpty else { return withAnimation(Motion.quick) { standing = nil } }
        if trackedIds == nil { trackedIds = await b.browsing.trackedIds(of: m, facts: extras?.facts) }
        if talks, talk == nil, threads == nil {
            withAnimation(Motion.quick) {
                if isAnime { threads = b.lists.lists.aniListThreads(trackedIds!).map(ThreadsModel.init) } else { talk = b.lists.lists.traktComments(trackedIds!).map(CommentsModel.init) }
            }
        }
        guard !b.lists.connected.isEmpty else { return withAnimation(Motion.quick) { standing = nil } }
        let found = await b.lists.lists.standing(trackedIds!)
        if changing.isEmpty { withAnimation(Motion.quick) { standing = found } }
    }

    /// Shown at once, and put back where the service refuses. `status` nil: off the list.
    func put(_ status: TrackedStatus?, on t: Tracker, _ model: AppModel) {
        guard let lists = model.browse?.lists.lists, let was = standing, let before = was.on[t], changing.insert(t).inserted else { return }
        withAnimation(Motion.quick) { standing?.on[t]?.status = status }
        Task {
            defer { changing.remove(t) }
            do {
                var now = before
                if let status { now = try await lists.put(was, on: t, status) } else {
                    try await lists.takeOff(was, t)
                    now.status = nil; now.entry = 0; now.progress = 0
                }
                withAnimation(Motion.quick) {
                    standing?.on[t] = now
                    if !was.ids.isMovie, now.status != nil { standing?.canDrop = true }
                }
            } catch {
                withAnimation(Motion.quick) { standing?.on[t] = before }
                model.say(tr("Couldn't save the change. Try again."), "exclamationmark.triangle")
            }
        }
    }
}
