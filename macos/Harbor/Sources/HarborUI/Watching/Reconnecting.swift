import HarborKit
import SwiftUI

extension AppModel {
    /// Harbor is in front again, or the connection is back.
    func cameBack() async {
        guard let p = active, phase == .main else { return }
        watching.send()
        if !homeLoading, home.isEmpty || home.rows.isEmpty && !p.kid { if watching.online { refreshHome() }; return }
        // The account's own documents, as often as the released app asks for them.
        if harbor.signedIn, privateWatching ? nowMs() - accountRead > 60_000 : nowMs() - accountRead > 5 * 60_000 { try? await pullAccount() }
        // Home on its way read the library before Harbor came to the front.
        while homeFills, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
        guard !Task.isCancelled, active?.syncId == p.syncId, phase == .main else { return }
        await readLibraryAgain(beside: true)
        rowsAgain()
    }

    func cameOnline() { if let whenOnline { whenOnline() } else { Task { await cameBack() } } }

    /// The library as Stremio has it now; the page moves only where something changed. `beside`: also while what follows
    /// Home's own loading goes on.
    func readLibraryAgain(beside: Bool = false) async {
        guard let p = active, libraryIsOurs, playback == nil, !(beside ? homeFills : homeLoading) else { return }
        let key = activeKey, before = library, places = watching.places
        await progressSaved()
        guard active?.syncId == p.syncId else { return }
        if let key {
            var read: [LibItem], told: Int
            // What was changed here while the answer was on its way isn't in it.
            repeat {
                told = tellings
                await progressSaved()
                guard let now = try? await stremio.library(key), active?.syncId == p.syncId, activeKey == key, playback == nil else { return }
                read = now
            } while told != tellings
            takeLibrary(read, p)
        } else {
            let read = await vault.titles(p.syncId).map(\.item)
            // Another profile may be on by now: nothing of this one's is for it.
            guard active?.syncId == p.syncId, activeKey == nil else { return }
            takeLibrary(read, p)
        }
        await readMarks(p)
        await watching.read()
        guard active?.syncId == p.syncId, library != before || watching.places != places || privateWatching else { return }
        await showWatched(p)
    }

    /// What the library and the places say now, on Home; as far as that may change (`keepsStill`).
    func showWatched(_ p: Profile) async {
        guard active?.syncId == p.syncId, libraryIsOurs else { return }
        let items = await gatherContinue(p)
        guard active?.syncId == p.syncId, libraryIsOurs, playback == nil else { return }
        var next = home
        next.continueWatching = p.kid ? items : browse?.named(items) ?? items
        if !p.kid, !libraryUnread { next.saved = savedTitles() }
        let still = keepsStill?(next.continueWatching.isEmpty != home.continueWatching.isEmpty) ?? .free
        owesHome = still != .free
        if still == .all { return }
        if still == .inPlace { next.continueWatching = ContinueItem.inPlace(home.continueWatching, next.continueWatching, left: leftNow); next.saved = home.saved }
        guard next != home else { return }
        withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { home = next }
        next.keep(p.syncId)
    }

    /// A film finished on the TV starts over, though its card still stands here.
    private func leftNow(_ i: ContinueItem) -> Int {
        guard let at = watching.left(names(i.title.id), i.title.isMovie ? nil : seasonEpisode(i.title.id, i.videoId)), !positionFinished(timeOffset: at.ms, duration: at.duration, point: point(i.title.id)) else { return 0 }
        return at.ms
    }

    func savedTitles() -> [TitleRef] {
        var seen = Set<String>()
        return library.filter { seen.insert($0.id).inserted }.filter { !$0.removed && !$0.temp }.sorted { $0.mtimeMs > $1.mtimeMs }.map(TitleRef.init)
    }
}
