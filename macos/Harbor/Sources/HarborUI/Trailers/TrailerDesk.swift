import AppKit
import Foundation
import HarborEngine
import HarborKit
import HarborPlayer
import Observation

/// What a trailer plays from: an address with its headers, or a saved file.
struct TrailerFeed: Equatable, Sendable {
    var url: String
    var audio: String?
    var headers: [String: String] = [:]
}

/// Finds a title's trailers and where they play from (src/lib/trailer.ts). Shared by Home, the
/// title pages and the trailer screen, so an address is asked for once.
@MainActor
final class TrailerDesk {
    unowned let app: AppModel
    let sound: HeroSound
    private let tmdb = Tmdb()
    private var ids: [String: [String]] = [:]
    private var feeds: [String: (until: Date, feed: TrailerFeed)] = [:]
    private var saved: [String: TrailerFeed] = [:]
    private var making: [String: Task<TrailerFeed?, Never>] = [:]
    private var gate: (profile: String, gate: KidsGate)?
    /// Where Home's trailer of a title stopped, and the ones seen to their end.
    var places: [String: Double] = [:]
    var ended: Set<String> = []

    init(app: AppModel) {
        self.app = app
        sound = HeroSound(app.store)
    }

    /// `HARBOR_DEV_TRAILER`: a file that stands for every trailer. A test run without it has none:
    /// it never asks YouTube.
    private var stand: String? { app.environment["HARBOR_DEV_TRAILER"] }
    private var isolated: Bool { app.environment["HARBOR_DEV_ISOLATED"] != nil }

    /// The title's trailers on YouTube, best first (the addon's own before TMDB's with `addonFirst`); none for a kid whose age the title isn't for.
    func candidates(_ ref: TitleRef, meta known: Meta? = nil, addonFirst: Bool = false) async -> [String] {
        guard let p = app.active, Engine.isBuilt else { return [] }
        let key = "\(p.syncId)|\(ref.id)|\(addonFirst)"
        if let hit = ids[key] { return hit }
        if stand != nil, !p.kid { return ["test"] }
        let tmdbKey = await app.tmdbKey()
        if p.kid {
            guard let tmdbKey else { return [] }
            if gate?.profile != p.syncId { gate = (p.syncId, KidsGate(tmdb: TmdbBrowse(key: tmdbKey), viewer: Viewer(p))) }
            guard let gate, await gate.gate.allows(id: ref.id, type: ref.type) else { return [] }
        }
        var meta = known
        if meta == nil { meta = try? await app.meta(ref) }
        let own = meta?.trailerStreams.map(\.ytId) ?? []
        var clips: [String] = []
        if let tmdbKey { clips = TrailerRules.ids(await tmdb.videos(tmdbKey, meta ?? Meta(id: ref.id, type: ref.type))) }
        let found = !addonFirst && (ref.id.hasPrefix("tmdb:") || known != nil) ? TrailerRules.merge(clips, own) : TrailerRules.merge(own, clips)
        if meta != nil || !found.isEmpty { ids[key] = found }
        return found
    }

    /// The first of these that plays, as a live address; a saved file when there is none.
    func feed(_ candidates: [String]) async -> TrailerFeed? {
        for id in candidates {
            if Task.isCancelled { return nil }
            if let f = await live(id) { return f }
            if Task.isCancelled { return nil }
            if let f = await file(id, setting: "autoplayTrailerQuality") { return f }
        }
        return nil
    }

    /// The trailer screen plays saved files, which can be moved about in.
    func film(_ candidates: [String]) async -> TrailerFeed? {
        for id in candidates {
            if Task.isCancelled { return nil }
            if let f = await file(id, setting: "trailerQuality") { return f }
        }
        return nil
    }

    /// Its button is pointed at: the file is had by the time it is pressed (trailer-prefetch).
    func warm(_ candidates: [String]) { if stand == nil, let id = candidates.first { Task { _ = await file(id, setting: "trailerQuality") } } }

    private func quality(_ setting: String) -> Trailers.Quality {
        Trailers.Quality(rawValue: TrailerRules.quality(app.settings?[setting]?.string)) ?? .p720
    }

    private func live(_ id: String) async -> TrailerFeed? {
        if let stand { return TrailerFeed(url: stand) }
        guard !isolated, let engine = app.extras.engine() else { return nil }
        let q = quality("autoplayTrailerQuality"), key = "\(id):\(q.rawValue)"
        if let hit = feeds[key], hit.until > Date() { return hit.feed }
        guard let s = try? await engine.trailers.resolve(id, quality: q) else { return nil }
        let feed = TrailerFeed(url: s.url, audio: s.audioURL, headers: s.headers)
        feeds[key] = (TrailerRules.expiry([s.url] + (s.audioURL.map { [$0] } ?? []), now: Date()), feed)
        if feeds.count > 64 { feeds = feeds.filter { $0.value.until > Date() } }
        return feed
    }

    private func file(_ id: String, setting: String) async -> TrailerFeed? {
        if let stand { return TrailerFeed(url: stand) }
        guard !isolated, let engine = app.extras.engine() else { return nil }
        let q = quality(setting), key = "\(id):\(q.rawValue)"
        if let hit = saved[key], FileManager.default.fileExists(atPath: hit.url) { return hit }
        // The screen that opens waits for what pointing at its button began.
        let task = making[key] ?? Task { (try? await engine.trailers.save(id, quality: q)).map { TrailerFeed(url: $0.filePath) } }
        making[key] = task
        let feed = await task.value
        making[key] = nil
        if let feed { saved[key] = feed }
        return feed
    }

    func watchOnline(_ id: String) -> URL? { URL(string: "https://www.youtube.com/watch?v=\(id)") }
}

extension AppModel {
    /// The profile's own TMDB key, else the primary's.
    func tmdbKey() async -> String? {
        guard let p = active else { return nil }
        if let own = await vault.sealedSetting(p.syncId, "tmdbKey"), !own.isEmpty { return own }
        guard let first = profiles.first(where: \.isPrimary), first.syncId != p.syncId else { return nil }
        return await vault.sealedSetting(first.syncId, "tmdbKey").flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// One trailer playing: a small mpv of its own, made when there is something to play and gone when
/// it is no longer seen.
@MainActor
@Observable
final class TrailerReel {
    private(set) var player: Player?
    /// There is a picture to show.
    private(set) var ready = false
    private(set) var ended = false
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var fronts: [any NSObjectProtocol] = []
    @ObservationIgnored private var away = false
    /// Its place on the page gives way to something for now.
    @ObservationIgnored var held = false { didSet { if held != oldValue { settle() } } }

    /// One that plays by itself is still and silent while another app is in front; one that was asked for goes on.
    init(goesOn: Bool = false) {
        guard !goesOn else { return }
        away = !NSApplication.shared.isActive
        for (name, gone) in [(NSApplication.didResignActiveNotification, true), (NSApplication.didBecomeActiveNotification, false)] {
            fronts.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.away = gone; self?.settle() }
            })
        }
    }

    isolated deinit { fronts.forEach(NotificationCenter.default.removeObserver) }

    private func settle() {
        guard let player, !ended else { return }
        if held || away { player.pause() } else { player.play() }
    }

    var state: PlayerState? { player?.state }

    /// `fill` covers its place, cutting the edges off. A nil `start` skips the ratings card.
    func play(_ feed: TrailerFeed, start: Double?, loop: Bool, muted: Bool, volume: Double = 1, fill: Bool, onEnd: (() -> Void)? = nil) {
        close()
        var c = PlayerConfiguration()
        c.extra = [
            ("panscan", fill ? "1.0" : "0"), ("video-zoom", fill ? TrailerRules.barsZoom : "0"), ("mute", muted ? "yes" : "no"), ("volume", "\(volume * 100)"),
            ("demuxer-max-bytes", "48MiB"), ("demuxer-max-back-bytes", "16MiB"), ("sub-auto", "no"), ("keep-open", loop ? "no" : "yes"),
        ]
        let player = Player(c)
        self.player = player
        ended = false
        let state = player.state
        player.command(["loadfile", feed.url, "replace", "-1",
                        TrailerRules.options(start: start ?? TrailerRules.leadIn, audio: feed.audio, headers: feed.headers, loop: loop)])
        settle()
        watch = Task { [weak self] in
            var placed = start != nil
            while !Task.isCancelled {
                if !placed, let d = state.duration, d > 0 {
                    placed = true
                    if TrailerRules.start(duration: d) == 0 { player.seek(to: 0) }
                }
                if placed, let self, !ready, state.started, !state.waiting, state.videoWidth != nil { ready = true }
                if !loop, let d = state.duration, d > 1, state.position >= d - 0.25 {
                    self?.ended = true
                    onEnd?()
                    return
                }
                if state.error != nil { return }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
    }

    func again() {
        guard let player else { return }
        ended = false
        player.seek(to: 0)
        settle()
    }

    func close() {
        watch?.cancel()
        watch = nil
        ready = false
        guard let gone = player else { return }
        // It plays on, silent, while it fades: a still layer loses its picture when its page goes.
        gone.setMuted(true)
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            if player === gone { player = nil }
            await gone.shutdown()
        }
    }
}
