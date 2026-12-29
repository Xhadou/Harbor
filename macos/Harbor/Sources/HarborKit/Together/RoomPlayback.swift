import Observation

/// The player a room moves. On a television these go to the receiver.
@MainActor
public protocol RoomPlayer: AnyObject {
    var roomFilm: RoomFilm { get }
    /// What plays, once its length is known to be this file's.
    var roomSource: RoomSource? { get }
    /// Its first picture has been seen.
    var roomOpen: Bool { get }
    var roomAt: Double { get }
    /// Nought until known.
    var roomLength: Double { get }
    var roomPaused: Bool { get }
    var roomLoading: Bool { get }
    var roomAhead: Double { get }
    var roomSpeed: Double { get }
    var roomCasting: Bool { get }
    func roomRun()
    func roomRest()
    func roomGo(to seconds: Double)
    func roomSpeed(_ speed: Double)
    /// A speed on top of the viewer's own, to close a small gap; 1 is none.
    func roomNudge(_ factor: Double)
}

/// A watch party's hold on one player (use-room-sync.ts, use-room-host-sync.ts, use-lobby-gate.ts,
/// use-host-source.ts). Before the start everybody waits in the lobby. Then the host's playback is
/// the room's timeline: it says where it is whenever that changes and once a second, does what
/// guests ask, and holds for who is loading or dropped. A guest follows, closing small gaps by speed.
@MainActor
@Observable
public final class RoomPlayback {
    /// Someone else is here to watch with.
    public private(set) var inRoom = false
    public private(set) var isHost = false
    /// The lobby is behind us.
    public private(set) var begun = false
    /// When the start, or the going on, happens.
    public private(set) var countdownAt: Double?
    public private(set) var hostLoading = false
    /// Whom the host holds the room for.
    public private(set) var waitingFor: [String] = []
    /// Who has been loading for long, in the lobby.
    public private(set) var slow: Set<String> = []
    public private(set) var autoStartAt: Double?
    public private(set) var mayStartAlone = false
    /// The room watches something else.
    public private(set) var elsewhere: (title: String?, from: String)?
    public private(set) var notice: Notice?

    /// A passing line about what someone just did.
    public enum Notice: Hashable, Sendable {
        case did(name: String, RoomAction, to: Double?)
        case locked(name: String), unlocked(name: String)
        case onlyHost(name: String)
    }

    @ObservationIgnored public var settings: () -> RoomSettings
    @ObservationIgnored private let client: RoomClient
    @ObservationIgnored private let clock: RoomClock
    @ObservationIgnored private weak var player: RoomPlayer?
    @ObservationIgnored private var ended = false

    // What was true at the last look.
    @ObservationIgnored private var filmKey: String?
    @ObservationIgnored private var saidReady = false
    @ObservationIgnored private var lockSeen: Bool?

    // Guest
    @ObservationIgnored private var anchor: RoomAnchor?
    @ObservationIgnored private var catchingUp = false
    @ObservationIgnored private var appliedAt = 0.0
    @ObservationIgnored private var sample: RoomSync.Sample?
    @ObservationIgnored private var soughtAt = 0.0
    @ObservationIgnored private var factor = 1.0
    @ObservationIgnored private var aligned = false
    @ObservationIgnored private var causeSeen: Double??
    @ObservationIgnored private var heldForHost = false
    @ObservationIgnored private var saidLoading: Bool?
    @ObservationIgnored private var saidOffset = 0.0
    @ObservationIgnored private var offsetTry: (value: Double, since: Double)?
    @ObservationIgnored private var loadingSince: Double?
    @ObservationIgnored private var seeks: SeekLine!

    // Host
    @ObservationIgnored private var published: RoomAnchor?
    @ObservationIgnored private var publishedAt = 0.0
    @ObservationIgnored private var settling: (since: Double, probe: RoomAnchor)?
    @ObservationIgnored private var cause: RoomCause?
    @ObservationIgnored private var asked: (by: String, action: RoomAction, at: Double)?
    @ObservationIgnored private var lastSeek: (by: String, at: Double)?
    @ObservationIgnored private var causeId: Double
    @ObservationIgnored private var seekSeen: [String: Double] = [:]
    @ObservationIgnored private var seekAsked: (to: Double, from: String, timer: RoomTimer)?
    @ObservationIgnored private var seeded = false
    @ObservationIgnored private var seededSource: RoomSource?
    @ObservationIgnored private var wait = Wait()
    /// A guest who took over from a host that dropped doesn't wait for them.
    @ObservationIgnored private var skipDropped = false

    @ObservationIgnored private var startTimer: RoomTimer?
    @ObservationIgnored private var noticeTimer: RoomTimer?
    @ObservationIgnored private var autoTimer: RoomTimer?
    @ObservationIgnored private var autoOff = false
    @ObservationIgnored private var lobbySince: Double?
    @ObservationIgnored private var firstSeen: [String: Double] = [:]

    private struct Wait {
        var paused = false
        var pausedAt = 0.0
        var since: [String: Double] = [:]
        /// Already spent on each guest for this film, over all their stalls.
        var spent: [String: Double] = [:]
        var skipped: Set<String> = []
        var dropped: Set<String> = []
    }

    static let startCountdown = 1500.0, resumeCountdown = 600.0

    public init(client: RoomClient, player: RoomPlayer, clock: RoomClock? = nil, settings: @escaping () -> RoomSettings) {
        self.client = client
        self.player = player
        self.clock = clock ?? SystemRoomClock()
        self.settings = settings
        causeId = self.clock.now
        seeks = SeekLine(clock: self.clock) { [weak client] to, seq, at in client?.ask(.seek(to, seq: seq, at: at)) }
        look()
    }

    private var room: RoomSnapshot { client.snapshot }

    /// The player goes. A host that isn't only moving on to another film tells the room so.
    public func end(movingOn: Bool = false) {
        guard !ended else { return }
        if inRoom, !isHost, saidLoading == true || saidOffset != 0, room.knowsStatus { client.status(loading: false, offset: nil) }
        if room.joined, room.host == client.id, !movingOn {
            client.publish(RoomState(film: nil))
            client.hostLeaves()
            client.clearInvite()
        }
        if room.joined { client.ready(false) }
        ended = true
        client.set(playing: nil)
        cancelStart()
        nudge(1)
        for t in [noticeTimer, autoTimer, seekAsked?.timer] { t?.cancel() }
        seeks.stop()
    }

    // MARK: What the viewer does

    /// Whether the viewer's own play, pause or skip goes ahead here. A guest's is asked of the
    /// host instead, and before the start a host's play starts the room.
    public enum Verdict { case here, handled }

    public func wants(_ action: RoomAction, to seconds: Double? = nil) -> Verdict {
        guard inRoom, let player else { return .here }
        if isHost {
            if !begun { if action != .seek { start() }; return .handled }
            note(client.id, action)
            // Playing on during a countdown is an answer to it.
            if startTimer != nil, action == .pause { cancelStart() }
            return .here
        }
        // A television of the guest's own is theirs to move.
        if player.roomCasting { return .here }
        guard begun else { return .handled }
        if room.state?.hostOnly == true { say(.onlyHost(name: hostName)); return .handled }
        switch action {
        case .play: seeks.flush(); client.ask(.play)
        case .pause: seeks.flush(); client.ask(.pause)
        case .seek: if let seconds { seeks.push(seconds) }
        }
        return .handled
    }

    /// The host starts the room.
    public func start() {
        guard inRoom, isHost, !begun, let player else { return }
        begun = true
        endLobby()
        client.quiet(for: 0)
        // The timed start goes out before "started", so guests see it as they leave the lobby.
        countDown(from: max(0, player.roomAt), Self.startCountdown)
        client.start()
    }

    public func cancelAutoStart() { autoOff = true; look() }

    /// A guest tired of waiting for the host.
    public func startAlone() {
        aligned = true
        begun = true
        endLobby()
        player?.roomRun()
    }

    /// The host stops holding for whoever it holds for now.
    public func stopWaiting() {
        for id in wait.since.keys { wait.skipped.insert(id) }
        wait.dropped = []
        goOnAfterWait()
    }

    /// A guest goes on without the host that dropped, and takes over.
    public func keepWatching() {
        skipDropped = true
        client.claim(fresh: false)
        player?.roomRun()
    }

    public func dismissElsewhere() { elsewhere = nil }

    /// Someone else leads: speed, episodes and the like are theirs.
    public var follows: Bool { inRoom && !isHost }
    /// Nothing plays yet: everybody waits for the start.
    public var inLobby: Bool { inRoom && !begun }
    public func refuse() { say(.onlyHost(name: hostName)) }

    /// Why playback holds, in one line over the film.
    public enum Hold: Hashable, Sendable {
        case countdown(at: Double)
        case hostLoading(String), hostAway(String)
        case loading([String]), reconnecting([String])
    }

    public var hold: Hold? {
        guard inRoom, begun else { return nil }
        if let countdownAt { return .countdown(at: countdownAt) }
        let room = room, waits = room.state?.waitOnDrop == true
        if isHost {
            guard !waitingFor.isEmpty else { return nil }
            let names = waitingFor.compactMap { room.name($0) }
            let dropped = waitingFor.contains { id in room.people.first { $0.id == id }.map { $0.away || !$0.ready } ?? true }
            return dropped ? .reconnecting(names) : .loading(names)
        }
        if room.hostAway { return waits ? .hostAway(hostName) : nil }
        if hostLoading { return .hostLoading(hostName) }
        // Only while the room does hold: one it no longer waits for plays on.
        guard room.state?.playing == false else { return nil }
        let others = room.people.filter { $0.id != client.id }
        let away = others.filter(\.away).map(\.name)
        if waits, !away.isEmpty { return .reconnecting(away) }
        let loading = others.filter { room.loading.contains($0.id) }.map(\.name)
        return loading.isEmpty ? nil : .loading(loading)
    }

    // MARK: Looking around

    /// The room, the film or the player changed; also four times a second.
    public func look() {
        guard !ended, let player else { return }
        let now = clock.now, film = player.roomFilm.key
        let wasIn = inRoom, wasHost = isHost
        let isIn = room.joined && room.people.count >= 2
        let host = isIn && room.host == client.id
        let newFilm = film != filmKey
        if newFilm {
            filmKey = film
            client.set(playing: film)
            if isIn { begun = false }
            seeded = false
            autoOff = false
            firstSeen = [:]
            slow = []
            lobbySince = nil
            wait.since = [:]; wait.spent = [:]; wait.skipped = []
            elsewhere = nil
        }
        if newFilm || isIn != wasIn {
            saidReady = false
            // Someone alone in a room is ready too: the next to come sees it.
            if room.joined { client.ready(false) }
            catchingUp = false
            appliedAt = 0
            anchor = nil
            sample = nil
            soughtAt = 0
            aligned = false
            nudge(1)
            hostLoading = false
        }
        if newFilm || isIn != wasIn || host != wasHost {
            let counting = startTimer != nil
            published = nil
            cause = nil
            settling = nil
            cancelStart()
            // A countdown cut short because the last guest left still starts this player.
            if counting, !isIn { player.roomRun() }
            seekAsked?.timer.cancel()
            seekAsked = nil
        }
        if inRoom != isIn { inRoom = isIn }
        if isHost != host { isHost = host }
        if !isIn {
            // Alone or cut off for a moment is still past the lobby; only leaving the room is not.
            if begun, room.room == nil { begun = false }
            elsewhere = nil
            endWait(release: true)
            endLobby()
            lockSeen = nil
            return
        }
        if !saidReady, player.roomOpen, player.roomLength > 0 { saidReady = true; client.ready(true) }
        if !begun { lobby(now) }
        if begun { host ? hostTick(now) : guestTick(now) }
        if !host || !begun { endWait(release: true) }
        // Guests hear of the lock when it changes, and once when they start in a locked room.
        if !host, begun {
            if let s = room.state, s.film != nil, lockSeen != s.hostOnly {
                if s.hostOnly { say(.locked(name: hostName)) } else if lockSeen != nil { say(.unlocked(name: hostName)) }
                lockSeen = s.hostOnly
            }
        } else { lockSeen = nil }
    }

    private var hostName: String { room.name(room.host) ?? "" }

    private func say(_ n: Notice) {
        noticeTimer?.cancel()
        notice = n
        noticeTimer = clock.after(3000) { [weak self] in self?.notice = nil }
    }

    // MARK: The lobby

    private func lobby(_ now: Double) {
        guard let player else { return }
        if !isHost, room.started {
            begun = true
            endLobby()
            return
        }
        if !room.started {
            if player.roomOpen, !player.roomPaused { player.roomRest() }
            // Guests wait on the picture the host waits on.
            if !isHost, let s = room.state, s.film?.key == filmKey, !s.playing, s.updatedBy == room.host, player.roomOpen,
               abs(player.roomAt - s.position) > 1.5, now - soughtAt > 1500 {
                soughtAt = now
                player.roomGo(to: s.position)
            }
        } else if isHost, player.roomOpen, !player.roomPaused { player.roomRest() }
        if lobbySince == nil { lobbySince = now }
        guard isHost else {
            if !mayStartAlone, now - (lobbySince ?? now) >= 45_000 { mayStartAlone = true }
            return
        }
        seed(now)
        for id in room.people.map(\.id) where firstSeen[id] == nil { firstSeen[id] = now }
        let late = Set(room.people.filter { !$0.ready && now - (firstSeen[$0.id] ?? now) > 20_000 }.map(\.id))
        if late != slow { slow = late }
        let settings = settings()
        if settings.autoStart, !autoOff, room.people.allSatisfy(\.ready) {
            if autoTimer == nil {
                autoStartAt = now + 5000
                autoTimer = clock.after(5000) { [weak self] in self?.autoTimer = nil; self?.start() }
            }
        } else {
            autoTimer?.cancel()
            autoTimer = nil
            if autoStartAt != nil { autoStartAt = nil }
            if !settings.autoStart { autoOff = false }
        }
    }

    private func endLobby() {
        autoTimer?.cancel()
        autoTimer = nil
        lobbySince = nil
        if autoStartAt != nil { autoStartAt = nil }
        if mayStartAlone { mayStartAlone = false }
        if !slow.isEmpty { slow = [] }
    }

    /// Where the host's paused player stands and what it plays, for those who wait with it.
    private func seed(_ now: Double) {
        guard let player, player.roomLength > 0 else { return }
        let source = player.roomSource
        if seeded, source == seededSource { return }
        var at = player.roomAt
        // Back from a crash, the host returns to where it left the room and not to its own saved place.
        if !seeded, room.started, let s = room.state, s.updatedBy == client.id, s.film?.key == filmKey, abs(s.position - at) > 1.5 {
            at = s.position
            player.roomGo(to: at)
        }
        seeded = true
        seededSource = source
        client.publish(base(RoomAnchor(position: max(0, at), startedAt: now, rate: player.roomSpeed, playing: false), now))
    }

    // MARK: The host

    private func base(_ a: RoomAnchor, _ now: Double) -> RoomState {
        let s = settings()
        return RoomState(film: player?.roomFilm, position: a.position, playing: a.playing, speed: a.rate, source: player?.roomSource,
                         guestPick: s.guestsPick, buffering: a.buffering, sampledAt: now,
                         waitOnDrop: s.drop.waits(people: room.people.count, relay: room.relayVersion), hostOnly: s.hostOnly, cause: cause)
    }

    private func publish(_ a: RoomAnchor, _ now: Double, playAt: Double? = nil) {
        published = a
        publishedAt = now
        var s = base(a, now)
        s.playAt = playAt
        client.publish(s)
    }

    private func note(_ by: String, _ action: RoomAction) {
        asked = (by, action, clock.now)
        lastSeek = action == .seek ? (by, clock.now) : nil
    }

    /// Who the change now going out is owed to. One asked for long ago caused nothing.
    private func takeCause(_ actions: Set<RoomAction>, _ now: Double) -> RoomCause? {
        guard let a = asked, now - a.at <= 3000 else {
            asked = nil
            // Two quick skips can land as two jumps; the second is the same person's.
            guard let seek = lastSeek, actions.contains(.seek), now - seek.at <= 3000 else { return nil }
            causeId += 1
            return RoomCause(by: seek.by, action: .seek, id: causeId)
        }
        guard actions.contains(a.action) else { return nil }
        asked = nil
        causeId += 1
        return RoomCause(by: a.by, action: a.action, id: causeId)
    }

    private func hostTick(_ now: Double) {
        guard let player else { return }
        if !room.started { client.start() }
        waitTick(now)
        // During a countdown the anchor already says where playback will be.
        if let countdownAt, now < countdownAt { return }
        guard player.roomOpen, player.roomLength > 0, player.roomAt > 0 else { return }
        let loading = !player.roomPaused && player.roomLoading
        let current = RoomAnchor(position: player.roomAt, startedAt: now, rate: safeRate(player.roomSpeed), playing: !player.roomPaused && !loading, buffering: loading)
        switch RoomAnchor.change(published, current, at: now) {
        case .state:
            settling = nil
            // A skip often has to load first, and goes out with the waiting it causes.
            let skipped = RoomAnchor.jumped(published, current, at: now)
            cause = takeCause(skipped ? [.play, .pause, .seek] : [.play, .pause], now)
            publish(current, now)
        case .position:
            // Held arrow keys go out once, when they have come to rest.
            if let s = settling, abs(current.position - s.probe.at(now)) <= 0.5 { settling = (s.since, current) } else { settling = (now, current) }
            if now - settling!.since >= 300 {
                settling = nil
                cause = takeCause([.seek], now)
                publish(current, now)
            }
        case .none:
            settling = nil
            // Who paused rides along, so a late look at the room still shows it.
            if now - publishedAt >= 1000 { publish(current, now) }
        }
    }

    private func countDown(from position: Double, _ ms: Double) {
        guard let player else { return }
        cancelStart()
        let now = clock.now, at = now + ms
        countdownAt = at
        settling = nil
        cause = nil
        publish(RoomAnchor(position: position, startedAt: at, rate: safeRate(player.roomSpeed), playing: true), now, playAt: at)
        startTimer = clock.after(ms) { [weak self] in
            self?.startTimer = nil
            self?.countdownAt = nil
            self?.player?.roomRun()
        }
    }

    private func cancelStart() {
        startTimer?.cancel()
        startTimer = nil
        if countdownAt != nil { countdownAt = nil }
    }

    /// A guest asks.
    public func take(_ command: RoomCommand, from: String) {
        guard !ended, inRoom, isHost, begun, let player, !settings().hostOnly else { return }
        switch command {
        case .play:
            finishSeek()
            cancelStart()
            note(from, .play)
            player.roomRun()
            say(.did(name: room.name(from) ?? "", .play, to: nil))
        case .pause:
            finishSeek()
            cancelStart()
            note(from, .pause)
            player.roomRest()
            say(.did(name: room.name(from) ?? "", .pause, to: nil))
        case .seek(let to, let seq, _):
            if let seq {
                if let last = seekSeen[from], seq <= last { return }
                seekSeen[from] = seq
            }
            seekAsked?.timer.cancel()
            seekAsked = (to, from, clock.after(120) { [weak self] in self?.finishSeek() })
        }
        look()
    }

    private func finishSeek() {
        guard let s = seekAsked else { return }
        s.timer.cancel()
        seekAsked = nil
        guard inRoom, isHost, let player, player.roomLength > 0 else { return }
        note(s.from, .seek)
        player.roomGo(to: max(0, min(s.to, player.roomLength - 1)))
        say(.did(name: room.name(s.from) ?? "", .seek, to: s.to))
    }

    // MARK: The host holding for others

    /// Guests stuck loading, and, when the host wants that, those whose connection
    /// dropped, until they are back and have the film open.
    private func waitTick(_ now: Double) {
        guard let player, room.knowsStatus, !player.roomCasting else { return }
        let people = Dictionary(room.people.map { ($0.id, $0) }) { a, _ in a }
        if skipDropped {
            skipDropped = false
            for p in people.values where p.away { wait.since[p.id] = now; wait.skipped.insert(p.id) }
        }
        var limits: [String: Double] = [:]
        for id in room.loading where id != client.id && people[id].map({ !$0.away }) == true { limits[id] = 15_000 }
        if settings().drop.waits(people: room.people.count, relay: room.relayVersion) {
            for p in people.values where p.away && p.id != client.id { wait.dropped.insert(p.id); limits[p.id] = 150_000 }
        }
        for id in wait.dropped {
            guard let p = people[id] else { wait.dropped.remove(id); continue }
            if !p.away { if p.ready { wait.dropped.remove(id) } else { limits[id] = 150_000 } }
        }
        // Each guest has one allowance per film: whoever keeps stalling stops holding everyone up.
        for (id, at) in wait.since where limits[id] == nil {
            wait.spent[id, default: 0] += now - at
            wait.since[id] = nil
        }
        for id in wait.skipped.union(wait.spent.keys) where people[id] == nil { wait.skipped.remove(id); wait.spent[id] = nil }
        var holding: [String] = []
        for p in room.people {
            guard let limit = limits[p.id] else { continue }
            let since = wait.since[p.id] ?? now
            wait.since[p.id] = since
            if wait.spent[p.id, default: 0] + now - since > limit { wait.skipped.insert(p.id) }
            if !wait.skipped.contains(p.id) { holding.append(p.id) }
        }
        if wait.paused, !player.roomPaused, startTimer == nil, now - wait.pausedAt > 1500 {
            // The host pressed play during the wait: these guests are waited for no longer.
            wait.skipped.formUnion(holding)
            wait.paused = false
            waitingFor = []
            return
        }
        guard !holding.isEmpty else { return goOnAfterWait() }
        if !wait.paused, !player.roomPaused {
            wait.paused = true
            wait.pausedAt = now
            cancelStart()
            player.roomRest()
        }
        let shown = wait.paused ? holding : []
        if shown != waitingFor { waitingFor = shown }
    }

    private func goOnAfterWait() {
        guard wait.paused, let player else { return }
        wait.paused = false
        waitingFor = []
        countDown(from: max(0, player.roomAt), Self.resumeCountdown)
    }

    private func endWait(release: Bool) {
        // The room paused this player for a guest; with the room gone nobody else sets it going.
        if release, wait.paused, startTimer == nil, !ended { player?.roomRun() }
        if wait.paused { wait = Wait() }
        if !waitingFor.isEmpty { waitingFor = [] }
    }

    // MARK: The guest

    /// The host says where it is.
    public func take(_ s: RoomState) {
        guard !ended, let player, s.updatedBy != client.id else { return }
        look()
        guard inRoom, !isHost, let film = s.film else { return }
        guard film.key == filmKey else { elsewhere = (film.title, s.updatedBy); return }
        if elsewhere != nil { elsewhere = nil }
        // Before the start the lobby has the player, "Play without sync" included.
        guard room.started, begun, player.roomOpen, s.updatedAt >= appliedAt else { return }
        let now = clock.now
        guard aligned else { return align(s, now) }
        appliedAt = s.updatedAt
        // What the first state tells of happened before this viewer came.
        if causeSeen == nil || (s.cause != nil && s.cause?.id != causeSeen!) {
            if causeSeen != nil, let c = s.cause, c.by != client.id, now - (s.sampledAt ?? s.updatedAt) < 5000 {
                say(.did(name: room.name(c.by) ?? "", c.action, to: c.action == .seek ? s.position : nil))
            }
            causeSeen = .some(s.cause?.id)
        }
        var stalled = false
        if s.buffering == nil {
            let next = RoomSync.Sample(position: s.position, at: now, playing: s.playing)
            stalled = RoomSync.stalled(sample, next)
            if sample == nil || sample!.playing != next.playing || abs(next.position - sample!.position) >= RoomSync.stillWithin { sample = next }
        } else { sample = nil }
        let a = RoomAnchor(s, stalled: stalled)
        anchor = a
        if player.roomCasting { return followOnTelevision(a, now) }
        if abs(a.rate - player.roomSpeed) > 0.01 { player.roomSpeed(a.rate) }
        if a.playing, let at = s.playAt, at > now + 50 { return hold(for: a) }
        cancelStart()
        let loading = s.buffering == true || (s.playing && !a.playing)
        if loading != hostLoading { hostLoading = loading }

        let at = player.roomAt, playing = !player.roomPaused, length = player.roomLength
        if catchingUp {
            if abs(at - a.target(now, duration: length)) < RoomSync.jump, !playing || !caughtUp {
                if a.playing != playing { a.playing ? player.roomRun() : player.roomRest() }
                return
            }
            catchingUp = false
        }
        if !a.playing {
            // Everyone stops on the picture the host stopped on; the jump is made while paused.
            nudge(1)
            if playing { player.roomRest() }
            let to = a.at(now, duration: length)
            if abs(at - to) > RoomSync.pauseSnap, now - soughtAt > 400 { soughtAt = now; player.roomGo(to: to) }
            return
        }
        if !playing {
            if abs(a.at(now, duration: length) - at) > RoomSync.resumeSeek {
                player.roomGo(to: a.target(now, duration: length))
                soughtAt = now
            }
            player.roomRun()
            return
        }
        correct(a, now)
    }

    /// The first state a guest follows: to its place, whatever the player did before.
    private func align(_ s: RoomState, _ now: Double) {
        guard let player else { return }
        aligned = true
        causeSeen = .some(s.cause?.id)
        appliedAt = s.updatedAt
        let a = RoomAnchor(s)
        anchor = a
        if player.roomCasting { return followOnTelevision(a, now) }
        client.quiet(for: 1400)
        if abs(a.rate - player.roomSpeed) > 0.01 { player.roomSpeed(a.rate) }
        if a.playing, let at = s.playAt, at > now + 50 { return hold(for: a) }
        player.roomGo(to: a.target(now, duration: player.roomLength))
        soughtAt = now
        a.playing ? player.roomRun() : player.roomRest()
    }

    /// Enough read ahead to judge, or nothing more to read.
    private var caughtUp: Bool {
        guard let player else { return false }
        return player.roomAhead >= 2 || (player.roomLength > 0 && player.roomAt + player.roomAhead >= player.roomLength - 0.5)
    }

    /// Waits at the anchor's place and starts at its moment.
    private func hold(for a: RoomAnchor) {
        guard let player else { return }
        nudge(1)
        if hostLoading { hostLoading = false }
        if countdownAt == a.startedAt { return }
        cancelStart()
        if !player.roomPaused { player.roomRest() }
        if abs(player.roomAt - a.position) > RoomSync.pauseSnap { player.roomGo(to: a.position); soughtAt = clock.now }
        countdownAt = a.startedAt
        startTimer = clock.after(a.startedAt - clock.now) { [weak self] in
            self?.startTimer = nil
            self?.countdownAt = nil
            self?.player?.roomRun()
        }
    }

    private func correct(_ a: RoomAnchor, _ now: Double) {
        guard let player else { return }
        if player.roomLoading || now - soughtAt < 1500 { return nudge(1) }
        switch RoomSync.correct(gap: a.at(now, duration: player.roomLength) - player.roomAt, nudging: factor != 1) {
        case .none: nudge(1)
        case .nudge(let f): nudge(f)
        case .seek:
            nudge(1)
            player.roomGo(to: a.target(now, duration: player.roomLength))
            soughtAt = now
            catchingUp = true
        }
    }

    private func nudge(_ f: Double) {
        guard abs(f - factor) >= 0.002 || (f == 1 && factor != 1) else { return }
        factor = f
        player?.roomNudge(f)
    }

    /// A receiver is told to jump only for more than it would drift by itself.
    private func followOnTelevision(_ a: RoomAnchor, _ now: Double) {
        guard let player, now - soughtAt > 1500 else { return }
        let to = a.target(now, duration: player.roomLength)
        if abs(player.roomAt - to) > (a.playing ? 1.5 : 0.6) { soughtAt = now; player.roomGo(to: to) }
        if a.playing == player.roomPaused { a.playing ? player.roomRun() : player.roomRest() }
    }

    private func guestTick(_ now: Double) {
        guard let player else { return }
        // Loaded only now, or came in while the room was under way.
        if !aligned, player.roomOpen, let s = room.state, s.film?.key == filmKey, s.updatedBy != client.id { align(s, now) }
        // The host dropped and wants to be waited for: hold on this picture.
        let hold = room.hostAway && room.state?.waitOnDrop == true
        if hold != heldForHost {
            heldForHost = hold
            if hold, !player.roomPaused { player.roomRest() }
        }
        if !player.roomCasting, let anchor, startTimer == nil {
            if room.hostAway || !anchor.playing || player.roomPaused { nudge(1) }
            else if !catchingUp || caughtUp { catchingUp = false; correct(anchor, now) }
        }
        if room.knowsStatus, !player.roomCasting { report(now) }
    }

    /// Tells the room of loading that lasts, and of a distance from the host that holds.
    private func report(_ now: Double) {
        guard let player else { return }
        var offset: Double?
        if room.social {
            if let anchor, startTimer == nil, !player.roomLoading, now - soughtAt >= 1500 {
                let value = RoomSync.reported(player.roomAt - anchor.at(now, duration: player.roomLength))
                if value == saidOffset { offsetTry = nil }
                else if offsetTry?.value != value { offsetTry = (value, now) }
                else if now - offsetTry!.since >= 1500 { offset = value }
            } else { offsetTry = nil }
        }
        var loading = saidLoading
        if player.roomLoading, !player.roomPaused {
            loadingSince = loadingSince ?? now
            if now - loadingSince! >= 1000 { loading = true }
        } else {
            loadingSince = nil
            if saidLoading == true, caughtUp { loading = false }
        }
        if let offset { saidOffset = offset; offsetTry = nil }
        if (loading != nil && loading != saidLoading) || offset != nil {
            saidLoading = loading ?? false
            client.status(loading: saidLoading!, offset: room.social ? saidOffset : nil)
        }
    }
}

/// Skips on their way to the host: at most one every quarter of a second, the last always.
@MainActor
final class SeekLine {
    private let clock: RoomClock
    private let send: (Double, Double, Double) -> Void
    private var number: Double
    private var pending: Double?
    private var timer: RoomTimer?

    init(clock: RoomClock, send: @escaping (Double, Double, Double) -> Void) { self.clock = clock; self.send = send; number = clock.now }

    func push(_ to: Double) {
        pending = to
        if timer == nil { fire() }
    }

    private func fire() {
        guard let to = pending else { timer = nil; return }
        pending = nil
        number += 1
        send(to, number, clock.now)
        timer = clock.after(250) { [weak self] in self?.timer = nil; self?.fire() }
    }

    func flush() {
        timer?.cancel()
        timer = nil
        guard pending != nil else { return }
        fire()
    }

    func stop() { timer?.cancel(); timer = nil; pending = nil }
}
