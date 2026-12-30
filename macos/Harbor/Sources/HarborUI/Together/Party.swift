import AppKit
import HarborKit
import Observation
import SwiftUI

/// The watch party this Mac is in, for as long as the app runs (provider.tsx and its toasts): the
/// room, who is in it and where they are, its chat, and what it asks of the viewer. What a room
/// does to a film that plays is `RoomPlayback`'s. A kids profile has none of it.
@MainActor
@Observable
final class Party {
    @ObservationIgnored unowned let app: AppModel
    private(set) var client: RoomClient?

    private(set) var chat: [RoomMessage] = []
    private(set) var reactions: [Reaction] = []
    /// Drawn on the picture, and whether only one's own lines show.
    private(set) var drawing = RoomDrawing()
    var hidesOthers = false
    /// When each person was last heard of, and where they are.
    private(set) var seen: [String: Double] = [:]
    private(set) var places: [String: RoomPlace] = [:]
    /// Moves on once a second while in a room, for what grows old.
    private(set) var now = Date().timeIntervalSince1970 * 1000

    /// The panel out of the window's own button.
    var panelOpen = false { didSet { if panelOpen { bubbles = [] } } }

    // What passes over the window.
    private(set) var call: Call?
    private(set) var leaving: Leaving?
    private(set) var gone: RoomPerson?
    private(set) var bubbles: [RoomMessage] = []
    private(set) var summons: (name: String, RoomSummons)?
    private(set) var offer: SavedRoom?

    /// "Ann started watching".
    struct Call: Equatable, Identifiable {
        let id = UUID()
        var name: String
        var invite: RoomInvite
        /// Its source is being looked for.
        var opening = false
    }

    struct Leaving: Equatable { var name: String; var others: Bool }

    struct Reaction: Identifiable, Equatable {
        let id = UUID()
        var emoji: String
        var name: String
        var lane: Int
    }

    /// The others' pointers, and who draws them: they come many times a second, so no view waits on them.
    @ObservationIgnored private(set) var pointers = RoomPointers()
    @ObservationIgnored var pointed: (() -> Void)?

    @ObservationIgnored weak var player: PlayerModel?
    /// What the player has open, by the room's name for it, and what was opened to follow a host.
    @ObservationIgnored private var openKey: String?
    @ObservationIgnored private var followed: String?
    @ObservationIgnored private var movingOn = false
    @ObservationIgnored private var profile: String?
    @ObservationIgnored private var limit = ReactionLimit()
    @ObservationIgnored private var lanes = 0
    @ObservationIgnored private var timers: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var following: Task<Void, Never>?
    @ObservationIgnored private var beating: Task<Void, Never>?
    @ObservationIgnored private var toldPlace: RoomPlace?

    init(app: AppModel) { self.app = app }

    var room: RoomSnapshot { client?.snapshot ?? RoomSnapshot() }
    var id: String { client?.id ?? "" }
    var joined: Bool { room.joined }
    var hosting: Bool { joined && room.host == client?.id }
    /// Someone else is in the room.
    var shared: Bool { joined && room.people.count >= 2 }
    var available: Bool { app.active.map { !$0.kid } ?? false }
    var settings: RoomSettings { RoomSettings(settings: app.settings) }
    var relay: String { HarborEnvironment.relayURL(app.environment) ?? settings.relay }
    var people: [RoomPerson] { room.people.sorted { ($0.joinedAt, $0.id) < ($1.joinedAt, $1.id) } }

    // MARK: Who one is

    private var nameKey: String { "harbor.together.name.\(app.active?.syncId ?? "")" }
    var name: String { app.store.string(nameKey) ?? String((app.active?.name ?? "").prefix(32)) }

    func rename(_ to: String) {
        let to = String(to.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
        guard !to.isEmpty, to != name else { return }
        app.store.set(to, for: nameKey)
        client?.set(name: to, avatar: app.active?.avatar, color: app.active?.color)
    }

    private var clientId: String {
        let key = "harbor.together.clientId"
        if let id = app.store.string(key) { return id }
        let id = UUID().uuidString.lowercased()
        app.store.set(id, for: key)
        return id
    }

    // MARK: Coming and going

    func start() {
        guard available, !relay.isEmpty else { return }
        enter(RoomCode.make(), relay: relay)
    }

    /// A code, or a link that brings its relay with it. False when it is neither.
    @discardableResult
    func join(_ text: String) -> Bool {
        guard available else { return false }
        if let link = RoomLink(text) {
            if link.relay != relay { app.change("togetherRelayUrl", .string(link.relay)) }
            enter(link.room, relay: link.relay)
            return true
        }
        let code = RoomCode.tidy(text)
        guard code.count == RoomCode.length, !relay.isEmpty else { return false }
        enter(code, relay: relay)
        return true
    }

    private func enter(_ code: String, relay: String) {
        guard let me = app.active else { return }
        offer = nil
        forgetRoom()
        if client?.relay != relay || profile != me.syncId {
            client?.leave()
            let c = RoomClient(relay: relay, id: clientId, name: name, avatar: me.avatar, color: me.color,
                               socket: { URLRoomSocket($0) }, diagnose: { await RoomFailure.ask($0) })
            c.heard = { [weak self] in self?.heard($0) }
            client = c
            profile = me.syncId
        } else {
            client?.set(name: name, avatar: me.avatar, color: me.color)
        }
        client?.join(code)
        log.info("watch party: joining")
        beat()
    }

    func retry() { client?.retry() }

    /// By hand: not offered again.
    func leave() {
        SavedRoom.forget(app.store)
        go()
    }

    private func go() {
        client?.leave()
        forgetRoom()
        beating?.cancel()
        beating = nil
    }

    private func forgetRoom() {
        for t in timers.values { t.cancel() }
        timers = [:]
        following?.cancel()
        withAnimation(Motion.quick) {
            chat = []; reactions = []; seen = [:]; places = [:]; call = nil; leaving = nil; gone = nil; bubbles = []; summons = nil
            drawing.clear()
        }
        openKey = nil
        followed = nil
        toldPlace = nil
        pointers.clear()
        pointed?()
    }

    /// The profile goes, and its party with it: that is one person's, and never a kid's. Offered
    /// again when the profile is back soon.
    func stepOut() {
        offer = nil
        guard client != nil else { return }
        keep()
        go()
        client = nil
        profile = nil
        panelOpen = false
    }

    /// Once the profile's settings are here: the party a restart or a crash took it out of.
    func offerRejoin() {
        guard available, client == nil, offer == nil, let me = app.active, !relay.isEmpty,
              let saved = SavedRoom.recent(app.store, profile: me.syncId, relay: relay, now: Date().timeIntervalSince1970 * 1000) else { return }
        withAnimation(Motion.open) { offer = saved }
        after("offer", 20) { $0.offer = nil }
    }

    func dismissOffer() {
        SavedRoom.forget(app.store)
        withAnimation(Motion.quick) { offer = nil }
    }

    func rejoin() {
        guard let o = offer else { return }
        withAnimation(Motion.quick) { offer = nil }
        enter(o.room, relay: o.relay)
        // A guest's invitation comes with the room. A host gets none for its own, so its film is opened for it.
        Task {
            for _ in 0..<100 where room.phase == .connecting { try? await Task.sleep(for: .milliseconds(100)) }
            try? await Task.sleep(for: .milliseconds(1500))
            guard joined, call == nil, player == nil, following == nil, let film = o.film else { return }
            open(RoomInvite(film: film, movie: film.episode == nil))
        }
    }

    private func keep() {
        guard joined, let profile, let client, let code = room.room else { return }
        SavedRoom(profile: profile, relay: client.relay, room: code, at: Date().timeIntervalSince1970 * 1000, film: player.map { Party.film($0.request) } ?? room.state?.film).keep(app.store)
    }

    /// Before quitting: the room hears it, and can be gone back to.
    func quit() async {
        guard client != nil else { return }
        keep()
        go()
        await URLRoomSocket.settle()
    }

    // MARK: The film

    static func film(_ r: PlaybackRequest) -> RoomFilm {
        var e: RoomEpisode?
        if !r.title.isMovie, let n = r.numbers {
            e = RoomEpisode(season: n.season, episode: n.episode, name: r.episode?.label)
            if r.videoId != "\(r.title.id):\(n.season):\(n.episode)" { e?.streamId = r.videoId }
        }
        return RoomFilm(id: r.roomId ?? r.title.id, title: r.title.name, episode: e, poster: r.title.poster)
    }

    /// The player opens something. Unless that is what the host has on, the room is this viewer's
    /// to lead now, and everyone in it is asked along.
    func opens(_ r: PlaybackRequest) {
        guard joined, available, !r.isLive, !r.fromPlaylist, let client else { return }
        let film = Self.film(r)
        guard film.key != openKey else { return }
        openKey = film.key
        drawing.clear()
        dismissCall()
        withAnimation(Motion.quick) { leaving = nil }
        if room.host != nil, room.host != client.id, followed == film.key || room.state?.film?.key == film.key { return }
        client.claim(fresh: true)
        client.invite(RoomInvite(film: film, movie: r.title.isMovie, background: r.title.backdrop, logo: r.title.logoArt,
                                 releaseInfo: r.title.releaseInfo, guestPick: settings.guestsPick))
        keep()
    }

    /// The player is gone.
    func closed() { openKey = nil; player = nil; drawing.clear() }

    /// `work` closes the player only for another film to take its place.
    func movingOn(_ work: () -> Void) {
        movingOn = true
        work()
        movingOn = false
    }
    var isMovingOn: Bool { movingOn }

    // MARK: An invitation

    func acceptCall() {
        guard let c = call, !c.opening else { return }
        timers["call"]?.cancel()
        withAnimation(Motion.quick) { call?.opening = true }
        open(c.invite)
    }

    func dismissCall() {
        guard call != nil else { return }
        timers["call"]?.cancel()
        withAnimation(Motion.quick) { call = nil }
    }

    private func open(_ i: RoomInvite) {
        following?.cancel()
        following = Task {
            await follow(i)
            if !Task.isCancelled { following = nil; dismissCall() }
        }
    }

    /// Finds what the host watches in this viewer's own addons and plays the nearest to its source,
    /// or shows the sources where guests choose.
    private func follow(_ i: RoomInvite) async {
        let film = i.film
        var title = TitleRef(id: film.id, type: i.movie ? "movie" : "series", name: film.title ?? "", poster: film.poster, background: i.background, logo: i.logo, releaseInfo: i.releaseInfo)
        let meta = try? await app.meta(title)
        guard !Task.isCancelled, joined else { return }
        if let meta { title = TitleRef(meta) }
        let video = film.episode.flatMap { e in
            meta?.videos.first { $0.id == e.streamId } ?? meta?.videos.first { $0.season == e.season && $0.episode == e.episode }
        }
        let videoId = film.episode.map { video?.id ?? $0.streamId ?? "\(title.id):\($0.season):\($0.episode)" } ?? title.id
        var request = SourcesRequest(title: title, videoId: videoId, episode: video)
        request.roomId = film.id
        followed = film.key
        if i.guestPick {
            app.leavePlayer?()
            app.showSources(request)
            return
        }
        // The addons are asked while the host says what it plays; what they said waits for the choice.
        async let warm: Void = app.askNow(request)
        let host = await hostSource(film, promised: (i.proto ?? 0) >= RoomProtocol.version)
        guard !Task.isCancelled, joined else { return }
        let found = await app.automatic(request, host: host)
        await warm
        guard !Task.isCancelled, joined else { return }
        guard let pick = found.list.first?.parsed else {
            if let saved = app.extras.downloads.saved(title: title.id, video: videoId) {
                var r = await app.extras.downloads.request(saved, meta: meta)
                r.roomId = film.id
                play(r)
            } else { app.showSources(request) }
            return
        }
        var next = PlaybackRequest(title: title, meta: meta, videoId: videoId, source: pick, startMs: nil)
        next.roomId = film.id
        next.standsIn = found.standsIn
        // Asked before another viewer's computer is a source, here as everywhere.
        app.asking(pick) { [weak self] in self?.play(next) }
    }

    /// In the player that is up, else in a new one.
    private func play(_ r: PlaybackRequest) {
        if let player { app.noteSource(r); player.load(r) } else { app.start(r) }
    }

    /// The host names its source once it is open; waited for when it is a host that does.
    private func hostSource(_ film: RoomFilm, promised: Bool) async -> RoomSource? {
        for n in 0..<48 {
            if let s = room.state, s.film?.key == film.key, let source = s.source { return source }
            if !promised || Task.isCancelled || n == 47 { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return nil
    }

    /// The host's source, where `r` is what the room watches and this viewer isn't the host.
    func hostSource(for title: TitleRef, video: String, roomId: String?) -> RoomSource? {
        guard shared, !hosting, let s = room.state, let film = s.film, film.id == (roomId ?? title.id) else { return nil }
        if let e = film.episode {
            guard let n = seasonEpisode(title.id, video), n.season == e.season, n.episode == e.episode else { return e.streamId == video ? s.source : nil }
        }
        return s.source
    }

    /// Back into what the room watches.
    var canReturn: Bool { joined && player == nil && room.state?.film != nil }
    func returnToFilm() {
        guard let film = room.state?.film else { return }
        panelOpen = false
        follow(film, movie: film.episode == nil)
    }

    /// Into what somebody of the room watches.
    func follow(_ film: RoomFilm, movie: Bool) {
        let i = RoomInvite(film: film, movie: movie)
        withAnimation(Motion.quick) { call = Call(name: room.name(room.state?.updatedBy) ?? "", invite: i, opening: true) }
        open(i)
    }

    // MARK: Someone leaves

    private static let followKey = "harbor.together.followHostExit"

    private func hostLeft(_ name: String) {
        guard let player else { return }
        // Its credits are over here too.
        if player.state.ended { return player.close() }
        switch app.store.string(Self.followKey) {
        case "leave": player.close()
        case "stay": break
        default: withAnimation(Motion.quick) { leaving = Leaving(name: name, others: room.people.count > 2) }
        }
    }

    func answerLeaving(out: Bool, always: Bool) {
        if always { app.store.set(out ? "leave" : "stay", for: Self.followKey) }
        withAnimation(Motion.quick) { leaving = nil }
        if out { player?.close() }
    }

    // MARK: Words and faces

    func say(_ text: String) { client?.chat(String(text.prefix(300))) }

    func react(_ emoji: String) {
        guard room.social, limit.take(Date().timeIntervalSince1970 * 1000) else { return }
        client?.react(emoji)
        float(emoji, name)
    }

    private func float(_ emoji: String, _ name: String) {
        lanes = (lanes + 1) % 4
        let r = Reaction(emoji: emoji, name: name, lane: lanes)
        reactions = reactions.suffix(11) + [r]
        Task { try? await Task.sleep(for: .seconds(2.8)); reactions.removeAll { $0.id == r.id } }
    }

    func take(_ p: RoomPen, from: String, name: String) { drawing.take(p, from: from, name: name, now: Date().timeIntervalSince1970 * 1000) }
    func fadeDrawing() { drawing.prune(Date().timeIntervalSince1970 * 1000) }

    /// Asks the others to a title, and goes there.
    func bring(_ t: TitleRef) {
        client?.summon(RoomSummons(film: RoomFilm(id: t.id, title: t.name, poster: t.poster), movie: t.isMovie, background: t.background, year: t.releaseInfo))
        app.open(t)
    }

    /// Asks the others to a page.
    func bring(to page: RoomSummons) {
        client?.summon(page)
    }

    func answerSummons(_ yes: Bool) {
        guard let s = summons?.1 else { return }
        withAnimation(Motion.quick) { summons = nil }
        guard yes else { return }
        if let film = s.film {
            app.open(TitleRef(id: film.id, type: s.movie ? "movie" : "series", name: film.title ?? "", poster: film.poster, background: s.background))
        } else { answer(page: s) }
    }

    private func heard(_ e: RoomEvent) {
        guard available else { return }
        switch e {
        case .state(let s): player?.room?.take(s)
        case .command(let from, let c): player?.room?.take(c, from: from)
        case .chat(let m):
            withAnimation(Motion.quick) { chat = chat.suffix(199) + [m] }
            guard m.from != id, !panelOpen, !app.playerCovers else { return }
            withAnimation(Motion.quick) { bubbles = bubbles.suffix(2) + [m] }
            after("bubble-\(m.id)", 5.5) { p in p.bubbles.removeAll { $0.id == m.id } }
        case .reaction(_, let name, let emoji): if player != nil { float(emoji, name) }
        case .pen(let from, let name, let p): hear(p, from: from, name: name)
        case .invite(_, let name, let i):
            guard call?.invite != i, followed != i.film.key || player == nil else { return }
            following?.cancel()
            following = nil
            withAnimation(Motion.open) { call = Call(name: name, invite: i) }
            after("call", 4) { $0.acceptCall() }
        case .hostLeaving(_, let name): hostLeft(name)
        case .summons(let from, let name, let s):
            guard player == nil, from != id else { return }
            withAnimation(Motion.quick) { summons = (name, s) }
            after("summons", 14) { $0.summons = nil }
        case .left(let p):
            seen[p.id] = nil
            places[p.id] = nil
            prunePointers()
            withAnimation(Motion.quick) { gone = p }
            after("gone", 4) { $0.gone = nil }
        case .presence(let from, let at, let place):
            seen[from] = at
            if places[from] != place { places[from] = place }
        case .pointer(let p):
            guard settings.pointers else { return }
            pointers.take(p, now: Date().timeIntervalSince1970 * 1000)
            pointed?()
        }
    }

    private func prunePointers() {
        guard !pointers.isEmpty else { return }
        pointers.prune(keeping: Set(room.people.map(\.id)), now: Date().timeIntervalSince1970 * 1000)
        pointed?()
    }

    private func after(_ what: String, _ seconds: Double, _ change: @escaping @MainActor (Party) -> Void) {
        timers[what]?.cancel()
        timers[what] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            self.timers[what] = nil
            withAnimation(Motion.quick) { change(self) }
        }
    }

    // MARK: Presence

    /// Where this viewer is, told when it changes and every six seconds; the room is kept every minute.
    private func beat() {
        beating?.cancel()
        beating = Task { [weak self] in
            var n = 0
            while !Task.isCancelled {
                guard let self else { return }
                self.now = Date().timeIntervalSince1970 * 1000
                if self.joined {
                    self.prunePointers()
                    let place = self.place
                    if n % 6 == 0 || place != self.toldPlace { self.client?.presence(place); self.toldPlace = place }
                    if n % 60 == 2 { self.keep() }
                    n += 1
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var place: RoomPlace {
        if let r = player?.request { return RoomPlace(kind: "player", film: Self.film(r), movie: r.title.isMovie) }
        if app.center.isOpen { return RoomPlace(kind: "settings") }
        switch app.pages.last?.page {
        case .title(let t)?: return RoomPlace(kind: "meta", film: RoomFilm(id: t.id, title: t.name, poster: t.poster), movie: t.isMovie)
        case .episode(let e)?: return RoomPlace(kind: "meta", film: RoomFilm(id: e.title.id, title: e.title.name, poster: e.title.poster), movie: false)
        case .sources(let r)?:
            let e = r.episode.map { RoomEpisode(season: $0.season, episode: $0.episode, name: $0.label) }
            return RoomPlace(kind: "picker", film: RoomFilm(id: r.roomId ?? r.title.id, title: r.title.name, episode: e, poster: r.title.poster), movie: r.title.isMovie)
        case .person(let p)? where p.number > 0: return RoomPlace(kind: "person", about: String(p.number))
        case .service(let s)?: return RoomPlace(kind: "service", about: s.id)
        case .addon(let a)?: return RoomPlace(kind: "addon-detail", about: a.manifestId ?? a.id)
        case .some: return RoomPlace(kind: "discover")
        case nil: return RoomPlace(kind: PartyRoutes.kind(app.place.rawValue) ?? "discover")
        }
    }

    func isAway(_ p: RoomPerson) -> Bool { p.id != id && (p.away || now - (seen[p.id] ?? p.joinedAt) > 18_000) }
    func leftFilm(_ p: RoomPerson) -> Bool { p.id != id && places[p.id].map { $0.kind != "player" } ?? false }
}

extension AppModel {
    public var canWatchTogether: Bool { extras.party.available }

    /// View ▸ Watch Together…: the panel, over the film when one covers the window.
    public func showParty() {
        let party = extras.party
        guard party.available else { return }
        if playerCovers, let player = party.player { player.tools.toggle(.party, from: .more); player.activity() } else { party.panelOpen.toggle() }
    }
}
