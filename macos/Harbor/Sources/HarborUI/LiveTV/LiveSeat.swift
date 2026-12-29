import AppKit
import HarborKit
import Observation

/// The player while it shows a channel of a playlist: the channel before, the next in the list, the
/// guide over the picture, and what is done when a channel drops out (use-live-channel-overlay.ts,
/// use-auto-retry.ts, use-auto-end-exit.ts).
@MainActor
@Observable
final class LiveSeat {
    @ObservationIgnored private unowned let player: PlayerModel
    let live: LiveModel
    let browse: LiveBrowse
    private(set) var channel: LiveChannel
    private(set) var open = false
    /// It stayed away after every try.
    private(set) var dead = false
    /// Something of its own stands over the picture and the bars.
    var covers: Bool { open || dead }
    /// The channel the keys are going to, before it is asked for.
    private(set) var going: LiveChannel?

    /// The list the channel was picked from, which up and down walk through.
    @ObservationIgnored private var list: [LiveChannel]
    @ObservationIgnored private var before: [LiveChannel] = []
    @ObservationIgnored private var tries = 0
    @ObservationIgnored private var upSince: Date?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var hop: Task<Void, Never>?
    /// When the stream ended by itself, lately.
    @ObservationIgnored private var ends: [Date] = []

    init?(_ player: PlayerModel, _ r: PlaybackRequest) {
        guard r.isChannel, let live = player.appModel?.extras.live, let ch = live.channel(of: r) else { return nil }
        self.player = player; self.live = live; channel = ch
        browse = LiveBrowse(live, saves: "guideStyle", mode: live.shelf.choice("guideStyle") == "grid" ? .grid : .guide)
        list = live.neighbours(of: ch, in: live.page)
        live.seat = self
        live.appear()
    }

    func end() {
        waiting?.cancel(); hop?.cancel()
        live.disappear()
        live.over = nil
        if live.seat === self { live.seat = nil }
    }

    // MARK: Channels

    /// Another channel in place of this one.
    func go(to ch: LiveChannel, from: [LiveChannel]? = nil) {
        close()
        if let from { list = from }
        guard ch.id != channel.id || player.request.replay || dead else { return }
        if ch.id != channel.id, before.last?.id != channel.id { before.append(channel); if before.count > 12 { before.removeFirst() } }
        channel = ch
        live.played(ch)
        load(LiveModel.request(ch, now: live.guide?.now(ch, nowMs()).current))
    }

    /// Something that is over, from the provider's archive.
    func replay(_ ch: LiveChannel, _ r: PlaybackRequest) {
        close()
        if ch.id != channel.id { before.append(channel); if before.count > 12 { before.removeFirst() } }
        channel = ch
        load(r)
    }

    private func load(_ r: PlaybackRequest) {
        waiting?.cancel(); waiting = nil
        hop?.cancel(); going = nil
        tries = 0; upSince = nil; ends = []; dead = false
        player.load(r)
        player.activity()
    }

    var canStep: Bool { list.count > 1 }

    /// Up and down the list. A few quick presses are one change: every channel asked for on the way
    /// would take one of the few connections a provider allows.
    func step(_ by: Int) {
        guard canStep else { return }
        let at = (going ?? channel).id
        let i = list.firstIndex { $0.id == at } ?? (by > 0 ? -1 : 0)
        let to = list[(i + by + list.count) % list.count]
        going = to
        player.tools.say("tv", tr("Channel"), to.name)
        player.activity()
        hop?.cancel()
        hop = Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(450))) != nil, let self else { return }
            going = nil
            go(to: to)
        }
    }

    /// The channel watched before this one, and with the next press this one again.
    func previous() {
        var to = before.popLast()
        while let t = to, t.id == channel.id { to = before.popLast() }
        guard let to else { return }
        player.tools.say("arrow.uturn.backward", tr("Channel"), to.name)
        go(to: to)
    }

    var hasPrevious: Bool { before.contains { $0.id != channel.id } }

    // MARK: The guide over the picture

    func toggle() { open ? close() : show() }

    func show() {
        player.tools.closePanel()
        live.over = browse
        browse.query = ""
        let theirs = LiveBrowse.Pick.group(channel.group ?? "")
        let here = live.home?.channel(channel.id) != nil
        browse.pick = here && live.lineup?.counts[channel.group ?? ""] != nil ? theirs : live.favorites.isEmpty ? .all : .favorites
        browse.find()
        open = true
    }

    func close() {
        guard open else { return }
        open = false
        live.over = nil
        player.activity()
    }

    /// With the guide up its own views read the keys; the guide's key puts it away again.
    func key(_ e: NSEvent, _ action: PlayerAction?) -> Bool {
        guard e.type == .keyDown, !e.isARepeat else { return false }
        switch action {
        case .guide: close(); return true
        case .close: if browse.query.isEmpty { close() } else { browse.query = "" }; return true
        default: return false
        }
    }

    // MARK: Recording

    /// Its window is up.
    var recording = false
    var recorder: Recorder { live.app.extras.liveDesk.recorder }
    var canRecord: Bool { !player.request.replay }
    func toggleRecording() { if canRecord { recording.toggle(); player.tools.closePanel() } }

    // MARK: What is on

    /// The title's two lines: the channel, and what is on.
    var words: (String, String?) {
        if player.request.replay { return (player.request.title.name, "\(channel.name) · \(tr("Replay"))") }
        return (channel.name, programme.map { p in [p.title, LiveWords.left(p.endMs, live.now)].compactMap(\.self).joined(separator: " · ") } ?? channel.group)
    }

    var programme: Programme? { live.guide?.now(channel, live.now).current }

    /// How far behind what is sent now the picture is, in seconds; nil when it is as good as now.
    var behind: Int? {
        guard !player.request.replay, let d = player.state.duration, d > 0 else { return nil }
        let off = d - player.at - 12
        return off > 30 ? Int(off) : nil
    }

    func toEdge() { if let d = player.state.duration { player.go(to: max(0, d - 2)) } }

    // MARK: Dropping out

    func tick() {
        if player.state.started, player.current, player.failure == nil {
            if upSince == nil { upSince = Date() }
            // A channel that ran for a while has its tries again.
            else if tries > 0, let up = upSince, Date().timeIntervalSince(up) > 60 { tries = 0 }
        }
    }

    /// True when the seat sees to it: once more for a channel that never came up, twice for one that ran.
    func failed(_ status: Int?) -> Bool {
        guard !player.request.replay else { return false }
        if waiting != nil || dead { return true }
        let ran = player.cameUp
        guard tries < (ran ? 2 : 1), status.map({ $0 != 401 && $0 != 404 }) ?? true else {
            dead = true
            player.player.stop()
            return true
        }
        tries += 1
        log.notice("channel dropped out, try \(self.tries)")
        again(after: ran ? 4 : 1.5)
        return true
    }

    /// A live stream has no end: asked for again, unless it keeps ending at once.
    func ended() -> Bool {
        guard !player.request.replay else { return false }
        if waiting != nil || dead { return true }
        ends = ends.filter { Date().timeIntervalSince($0) < 15 }
        guard ends.count < 5 else { dead = true; return true }
        ends.append(Date())
        again(after: 1)
        return true
    }

    private func again(after s: Double) {
        waiting = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(s))) != nil, let self else { return }
            waiting = nil
            upSince = nil
            player.reopen()
        }
    }

    func retry() {
        tries = 0; ends = []; dead = false
        waiting?.cancel(); waiting = nil
        player.reopen()
    }
}
