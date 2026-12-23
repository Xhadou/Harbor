import AppKit
import HarborKit
import Observation
import SwiftUI

/// The account's place among other people: how it can be reached, what it is told, and what its page
/// says of it (use-notification-center.ts, idle-away.ts, watch-presence.ts, use-activity-sync.ts).
/// Every profile but a child's is told things; only the primary's viewing is.
@MainActor
@Observable
final class SocialDesk {
    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored let service: Social
    private(set) var notes: [SocialNote] = []
    private(set) var requests: [FriendRequest] = []
    private(set) var loaded = false
    /// How the viewer said they can be reached; away by itself after a while doesn't change it.
    private(set) var picked: Presence
    private(set) var resting = false
    /// The viewer's standing with people, as far as it changed here: other pages follow it.
    var standing: [String: FriendStatus] = [:]
    /// Grows when the account's page or friends were changed: a page that shows them reads them again.
    var edited = 0
    /// A collection somebody sent, being looked at.
    var received: SentCollection?

    @ObservationIgnored private var dismissed: [String]
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private var askedAt = 0
    @ObservationIgnored private var quietUntil = 0
    @ObservationIgnored private var telling: Task<Void, Never>?
    @ObservationIgnored private var presenceTask: Task<Void, Never>?
    @ObservationIgnored private var watching: NowWatching?
    @ObservationIgnored private var playing = false
    @ObservationIgnored private var gate = WatchingGate()
    @ObservationIgnored private var watchTask: Task<Void, Never>?
    @ObservationIgnored private var lastTold: [ActivityTold]?
    @ObservationIgnored private var watchedTask: Task<Void, Never>?

    private static let presenceKey = "harbor.presence.status", dismissedKey = "harbor.nc.dismissed.v1"
    private static let restAfter = 15.0 * 60

    init(app: AppModel) {
        self.app = app
        service = Social(app.harbor)
        picked = app.store.string(Self.presenceKey).flatMap(Presence.init(rawValue:)) ?? .online
        dismissed = app.store.string(Self.dismissedKey).flatMap { try? JSON(parsing: $0) }?.array?.compactMap(\.text) ?? []
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.back() }
        }
    }

    /// Whether the profile has anything to do with other people.
    var on: Bool { app.active?.kid == false && app.harbor.signedIn }
    var handle: String? { on ? app.harbor.username : nil }
    /// The page is the account's, and so the primary profile's.
    var hasPage: Bool { on && app.isMain && handle != nil }
    var presence: Presence { resting && picked == .online ? .away : picked }
    var unseen: Int { notes.count { !$0.read } + requests.count }

    func turn(to p: Profile?) {
        asking?.cancel(); telling?.cancel(); watchTask?.cancel(); watchedTask?.cancel()
        withAnimation(Motion.quick) { notes = []; requests = []; loaded = false }
        standing = [:]; received = nil; askedAt = 0; quietUntil = 0; lastTold = nil; watching = nil; gate = WatchingGate()
        guard let p, !p.kid else { return }
        asking = Task { [weak self] in
            // Home first.
            try? await Task.sleep(for: .seconds(4))
            while !Task.isCancelled {
                await self?.turnOver()
                try? await Task.sleep(for: .seconds(60))
            }
        }
        if p.isPrimary {
            telling = Task { [weak self] in
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled else { return }
                self?.sayPresence()
                await self?.tellPicture()
                await self?.tellWatched()
            }
        }
    }

    // MARK: What the viewer is told

    private var interval: Int { NSApp.isActive ? 2 * 60_000 : 10 * 60_000 }

    private func turnOver() async {
        rest()
        // A little early counts: the minute's beat never lands exactly.
        if nowMs() - askedAt >= interval - 5_000 { await ask() }
    }

    private func back() {
        rest()
        if on, askedAt > 0, nowMs() - askedAt >= interval { Task { await ask() } }
    }

    func ask() async {
        guard on, nowMs() >= quietUntil, let id = app.active?.syncId else { return }
        askedAt = nowMs()
        do {
            let n = try await service.news(active: NSApp.isActive)
            guard app.active?.syncId == id else { return }
            withAnimation(Motion.quick) {
                notes = n.notes.filter { !dismissed.contains($0.id) }
                requests = n.requests
                loaded = true
            }
        } catch SocialFailure.tooMany(let ms) { quietUntil = nowMs() + ms } catch {}
    }

    func markRead() {
        guard notes.contains(where: { !$0.read }) else { return }
        withAnimation(Motion.quick) { for i in notes.indices { notes[i].read = true } }
        Task { try? await service.markRead() }
    }

    func dismiss(_ gone: [SocialNote]) {
        let ids = Set(gone.map(\.id))
        dismissed = (dismissed + gone.map(\.id)).suffix(500)
        app.store.set(JSON.array(dismissed.map(JSON.string)).serialized, for: Self.dismissedKey)
        withAnimation(Motion.quick) { notes.removeAll { ids.contains($0.id) } }
    }

    /// Answers a request; it stands again when that didn't reach the service.
    func answer(_ r: FriendRequest, yes: Bool) {
        let before = requests
        withAnimation(Motion.quick) { requests.removeAll { $0.id == r.id } }
        Task {
            do {
                if yes { try await service.accept(r.id) } else { try await service.decline(r.id) }
                standing[r.from.handle.lowercased()] = yes ? .friends : FriendStatus.none
            } catch {
                withAnimation(Motion.quick) { requests = before }
                app.say(tr("Something went wrong. Try again."), "exclamationmark.triangle")
            }
        }
    }

    func open(_ n: SocialNote) {
        guard n.kind == "collection-share", let id = n.target else { return }
        Task {
            do { let c = try await service.sent(id); withAnimation(Motion.quick) { received = c } } catch SocialFailure.missing {
                app.say(tr("This collection is no longer available."), "exclamationmark.triangle")
                dismiss([n])
            } catch { app.say(tr("Something went wrong. Try again."), "exclamationmark.triangle") }
        }
    }

    // MARK: How the viewer can be reached

    func pick(_ p: Presence) {
        guard p != picked || resting else { return }
        withAnimation(Motion.quick) { picked = p; resting = false }
        app.store.set(p.rawValue, for: Self.presenceKey)
        sayPresence()
    }

    /// Away once nothing was touched for a quarter of an hour and nothing plays; back with the first touch.
    private func rest() {
        guard hasPage else { return }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        let now = picked == .online && idle >= Self.restAfter && !playing
        guard now != resting else { return }
        withAnimation(Motion.quick) { resting = now }
        sayPresence()
    }

    private func sayPresence() {
        guard hasPage else { return }
        presenceTask?.cancel()
        presenceTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                var e = Social.Edit()
                e.presence(presence)
                do { try await service.edit(e); return } catch SocialFailure.tooMany(let ms) { try? await Task.sleep(for: .milliseconds(ms)) } catch { return }
            }
        }
    }

    // MARK: What is playing

    /// From the player's tick.
    func follow(_ model: PlayerModel) {
        let r = model.request
        playing = model.current
        guard app.flag("shareWatchPresence"), hasPage, !r.fromPlaylist, model.current, let length = model.state.duration else { return forget() }
        var w = NowWatching()
        let party = app.extras.party
        w.party = party.shared
        w.partySize = party.shared ? party.people.count : nil
        w.title = r.title.name; w.metaId = r.title.id; w.metaType = r.title.type; w.poster = r.title.poster
        w.sub = r.episode.map { "S\($0.season) E\($0.episode)" }
        w.paused = model.resting
        w.duration = Int(length); w.position = Int(model.at); w.positionAt = nowMs()
        w.startedAt = watching?.metaId == w.metaId && watching?.sub == w.sub ? watching?.startedAt : nowMs()
        watching = w
        settle()
    }

    func stopped() { playing = false; forget() }

    private func forget() {
        guard watching != nil else { return }
        watching = nil
        settle()
    }

    /// A burst of changes is told once.
    private func settle() {
        guard watchTask == nil else { return }
        watchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(2500))
            await self?.tellWatching()
        }
    }

    private func tellWatching() async {
        watchTask = nil
        guard hasPage, gate.check(watching, now: nowMs()) else { return }
        var e = Social.Edit()
        e.watching(watching)
        do { try await service.edit(e) } catch SocialFailure.tooMany(let ms) { gate.failed(retryAfter: ms, now: nowMs()) } catch { gate.failed(retryAfter: nil, now: nowMs()) }
        // The last word is that nothing plays: nothing would ask again after it.
        if watching == nil, gate.wait(now: nowMs()) > 0 {
            try? await Task.sleep(for: .milliseconds(gate.wait(now: nowMs())))
            if watching == nil { settle() }
        }
    }

    // MARK: What was watched

    /// The history changed: a moment later the page is told of it.
    func watchedChanged() {
        guard hasPage, app.active?.isPrimary == true else { return }
        watchedTask?.cancel()
        watchedTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(2500))
            if !Task.isCancelled { await self?.tellWatched() }
        }
    }

    /// What this device knows was watched.
    func counts() async -> WatchedCounts? {
        guard let p = app.active, p.isPrimary else { return nil }
        let places = await app.vault.privatePlaces(p.syncId), marks = await app.vault.watchedMarks(p.syncId)
        return WatchedCounts.of(library: app.library, marks: marks, places: places)
    }

    private func tellWatched() async {
        guard hasPage, let b = app.browse, let handle else { return }
        if b.libraryState != .ready { await b.loadLibrary() }
        guard b.libraryState == .ready, app.browse === b else { return }
        let list = ActivityTold.of(b.library.history)
        if !list.isEmpty, !(lastTold.map { ActivityTold.same($0, list) } ?? false), (try? await service.tell(list)) != nil { lastTold = list }
        guard let mine = await counts(), let page = try? await service.profile(handle) else { return }
        let all = mine.atLeast(page.counts)
        if all != page.counts { try? await service.tell(all) }
    }

    /// The primary profile's picture is the account's as well.
    private func tellPicture() async {
        guard let p = app.active, p.isPrimary, let id = app.harbor.accountId else { return }
        let key = "harbor.avatar-synced." + id, mark = p.avatar.map(Self.mark) ?? "none", before = app.store.string(key)
        guard before != mark else { return }
        guard let address = p.avatar else {
            if before != nil, (try? await service.removePicture()) != nil { app.store.set("none", for: key) }
            return
        }
        guard let data = await Self.picture(address), (try? await service.setPicture(data, type: "image/jpeg")) != nil else { return }
        app.store.set(mark, for: key)
    }

    func pictureChanged() { if hasPage { Task { await tellPicture() } } }

    /// As the released app marks a picture it has sent (avatar-sync.ts).
    static func mark(_ s: String) -> String {
        var h: Int32 = 5381
        for c in s.utf16 { h = (h << 5) &+ h &+ Int32(c) }
        return String(UInt32(bitPattern: h), radix: 36)
    }

    private static func picture(_ address: String) async -> Data? {
        let from: NSImage? = if let b = BundledAvatars.image(address) { b } else if address.hasPrefix("https://"), let u = URL(string: address), let (d, _) = try? await URLSession.shared.data(from: u) { NSImage(data: d) } else { nil }
        guard let image = from?.cgImage(forProposedRect: nil, context: nil, hints: nil), image.width > 0, image.height > 0,
              let c = CGContext(data: nil, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        let scale = max(256 / CGFloat(image.width), 256 / CGFloat(image.height)), w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
        c.draw(image, in: CGRect(x: (256 - w) / 2, y: (256 - h) / 2, width: w, height: h))
        return c.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .jpeg, properties: [.compressionFactor: 0.88]) }
    }
}
