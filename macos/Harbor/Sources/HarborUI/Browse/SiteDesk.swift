import HarborKit
import Observation
import SwiftUI

/// PublicMetaDB and Letterboxd, as the profile that is in is connected to them.
@MainActor
@Observable
final class SiteDesk {
    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored let publicMeta: PublicMetaDb
    @ObservationIgnored let letterboxd: Letterboxd
    private(set) var publicMetaState = Connection(own: true, connected: false, name: nil)
    /// The sign-in of the full mode; a public name needs none.
    private(set) var letterboxdState = Connection(own: true, connected: false, name: nil)
    @ObservationIgnored private var caughtUp: Set<String> = []
    @ObservationIgnored private var changing: Task<Void, Never>?

    init(app: AppModel) {
        self.app = app
        publicMeta = PublicMetaDb(trackers: app.trackers, http: app.outside, store: FileStore("pmdb"), oneSeason: { [weak app] show in await app?.browse?.browsing.inOneSeason(show) })
        letterboxd = Letterboxd(trackers: app.trackers, http: app.outside)
    }

    var choice: LetterboxdChoice { LetterboxdChoice(app.settings) }

    /// Whether Letterboxd has anything for this profile. Nothing there is rated for a child.
    var letterboxdOn: Bool {
        let c = choice
        return app.active?.kid == false && c.enabled && (c.full ? letterboxdState.connected : !c.username.isEmpty)
    }

    var tellsPlaces: Bool { publicMetaState.connected && app.setting("publicmetadbScrobbleEnabled")?.bool != false }

    func read(_ p: Profile) async {
        let a = await publicMeta.session(p.syncId), b = await letterboxd.session(p.syncId)
        let one = Connection(own: await app.trackers.source(p.syncId, PublicMetaDb.key) == "own", connected: a != nil, name: a?.username)
        let two = Connection(own: await app.trackers.source(p.syncId, Letterboxd.key) == "own", connected: b != nil, name: b.map { s in s.displayName.map { "\($0) (@\(s.username))" } ?? "@\(s.username)" })
        guard app.active?.syncId == p.syncId else { return }
        withAnimation(Motion.quick) {
            if publicMetaState != one { publicMetaState = one }
            if letterboxdState != two { letterboxdState = two }
        }
        // What couldn't be sent when it was watched goes out once a launch.
        if a != nil, caughtUp.insert(p.syncId).inserted { let site = publicMeta; Task { await site.catchUp(p.syncId) } }
    }

    /// Changes what is shown of Letterboxd. Home and the pages with its rows follow a moment later, so a few switches in a row cost one reading.
    func change(_ edit: (inout LetterboxdChoice) -> Void) {
        var c = choice
        edit(&c)
        app.change("letterboxd", c.stored)
        changing?.cancel()
        changing = Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(700))) != nil, let self, let p = self.app.active else { return }
            await self.letterboxd.tell(p.syncId, self.choice)
            guard !Task.isCancelled else { return }
            self.app.browseAgain()
        }
    }

    func rows() async -> [LetterboxdRow] {
        guard letterboxdOn, let p = app.active else { return [] }
        return await letterboxd.rows(p.syncId, choice)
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
    func ticked(_ m: Meta, _ episodes: [SeasonEpisode], _ on: Bool) {
        guard publicMetaState.connected, let p = app.active else { return }
        let site = publicMeta
        Task { await site.mark(p.syncId, m, episodes: episodes, watched: on) }
    }
}

extension AppModel {
    /// Letterboxd's lists on Home, each a row of its own. The bridge's names for them stay as they are.
    func letterboxdShelves() async -> [ShelfRow] {
        await extras.sites.rows().map { ShelfRow(id: $0.id, title: Words.current.text($0.name), addon: "Letterboxd", type: "movie", items: $0.items.map(TitleRef.init), key: $0.id) }
    }
}
