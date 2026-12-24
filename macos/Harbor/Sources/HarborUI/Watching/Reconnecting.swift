import HarborKit
import SwiftUI

extension AppModel {
    /// Harbor is in front again, or the connection is back.
    func cameBack() async {
        guard let p = active, phase == .main else { return }
        watching.send()
        if home.isEmpty || home.rows.isEmpty && !p.kid {
            if !homeLoading, watching.online { refreshHome() }
            return
        }
        // The account's own documents, as often as the released app asks for them.
        if harbor.signedIn, privateWatching ? nowMs() - accountRead > 60_000 : nowMs() - accountRead > 5 * 60_000 { try? await pullAccount() }
        await readLibraryAgain()
    }

    func cameOnline() { Task { await cameBack() } }

    /// The library as Stremio has it now; the page moves only where something changed.
    func readLibraryAgain() async {
        guard let p = active, playback == nil, !homeLoading else { return }
        let key = activeKey, before = library, places = watching.places
        await progressSaved()
        if let key {
            guard let read = try? await stremio.library(key), active?.syncId == p.syncId, activeKey == key, playback == nil else { return }
            takeLibrary(read, p)
        } else {
            takeLibrary(await vault.titles(p.syncId).map(\.item), p)
        }
        await readMarks(p)
        await watching.read()
        guard library != before || watching.places != places || privateWatching else { return }
        let items = await gatherContinue(p)
        guard active?.syncId == p.syncId, playback == nil else { return }
        var next = home
        next.continueWatching = p.kid ? items : browse?.named(items) ?? items
        if !p.kid { next.saved = savedTitles() }
        guard next != home else { return }
        withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { home = next }
        next.keep(p.syncId)
    }

    func savedTitles() -> [TitleRef] {
        var seen = Set<String>()
        return library.filter { seen.insert($0.id).inserted }.filter { !$0.removed && !$0.temp }.sorted { $0.mtimeMs > $1.mtimeMs }.map(TitleRef.init)
    }
}
