import Foundation
import HarborKit
import Network
import Observation

/// Where the profile left every film and episode, and what could not be sent yet: kept on this Mac, shown as
/// if it had arrived, and sent when it can be (resume.ts, stremio-write-queue.ts, the trackers' pending-sync.ts).
@MainActor
@Observable
final class WatchingDesk {
    @ObservationIgnored private unowned let app: AppModel
    /// This Mac's book with what the vault and Stremio say, the newest word on each.
    private(set) var places = KeptPlaces()
    /// Whether there is a connection at all.
    private(set) var online = true
    /// Changes on their way to the account, for Settings.
    private(set) var unsent = 0
    /// The last try to send left something here though there is a connection.
    private(set) var stuck = false
    private(set) var pushing = false
    /// Parts of the account's documents that are too large to send, and when anything last went there.
    private(set) var tooLarge = 0
    private(set) var sentAt: Int?

    @ObservationIgnored let waiting: StremioWaiting
    @ObservationIgnored private var book: PlaceBook?
    @ObservationIgnored private let files: FileStore
    @ObservationIgnored private let io = DispatchQueue(label: "places", qos: .utility)
    @ObservationIgnored private var visit: (video: String, saves: StremioVisit)?
    @ObservationIgnored private var noted: (at: Int, ms: Int) = (0, 0)
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var sending: Task<Void, Never>?
    /// The wait before the next try, how many tries there were, and whether they begin again at once.
    @ObservationIgnored private var resting: Task<Void, Never>?
    @ObservationIgnored private var tries = 0
    @ObservationIgnored var rest: @Sendable (_ seconds: Int) async -> Void = { _ = try? await Task.sleep(for: .seconds($0)) }
    @ObservationIgnored private var anew = false
    /// When the phone was last opened: another device may have renewed a sign-in before that, which ends the token kept here.
    @ObservationIgnored private var opened = 0
    /// How many of the trackers' tokens had arrived when it was last sent for them.
    @ObservationIgnored var arrived = 0
    private static let waits = [0, 2, 8, 30] + Array(repeating: 60, count: 10) + Array(repeating: 600, count: 200)
    /// What found the phone locked and is kept nowhere else. Each says whether it is through.
    @ObservationIgnored private var owed: [String: () async -> Bool] = [:]

    init(app: AppModel) {
        self.app = app
        files = FileStore("Places", kept: true)
        waiting = StremioWaiting(files)
    }

    func start() {
        // For testing: no connection for that many seconds.
        if let away = app.environment["HARBOR_DEV_OFFLINE"].flatMap(Double.init) {
            online = false
            Task { try? await Task.sleep(for: .seconds(away)); connection(true) }
            return
        }
        monitor.pathUpdateHandler = { [weak self] path in
            let on = path.status != .unsatisfied
            Task { @MainActor in self?.connection(on) }
        }
        monitor.start(queue: io)
    }

    private func connection(_ on: Bool) {
        guard on != online else { return }
        online = on
        guard on else { return }
        send()
        app.cameOnline()
    }

    // MARK: The book

    func turn(to p: Profile?) {
        // Something taken away after its owner had left may still be on its way into the book.
        io.sync {}
        book = p.map { PlaceBook(files, profile: $0.syncId) }
        places = book?.places ?? KeptPlaces()
        visit = nil
    }

    func forget(profile: String) {
        PlaceBook(files, profile: profile).clear()
        waiting.forget(profile)
    }

    /// What the vault and, where the profile's places are there, Stremio have now.
    func read() async {
        guard let p = app.active else { return }
        var next = places
        next.note(await app.vault.keptPlaces(p.syncId))
        guard app.active?.syncId == p.syncId, app.libraryIsOurs else { return }
        if !app.privateWatching { next.note(KeptPlaces(library: app.library)) }
        next.note(places)
        take(next)
        // What played when the app went down, as if it had been closed then.
        if app.playback == nil, let book, let left = book.now {
            book.note(nil)
            if left.t > places.all[left.key]?.t ?? 0 { app.keepPlace(left, videos: app.keptShows[left.id]?.meta.videos, resting: true) }
        }
        await count()
    }

    private func take(_ next: KeptPlaces) {
        guard next != places else { return }
        places = next
        guard let book else { return }
        io.async { book.keep(next) }
    }

    /// The place of what plays, every few seconds.
    func playing(_ req: PlaybackRequest, _ ms: Int, _ whole: Int) {
        let now = nowMs()
        guard now - noted.at >= PlaceBook.everyMs, abs(ms - noted.ms) >= PlaceBook.leastMs, ms >= PlaceBook.from, whole >= PlaceBook.shortest, let book, app.keepsPlace(req) else { return }
        noted = (now, ms)
        let place = PlaceNow(req, ms, whole, t: now)
        io.async { book.note(place) }
    }

    /// A save: the book has it, and the note of what plays is no longer needed until the next one.
    func saved(_ p: PlaceNow, finished: Bool, resting: Bool) {
        var next = places
        next.note(p.key, .init(ms: finished ? 0 : p.offsetMs, t: p.t, duration: p.durationMs))
        take(next)
        if resting, let book { io.async { book.note(nil) } }
    }

    /// `profile`: whose places, which may not be the open ones any more.
    func forget(_ ids: [String], _ at: SeasonEpisode?, whole: Bool = false, t: Int, of profile: String) {
        guard profile == app.active?.syncId else {
            let theirs = PlaceBook(files, profile: profile)
            return io.async {
                var next = theirs.places
                next.forget(ids, at, whole: whole, t: t)
                theirs.keep(next)
            }
        }
        var next = places
        next.forget(ids, at, whole: whole, t: t)
        take(next)
    }

    /// Where a film or an episode was left, whatever it is called: nil once it was seen to its end.
    func left(_ ids: [String], _ at: SeasonEpisode?, aired: SeasonEpisode? = nil) -> KeptPlaces.Place? {
        let forms = idForms(ids)
        return [at, aired].enumerated().compactMap { i, e in i == 1 && e == nil ? nil : places.place(forms, e) }.max { $0.t < $1.t }
    }

    /// The bar under an episode's picture.
    func share(_ m: Meta, _ v: Video, runtime: Int?) -> Double {
        episodeShare(places, ids: idForms([m.id] + (m.imdbId.map { [$0] } ?? [])), at: seasonEpisode(m.id, v.id) ?? .init(season: v.season, episode: v.episode),
                     aired: v.aired, runtimeMin: runtime ?? m.runtime.flatMap { Int($0.prefix { $0.isNumber }) }, watched: false)
    }

    /// One playback's saves know one another, so that they are not taken for another device's.
    func visit(for video: String) -> StremioVisit {
        if let visit, visit.video == video { return visit.saves }
        let v = StremioVisit(began: nowMs())
        visit = (video, v)
        return v
    }

    func ended() { visit = nil; noted = (0, 0) }

    // MARK: What waits

    /// After a change: whatever didn't get there is sent as soon as it can be.
    func settled() async {
        await count()
        if unsent > 0 { send() }
    }

    /// Sends everything that is left, and tries again while something is. Nothing runs when nothing waits.
    func send() {
        guard sending == nil else { return }
        tries = 0
        sending = Task { [weak self, weak app] in
            while let wait = self?.nextWait() {
                if wait > 0 {
                    let resting = self?.rests(wait)
                    self?.resting = resting
                    await resting?.value
                    self?.resting = nil
                    if self?.anew == true { continue }
                }
                guard let self, let app, online, await !sendOnce(app) || anew else { break }
            }
            self?.sending = nil
        }
    }

    private func rests(_ seconds: Int) -> Task<Void, Never> { Task { [rest] in await rest(seconds) } }

    private func nextWait() -> Int? {
        if anew { anew = false; tries = 0 }
        guard tries < Self.waits.count else { return nil }
        defer { tries += 1 }
        return Self.waits[tries]
    }

    /// The phone was opened: what couldn't go while it was locked goes now, not when its next turn comes.
    func unlocked() {
        opened = nowMs()
        sendAgain()
    }

    /// Something changed that may let through what couldn't go: all of it is tried anew, also where a round is under way.
    func sendAgain() {
        guard sending != nil else { return send() }
        anew = true
        resting?.cancel()
    }

    /// Sent with the rest, once the phone is open.
    func owe(_ what: String, _ send: @escaping () async -> Bool) { owed[what] = send }

    /// True once nothing is left. Holds `app` until then: the sending would outlive it.
    private func sendOnce(_ app: AppModel) async -> Bool {
        pushing = true
        defer { pushing = false; withExtendedLifetime(app) {} }
        await app.vault.sendAllWaiting()
        var left = await app.vault.anyWaiting
        // What is on its way to Stremio already isn't sent a second time beside it.
        await app.progressSaved()
        for holder in Set(waiting.all.map(\.holder)) {
            guard let key = await app.vault.stremioKey(holder) else { continue }
            if await !waiting.send(holder, key, app.stremio) { left = true }
        }
        if await !app.sendPins() { left = true }
        if await !tellTrackers(app) { left = true }
        if await !app.signins.sendWaiting() { left = true }
        for (what, send) in owed {
            owed[what] = nil
            if await !send() { left = true; if owed[what] == nil { owed[what] = send } }
        }
        await count()
        stuck = left && online
        return !left
    }

    /// What the trackers weren't told, once the account with its newer tokens was read. True when nothing is left.
    private func tellTrackers(_ app: AppModel) async -> Bool {
        var those: [Profile] = []
        for p in app.profiles { if await app.trackers.anyWaiting(p.syncId) { those.append(p) } else if await app.extras.lists.anyWaiting(p.syncId) { those.append(p) } }
        guard !those.isEmpty else { return true }
        if app.harbor.signedIn, app.accountRead <= opened, await !app.refreshAccount() { return false }
        var through = true
        for p in those {
            for t in [Tracker.trakt, .simkl] { await app.trackers.sendWaiting(p.syncId, t) }
            if await app.trackers.anyWaiting(p.syncId) { through = false }
            if await !app.extras.lists.sendWaiting(p.syncId) { through = false }
        }
        return through
    }

    /// Settings' Sync now: what waits goes out, and what other devices sent comes in.
    func syncNow() async {
        guard !pushing else { return }
        _ = await sendOnce(app)
        pushing = true
        let reached = await app.refreshAccount()
        pushing = false
        await count()
        if !reached { stuck = true } else if unsent == 0 { sentAt = nowMs() }
    }

    /// How the account's copy stands, the most pressing first (sync-read.ts).
    var standing: String {
        if stuck { return tr("Cloud sync couldn't finish. Your changes are saved here; try syncing again.") }
        if tooLarge > 0 { return tr("Some history or settings are too large to sync. What fits still syncs; the rest stays saved on this computer.") }
        if unsent > 0 { return unsent == 1 ? tr("1 change waiting to sync.") : tr("{n} changes waiting to sync.", ["n": unsent]) }
        if let sentAt { return tr("Sent to your account {when}.", ["when": ago(sentAt)]) }
        return tr("Changes sync automatically through your Harbor account.")
    }

    /// How many changes the account hasn't got.
    func count() async {
        var n = await waiting.all.count + app.pinsWaiting().count
        for p in app.profiles { n += await app.vault.waiting(p.syncId) }
        unsent = n
        tooLarge = await app.vault.leftBehind.values.reduce(0, +)
        sentAt = [sentAt, await app.vault.sentAt].compactMap { $0 }.max()
    }
}

extension PlaceNow {
    init(_ r: PlaybackRequest, _ ms: Int, _ whole: Int, t: Int) {
        self.init(id: r.title.id, type: r.title.type, name: r.title.name, poster: r.title.poster, videoId: r.videoId, offsetMs: ms, durationMs: whole, t: t)
    }
}
