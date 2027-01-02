import HarborKit
import Observation
import SwiftUI

/// PublicMetaDB as the profile that is in is connected to it, and Letterboxd by the address it has installed.
@MainActor
@Observable
final class SiteDesk {
    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored let publicMeta: PublicMetaDb
    @ObservationIgnored let letterboxd: Letterboxd
    private(set) var publicMetaState = Connection(own: true, connected: false, name: nil)
    @ObservationIgnored private var caughtUp: Set<String> = []

    init(app: AppModel) {
        self.app = app
        publicMeta = PublicMetaDb(trackers: app.trackers, http: app.outside, store: FileStore("pmdb"), oneSeason: { [weak app] show in await app?.browse?.browsing.inOneSeason(show) })
        letterboxd = Letterboxd(trackers: app.trackers, http: app.outside)
    }

    var choice: LetterboxdChoice { LetterboxdChoice(app.settings) }

    /// The Stremboxd addon as the profile has it, also where it is switched off on this device.
    var stremboxd: JSON.Object? { app.extras.addons.own(Letterboxd.addon) }

    /// The same as Home asks it: one that is switched off isn't there. Nothing of Letterboxd's is rated for a child.
    private var films: Addon? { app.active?.kid == false ? app.addons.first { $0.id == Letterboxd.addon } : nil }
    var letterboxdOn: Bool { films != nil }
    /// The list of it that is the watchlist, where the address shows one.
    var watchlist: Catalog? { films.flatMap(Letterboxd.watchlist) }

    /// Letterboxd was in use here, by a name or a sign-in, and has no address yet.
    var setUpAgain: Bool { choice.enabled && stremboxd == nil && !letterboxdOn }

    var tellsPlaces: Bool { publicMetaState.connected && app.setting("publicmetadbScrobbleEnabled")?.bool != false }

    func read(_ p: Profile) async {
        let a = await publicMeta.session(p.syncId)
        let one = Connection(own: await app.trackers.source(p.syncId, PublicMetaDb.key) == "own", connected: a != nil, name: a?.username)
        guard app.active?.syncId == p.syncId else { return }
        withAnimation(Motion.quick) { if publicMetaState != one { publicMetaState = one } }
        // What couldn't be sent when it was watched goes out once a launch.
        if a != nil, caughtUp.insert(p.syncId).inserted { let site = publicMeta; Task { await site.catchUp(p.syncId) } }
        await dropOldSignIn(p)
    }

    // MARK: Letterboxd

    static let site = URL(string: "https://stremboxd.com")!

    /// Installs an address from stremboxd.com as any addon is; what is wrong with it, or nil once it is in.
    func install(_ typed: String) async -> String? {
        guard let p = app.active, let url = AddonManager.normalise(typed) else { return tr("Couldn't read that addon URL.") }
        let addons = app.extras.addons
        if app.center.shelf == nil { await app.readShelf() }
        guard let found = await addons.read(url) else { return tr("Couldn't read that addon URL.") }
        guard AddonManager.idOf(found) == Letterboxd.addon else { return tr("That address isn't from stremboxd.com.") }
        // It was pasted for who was on then.
        guard app.active?.syncId == p.syncId, let kept = await addons.apply(found, managed: nil) else { return tr("Install failed.") }
        app.say("\(AddonDesk.words(kept)) · \(AddonManager.nameOf(found))", "checkmark")
        return nil
    }

    /// Taken out from the Letterboxd page: it was meant, so it isn't asked to be set up again.
    func remove(_ a: JSON.Object) {
        app.extras.addons.remove(a)
        var c = choice
        guard c.enabled else { return }
        c.enabled = false
        app.change("letterboxd", c.stored)
    }

    /// The films on the address's watchlist; none where it has no such list.
    func watchlistFilms() async throws -> [LibraryEntry] {
        guard let a = films, let list = watchlist else { return [] }
        return Letterboxd.saved(try await app.client.catalog(a.base, type: list.type, id: list.id, name: list.name))
    }

    /// The sign-in of earlier versions goes, once its name stands in the settings. Only after the account was read: the
    /// settings kept here can be older than what another device changed.
    private func dropOldSignIn(_ p: Profile) async {
        guard app.accountRead > 0, let name = await letterboxd.old(p.syncId) else { return }
        if !name.isEmpty {
            var c = LetterboxdChoice(await app.readSettings(p.syncId))
            if c.username.isEmpty {
                c.username = name
                guard app.active?.syncId == p.syncId else { return }
                app.change("letterboxd", c.stored)
                await app.flushSettings()
                // Not saved: the sign-in stays until the next time.
                guard !LetterboxdChoice(await app.readSettings(p.syncId)).username.isEmpty else { return }
            }
        }
        await letterboxd.forgetOld(p.syncId)
    }

    // MARK: What is watched

    /// Tells PublicMetaDB how far a playback is.
    func keeper(_ r: PlaybackRequest) -> PlaceKeeper? {
        guard tellsPlaces, let p = app.active, !AppModel.isCloudFile(r.title.id) else { return nil }
        let site = publicMeta, m = Meta(id: r.title.id, type: r.title.type, name: r.title.name)
        let episode = r.title.isMovie ? nil : seasonEpisode(r.title.id, r.videoId)
        if !r.title.isMovie, episode == nil { return nil }
        let target = Task { await site.target(m, episode: episode) }
        return PlaceKeeper(point: app.point(r.title.id)) { pos, dur, watched in
            Task { if let t = await target.value { await site.left(p.syncId, t, pos: pos, dur: dur, watched: watched) } }
        }
    }

    /// A tick set or taken back by hand.
    func ticked(_ m: Meta, _ episodes: [SeasonEpisode], _ on: Bool, _ w: Presser) {
        guard w.publicMeta else { return }
        let site = publicMeta, p = w.profile
        Task { await site.mark(p.syncId, m, episodes: episodes, watched: on) }
    }
}
