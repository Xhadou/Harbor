import AppKit
import HarborKit
import HarborPlayer
import Observation

/// One of several channels that play side by side, in a small mpv of its own (multiview/cell.tsx).
@MainActor
@Observable
final class MultiTile: Identifiable {
    enum State { case loading, playing, retrying, offline }

    let id = UUID()
    let channel: LiveChannel
    private(set) var player: Player?
    private(set) var state = State.loading
    @ObservationIgnored private var tries = 0
    @ObservationIgnored private var watch: Task<Void, Never>?
    private static let waits = [2.5, 6]

    init(_ channel: LiveChannel) { self.channel = channel }

    func start(muted: Bool) {
        guard player == nil else { return }
        tries = 0
        open(muted: muted)
    }

    private func open(muted: Bool) {
        state = .loading
        let player = Player(PlayerConfiguration(extra: [
            ("mute", muted ? "yes" : "no"), ("sub-auto", "no"),
            // Four of these run at once: each keeps little.
            ("demuxer-max-bytes", "32MiB"), ("demuxer-max-back-bytes", "4MiB"), ("demuxer-readahead-secs", "12"), ("stream-buffer-size", "2MiB"),
        ]))
        for (k, v) in StreamSetup.options(StreamOpening(url: channel.url, headers: channel.headers, live: true, networkOnly: true)) { player.set(k, v) }
        SoundOutputs.shared.lead(player)
        player.count(as: .init(.live))
        player.load(channel.url)
        self.player = player
        watch = Task { [weak self] in
            // Since when nothing has come: ordinary buffering is no failure, silence is.
            var quiet: Date?, began = Date()
            while (try? await Task.sleep(for: .milliseconds(300))) != nil {
                guard let self else { return }
                let s = player.state
                if s.error != nil || s.ended { return failed() }
                if s.started, !s.waiting {
                    quiet = nil; began = Date()
                    if state != .playing { state = .playing; tries = 0 }
                } else if s.started {
                    if quiet == nil { quiet = Date() }
                    if Date().timeIntervalSince(quiet ?? Date()) > 12 { return failed() }
                } else if Date().timeIntervalSince(began) > 25 { return failed() }
            }
        }
    }

    private func failed() {
        let muted = player?.state.muted ?? true
        close()
        guard tries < Self.waits.count else { state = .offline; return }
        state = .retrying
        let wait = Self.waits[tries]
        tries += 1
        watch = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(wait))) != nil else { return }
            self?.open(muted: self?.quiet ?? muted)
        }
    }

    /// Whether it is to be silent, for when it comes back.
    @ObservationIgnored private var quiet: Bool?
    func mute(_ on: Bool) { quiet = on; player?.setMuted(on) }

    func close() {
        watch?.cancel(); watch = nil
        guard let gone = player else { return }
        player = nil
        gone.setMuted(true)
        Task { await gone.shutdown() }
    }
}

/// Up to four channels at once, with the sound of one (views/multiview.tsx).
@MainActor
@Observable
final class MultiDesk {
    let live: LiveModel
    var plan: MultiviewPlan { didSet { if plan != oldValue { settle() } } }
    private(set) var slots = [MultiTile?](repeating: nil, count: MultiviewPlan.slots)
    /// The tile that is heard; none after it was muted.
    private(set) var sound = 0
    /// The tile a channel is being picked for.
    var picking: Int?
    /// The tiles alone, without the bar over them.
    var bare = false
    private(set) var pool: ChannelPool?
    private(set) var poolLoading = false
    var noticeGone: Bool { didSet { live.app.store.set("1", for: Self.noticeKey) } }
    @ObservationIgnored private var gathering: Task<Void, Never>?
    private static let noticeKey = "harbor.multiview.banner-dismissed"

    init(_ live: LiveModel) {
        self.live = live
        plan = MultiviewPlan(live.app.store)
        noticeGone = live.app.store.string(Self.noticeKey) == "1"
    }

    var filled: Int { slots.count { $0 != nil } }

    func save() { plan.save(live.app.store) }

    /// Tiles the layout has no room for keep their channel and stop asking for it.
    private func settle() {
        for (i, t) in slots.enumerated() { if i < plan.layout.count { t?.start(muted: i != sound) } else { t?.close() } }
        if sound >= plan.layout.count { hear(slots.prefix(plan.layout.count).firstIndex { $0 != nil } ?? 0) }
    }

    func put(_ ch: LiveChannel, in i: Int) {
        let first = filled == 0
        slots[i]?.close()
        let t = MultiTile(ch)
        slots[i] = t
        if first { sound = i }
        t.start(muted: sound != i)
    }

    func close(_ i: Int) {
        slots[i]?.close()
        slots[i] = nil
        hear(MultiviewPlan.soundAfterClosing(i, sound: sound, filled: slots.map { $0 != nil }))
    }

    func retry(_ i: Int) {
        slots[i]?.close()
        slots[i]?.start(muted: sound != i)
    }

    /// `nil` for silence.
    func hear(_ i: Int?) {
        sound = i ?? -1
        for (j, t) in slots.enumerated() { t?.mute(j != sound) }
    }

    func clear() {
        for t in slots { t?.close() }
        slots = [MultiTile?](repeating: nil, count: MultiviewPlan.slots)
        sound = 0
    }

    func leave() {
        clear()
        gathering?.cancel()
        bare = false
        save()
    }

    // MARK: The channels to pick from

    /// Those of every playlist: the kept copies at once, newer ones as they come.
    func gather() {
        guard gathering == nil else { return }
        let sources = live.channelSources, library = live.library, container = live.container, relevance = live.relevance, shown = live.playlist
        poolLoading = true
        gathering = Task {
            var got: [String: LivePlaylist] = [:]
            var old: [PlaylistSource] = []
            for s in sources {
                if let p = shown, p.id == s.id { got[s.id] = p } else if let p = await library.kept(s) {
                    got[s.id] = p
                    if await !library.isFresh(p) { old.append(s) }
                } else { old.append(s) }
            }
            await made(sources, got, relevance)
            for s in old {
                guard !Task.isCancelled else { return }
                if let (p, _) = try? await library.fetch(s, container: container) { got[s.id] = p; await made(sources, got, relevance) }
            }
            poolLoading = false
        }
    }

    private func made(_ sources: [PlaylistSource], _ got: [String: LivePlaylist], _ relevance: GroupRelevance) async {
        let list = sources.compactMap { got[$0.id] }
        let p = await Task.detached(priority: .userInitiated) { ChannelPool(list, relevance: relevance) }.value
        if !Task.isCancelled { pool = p }
    }
}
