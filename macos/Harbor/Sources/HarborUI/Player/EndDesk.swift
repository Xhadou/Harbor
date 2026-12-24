import AppKit
import HarborKit
import Observation
import SwiftUI

/// "More like this" as a film, a show's last episode or an anime film ends (use-end-screen.ts): over the
/// whole window once it is over, or before that with the film going on in a corner.
@MainActor
@Observable
final class EndDesk {
    /// Where the keyboard is.
    enum Zone { case cards, words, film, buttons }

    /// The film crosses most of the window: slower than a page.
    private static let turn = Animation.timingCurve(0.4, 0, 0.15, 1, duration: 0.7)

    private(set) var mode: EndScreenRule.Mode?
    private(set) var items: [TitleRef] = []
    private(set) var focused = 0
    private(set) var zone = Zone.cards
    /// Which of two buttons, in the zones that have them.
    private(set) var button = 0
    /// Seconds until it acts by itself, of how many; nil once anything was touched.
    private(set) var left: Int?
    private(set) var total = 0
    /// What a title's own page would say of it, by its id.
    private(set) var known: [String: TitleRef] = [:]

    @ObservationIgnored private var rule = EndScreenRule()
    @ObservationIgnored private var film = ""
    /// nil until it is known what there is to show; none at all where this film gets no such screen.
    @ObservationIgnored private var ready: Int?
    @ObservationIgnored private var suits = true
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private var learning: Task<Void, Never>?
    @ObservationIgnored private var until: Date?
    @ObservationIgnored private var pointer = CGPoint.zero

    var on: Bool { mode != nil }
    var title: TitleRef? { items.indices.contains(focused) ? items[focused] : nil }

    /// The title as its card says it, with what only its page knows; and its score, with who gave it.
    func said(of t: TitleRef) -> (title: TitleRef, score: String?) {
        let more = known[t.id]
        var out = t
        if out.genres.isEmpty { out.genres = more?.genres ?? [] }
        out.runtime = t.runtime ?? more?.runtime
        out.releaseInfo = t.releaseInfo ?? more?.releaseInfo
        if (t.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { out.description = more?.description }
        func score(_ r: TitleRef?) -> String? {
            guard let r, let n = r.imdbRating, !n.isEmpty else { return nil }
            return (r.id.hasPrefix("tt") ? "IMDb " : r.id.hasPrefix("tmdb:") ? "TMDB " : "★ ") + n
        }
        return (out, score(more) ?? score(t))
    }

    /// Four times a second. True when the film's end is this screen's.
    func look(_ m: PlayerModel) -> Bool {
        guard let app = m.appModel else { return false }
        let key = "\(m.request.title.id) \(m.request.videoId)"
        if key != film { begin(key) }
        let lead = app.setting("endScreenLeadSec")?.looseInt ?? EndScreenRule.atEnd
        guard lead != 0, m.cameUp, !app.docked, !m.request.isLive, !m.pip.on, !m.cast.active, !m.startingNext, m.prompt == nil, m.sleep != .episodes(1),
              !(m.hasNext && app.autoPlayNext), let dur = m.state.duration, dur >= EndScreenRule.shortest else {
            if on { hide(m) }
            return false
        }
        let at = m.state.position
        // Not at once: what a film needs to start comes first.
        if asking == nil, at > 60 || at > dur - Double(max(lead, 0)) - 120 { ask(m, app) }
        guard suits else { return false }
        let place = EndScreenRule.Place(position: at, duration: dur, playing: !m.state.paused && !m.state.ended, ended: m.state.ended)
        switch rule.look(place, lead: lead, titles: ready, now: ProcessInfo.processInfo.systemUptime) {
        case .none: break
        case .show(let mode): show(mode, m)
        case .away: hide(m)
        case .close: m.close(); return true
        }
        if let until {
            let n = max(0, Int(until.timeIntervalSinceNow.rounded(.up)))
            if left != n { left = n }
            if n == 0 { act(m) }
        }
        return on
    }

    // MARK: What it shows

    private func begin(_ key: String) {
        film = key
        asking?.cancel(); learning?.cancel()
        asking = nil; learning = nil
        ready = nil; suits = true
        rule = EndScreenRule()
        mode = nil; until = nil; left = nil
        items = []; known = [:]; focused = 0
    }

    private func ask(_ m: PlayerModel, _ app: AppModel) {
        let r = m.request
        asking = Task { [weak self] in
            guard let b = app.browse, await Self.isEnd(r, app) else {
                if !Task.isCancelled { self?.suits = false }
                return
            }
            let found = await Self.like(r, app, b)
            guard !Task.isCancelled, let self else { return }
            let seen = app.flag("hideWatchedInMoreLikeThis") ? b.seen : SeenTitles()
            items = found.filter { !seen.has($0) }.map(TitleRef.init)
            await Self.warm(items)
            if !Task.isCancelled { ready = items.count; learn(app) }
        }
    }

    /// A film is one; an episode only where nothing follows it, not in another season nor as a sequel of its own.
    private static func isEnd(_ r: PlaybackRequest, _ app: AppModel) async -> Bool {
        if r.title.isMovie { return true }
        guard let v = r.episode, let all = r.meta?.videos else { return false }
        guard EndScreenRule.isFinale(v, of: all, airing: app.flag("moreLikeThisOnAiringSeries"), now: nowMs()) else { return false }
        guard let n = await kitsu(r, app), let b = app.browse else { return true }
        return await !b.browsing.goesOn(kitsu: n, now: nowMs())
    }

    private static func kitsu(_ r: PlaybackRequest, _ app: AppModel) async -> Int? {
        guard let id = AnimeParts.entry(video: r.videoId, title: r.title.id) else { return nil }
        return await app.mind.anime.kitsu(id)
    }

    private static func like(_ r: PlaybackRequest, _ app: AppModel, _ b: BrowseSession) async -> [Meta] {
        var found: [Meta] = []
        if let n = await kitsu(r, app) { found = await b.browsing.likeAnime(kitsu: n) }
        if found.isEmpty, let key = b.tmdbKey {
            let t = r.title
            let m = r.meta ?? Meta(id: t.id, type: t.type, name: t.name, releaseInfo: t.releaseInfo)
            found = await b.tmdb.extras(key, m, region: b.browsing.options.region, kidsOn: b.isKid ? b.browsing.clock.today : nil, options: b.browsing.options)?.related ?? []
        }
        return Array(await b.browsing.gate.allowed(found).prefix(18))
    }

    /// The first page's pictures, so that nothing of it comes late; three seconds at most.
    private static func warm(_ items: [TitleRef]) async {
        let card = ImageCache.bucket(EndPlaces(PlayerModel.window?.contentView?.bounds.size ?? CGSize(width: 1440, height: 900)).card * 2)
        let small = items.prefix(6).compactMap(\.backdrop), large = items.first.flatMap(EndArt.page)
        ImageCache.shared.prefetch(items.dropFirst(6).compactMap(\.backdrop), pixels: card)
        await withTaskGroup(of: Void.self) { g in
            g.addTask { try? await Task.sleep(for: .seconds(3)) }
            g.addTask {
                await withTaskGroup(of: Void.self) { all in
                    for u in small { all.addTask { _ = await ImageCache.shared.surface(u, pixels: card) } }
                    if let large { all.addTask { _ = await ImageCache.shared.image(large, pixels: EndArt.wide) } }
                }
            }
            await g.next()
            g.cancelAll()
        }
    }

    /// The focused title's length, genres and score, once the choice rests on it.
    private func learn(_ app: AppModel) {
        learning?.cancel()
        guard let t = title, known[t.id] == nil else { return }
        learning = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled, let m = try? await app.meta(t), !Task.isCancelled, let self else { return }
            withAnimation(Motion.quick) { self.known[t.id] = TitleRef(m) }
        }
    }

    // MARK: Coming and going

    private func show(_ to: EndScreenRule.Mode, _ m: PlayerModel) {
        let opens = mode == nil
        if opens {
            zone = .cards; button = 0
            pointer = NSEvent.mouseLocation
            m.tools.closePanel()
            m.tools.set { m.tools.episodes = false }
            // In a watch party only the host's choice moves everyone.
            total = m.follows ? 0 : m.appModel?.setting("endScreenCountdownSec")?.looseInt ?? 15
            until = total > 0 ? Date().addingTimeInterval(Double(total)) : nil
            left = total > 0 ? total : nil
        } else {
            if zone == .film { zone = .buttons }
            button = 0
        }
        // Both in one: a change beside it without a movement would take the page's own away.
        withAnimation(Motion.pick(Self.turn, reduce: m.appModel?.reduceMotion ?? false)) {
            mode = to
            if m.controlsShown { m.controlsShown = false }
        }
    }

    private func hide(_ m: PlayerModel, shows: Bool = false) {
        rule.dismiss()
        touch()
        withAnimation(Motion.pick(Self.turn, reduce: m.appModel?.reduceMotion ?? false)) {
            mode = nil
            if shows, !m.controlsShown { m.controlsShown = true }
        }
    }

    /// Somebody is there: it no longer acts by itself.
    func touch() {
        guard until != nil else { return }
        until = nil
        withAnimation(Motion.quick) { left = nil }
    }

    /// The time is up. The player only closes once the film is over; before that this steps aside.
    private func act(_ m: PlayerModel) {
        if m.appModel?.setting("endScreenOnZero")?.text == "play", let title { play(title, m) } else { leave(m) }
    }

    func dismiss(_ m: PlayerModel) { hide(m, shows: true); m.activity() }

    private func leave(_ m: PlayerModel) { if mode == .full { m.close() } else { dismiss(m) } }

    func close(_ m: PlayerModel) { touch(); m.close() }

    func play(_ t: TitleRef, _ m: PlayerModel) {
        touch()
        guard let app = m.appModel else { return }
        if m.follows { m.room?.refuse(); return }
        app.extras.party.movingOn { m.close() }
        app.playTitle(t)
    }

    func info(_ t: TitleRef, _ m: PlayerModel) {
        touch()
        guard let app = m.appModel else { return }
        m.close()
        app.open(t)
    }

    // MARK: The pointer and the keys

    func focus(_ i: Int, _ m: PlayerModel) {
        touch()
        let to = min(max(i, 0), items.count - 1)
        withAnimation(Motion.quick) {
            zone = .cards
            if to != focused { focused = to; button = 0 }
        }
        if let app = m.appModel { learn(app) }
    }

    /// The pointer is on something. One that only lay where this came up has chosen nothing.
    func point(_ z: Zone, _ b: Int = 0) {
        guard pointerMoved, z != zone || b != button else { return }
        withAnimation(Motion.quick) { zone = z; button = b }
    }

    var pointerMoved: Bool {
        #if HARBOR_DRIVE
        true
        #else
        NSEvent.mouseLocation != pointer
        #endif
    }

    /// Every key is its own while it is up.
    func key(_ e: NSEvent, _ stroke: KeyStroke, _ m: PlayerModel) -> Bool {
        if e.modifierFlags.contains(.command) { return false }
        guard e.type == .keyDown else { return true }
        let turned = Words.current.language == "ar"
        let side = stroke.key == "ArrowRight" ? (turned ? -1 : 1) : stroke.key == "ArrowLeft" ? (turned ? 1 : -1) : 0
        let press = (stroke.key == "Enter" || stroke.key == "Space") && !e.isARepeat
        if stroke.key == "Escape" {
            if zone != .cards { to(.cards) } else if mode == .full { close(m) } else { dismiss(m) }
            return true
        }
        guard side != 0 || press || stroke.key == "ArrowUp" || stroke.key == "ArrowDown" else {
            if m.hotkeys.action(for: stroke) == .fullScreen, !e.isARepeat { PlayerModel.window?.toggleFullScreen(nil) }
            return true
        }
        touch()
        switch zone {
        case .cards:
            if side != 0 { focus(focused + side, m) }
            else if press { if let title { play(title, m) } }
            else if stroke.key == "ArrowUp" { if title != nil { to(.words) } }
            else { to(mode == .shrink ? .film : .buttons) }
        case .words:
            if side != 0 { to(.words, side > 0 ? 1 : 0) }
            else if stroke.key == "ArrowDown" { to(.cards) }
            else if press, let title { button == 0 ? play(title, m) : info(title, m) }
        case .film:
            if press { dismiss(m) } else if side > 0 { to(.buttons) } else if side < 0 || stroke.key == "ArrowUp" { to(.cards) }
        case .buttons:
            if press { mode == .shrink && button == 0 ? dismiss(m) : close(m) }
            else if side > 0 { to(.buttons, mode == .shrink ? 1 : 0) }
            else if side < 0 { if button > 0 { to(.buttons) } else { to(mode == .shrink ? .film : .cards) } }
            else if stroke.key == "ArrowUp" { to(.cards) }
        }
        return true
    }

    private func to(_ z: Zone, _ b: Int = 0) { withAnimation(Motion.quick) { zone = z; button = b } }
}

enum EndArt {
    /// Fetched ahead at the size it is drawn at.
    static let wide = ImageCache.bucket(1920)
    /// Only a real backdrop fills the page: a poster stretched over it looks broken.
    static func page(_ t: TitleRef) -> String? { t.background == t.poster && t.background != nil ? nil : heroArt(t.background ?? (t.id.hasPrefix("tt") ? t.backdrop : nil), full: false) }
}
