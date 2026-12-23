import HarborKit
import Observation
import SwiftUI

/// The active profile's queue, for every page and the player (queue.ts). A child has none.
@MainActor
@Observable
final class QueueDesk {
    private(set) var state = WatchQueue.State()
    /// Which of its lists the panel shows.
    enum List: Hashable { case queue, history, shows }
    var list = List.queue
    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private var queue: WatchQueue?
    @ObservationIgnored private var looking: Task<Void, Never>?
    /// Asked to play from the queue, till the player opens with it.
    @ObservationIgnored private var asked: WatchQueue.Item?

    init(app: AppModel) { self.app = app }

    func turn(to p: Profile?) {
        looking?.cancel()
        asked = nil; list = .queue
        queue = p.flatMap { $0.kid ? nil : WatchQueue(store: app.store, profile: $0.syncId) }
        state = queue?.state ?? WatchQueue.State()
        if queue != nil { looking = Task { [weak self] in await self?.keepLooking() } }
    }

    func change(_ how: (WatchQueue) -> Void) {
        guard let queue else { return }
        how(queue)
        let new = queue.state
        if new != state { withAnimation(Motion.pick(Motion.quick, reduce: app.reduceMotion)) { state = new } }
    }

    func has(_ id: String) -> Bool { state.items.contains { $0.id == id } }

    // MARK: Playing from it

    /// From where it was left, its beginning, or the one that was pressed.
    func start(_ item: WatchQueue.Item? = nil) {
        guard let item = item ?? state.upNext else { return }
        if !app.flag("queueDrivesNav") { app.change("queueDrivesNav", .bool(true)) }
        asked = item
        play(item)
    }

    func play(_ item: WatchQueue.Item) {
        let title = TitleRef(item), id = item.id
        app.launch(SourcesRequest(title: title, videoId: id, episode: item.video, startMs: app.resumeMs(title, videoId: id)))
    }

    /// The queue's item a playback stands for, when it was started from there.
    func claim(_ r: PlaybackRequest) -> String? {
        defer { asked = nil }
        guard let a = asked, has(a.id) else { return nil }
        if a.id == r.videoId { return a.id }
        guard a.titleId == r.title.id || a.name == r.title.name else { return nil }
        guard let v = a.video else { return r.title.isMovie ? a.id : nil }
        return r.numbers.map { $0.season == v.season && $0.episode == v.episode } == true ? a.id : nil
    }

    // MARK: Adding

    func add(_ title: TitleRef, _ video: Video?) { change { $0.add(Self.item(title, video)) } }

    static func item(_ t: TitleRef, _ v: Video?) -> WatchQueue.Item {
        .init(type: t.type, titleId: t.id, name: t.name, poster: t.poster, background: t.backdrop, genres: t.genres, video: v)
    }

    /// A film as it is; of a show the episode the viewer is at (queue-resolve-episode.ts).
    func add(_ title: TitleRef) {
        guard !title.isMovie else { add(title, nil); return app.say(tr("In your queue"), "text.badge.plus") }
        let mine = queue, app = app
        Task {
            let meta = try? await app.meta(title)
            var found: Video?
            if let meta {
                let place = await app.place(of: title, imdb: meta.imdbId), watched = await app.watched(meta, place: place).episodes
                let at = place?.state.flatMap { s in s.season.flatMap { a in s.episode.map { (season: a, episode: $0) } } ?? seasonEpisode(title.id, s.videoId).map { (season: $0.season, episode: $0.episode) } }
                found = WatchQueue.pick(meta.videos, at: at, watched: { watched.contains($0.key) }, now: nowMs())
            }
            guard mine != nil, queue?.isSame(as: mine) == true else { return }
            guard let found else { return app.say(tr("Could not find an episode to add. Open the title and choose an episode."), "exclamationmark.triangle") }
            add(title, found)
            app.say("\(tr("Added")) \(tr("S{s} E{e}", ["s": found.season, "e": found.episode]))", "text.badge.plus")
        }
    }

    // MARK: New episodes of the shows chosen for it

    private func ids(_ t: TitleRef) -> [String] { [t.id, app.browse?.ids.imdb(t.id)].compactMap { $0 } }
    func follows(_ t: TitleRef) -> Bool { state.follows(ids(t)) }
    func toggleShow(_ t: TitleRef) {
        change { $0.toggleShow(Self.item(t, nil), imdbId: ids(t).first { $0.hasPrefix("tt") }, now: nowMs()) }
        if follows(t) { look() }
    }

    private func look() { Task { await lookNow() } }
    @ObservationIgnored private var busy = false

    /// Opening the app has better things to do first.
    private func keepLooking() async {
        var wait = 10.0
        while (try? await Task.sleep(for: .seconds(wait))) != nil { await lookNow(); wait = 300 }
    }

    private func lookNow() async {
        guard !busy, let queue else { return }
        busy = true
        defer { busy = false }
        // One at a time, so no addon is flooded.
        for show in state.shows where show.due(nowMs()) {
            let title = TitleRef(show.item)
            guard let meta = try? await app.meta(title), self.queue?.isSame(as: queue) == true else { continue }
            let now = nowMs(), fresh = WatchQueue.new(meta.videos, since: show.since, now: now).filter { !show.handled.contains(WatchQueue.place($0)) }
            let watched = fresh.isEmpty ? [] : await app.watched(meta, place: app.place(of: title, imdb: meta.imdbId)).episodes
            guard self.queue?.isSame(as: queue) == true else { return }
            change { $0.bring(fresh.map { ($0, watched.contains($0.key)) }, of: show.id, now: now) }
        }
    }

    // MARK: Its panel

    var isEmpty: Bool { state.items.isEmpty && state.history.isEmpty && state.shows.isEmpty }

    func open(_ list: List = .queue) {
        self.list = list
        app.desk.ask(corner: true) { [app] close in QueuePanel(model: app, close: close) }
    }

    func askClear() {
        let desk = app.desk
        desk.ask { [self] close in
            ConfirmDialog(title: tr("Clear your queue?"), text: tr("All items will be removed from your queue. Downloaded files will not be deleted."), action: tr("Clear your queue"), danger: true, dismiss: tr("Cancel"),
                          go: { [self] in change { $0.clear() } }, close: close)
        }
    }
}

extension AppModel {
    /// The menu bar's way in.
    public var hasQueue: Bool { active != nil && !extras.lineup.isEmpty && desk.dialog == nil }
    public func openQueue() { extras.lineup.open(!extras.lineup.state.items.isEmpty ? .queue : extras.lineup.state.shows.isEmpty ? .history : .shows) }
}
