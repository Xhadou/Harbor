import Foundation
import Observation

/// The moment and the timers a room runs on, so tests can run them by hand.
@MainActor
public protocol RoomClock: AnyObject {
    /// Milliseconds since 1970.
    var now: Double { get }
    func after(_ ms: Double, _ work: @escaping @MainActor () -> Void) -> RoomTimer
}

@MainActor
public final class RoomTimer {
    private var stop: (() -> Void)?
    init(_ stop: @escaping () -> Void) { self.stop = stop }
    func cancel() { stop?(); stop = nil }
}

@MainActor
public final class SystemRoomClock: RoomClock {
    public init() {}
    public var now: Double { Date().timeIntervalSince1970 * 1000 }
    public func after(_ ms: Double, _ work: @escaping @MainActor () -> Void) -> RoomTimer {
        let task = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(max(0, ms)), tolerance: .milliseconds(1))
            if !Task.isCancelled { work() }
        }
        return RoomTimer { task.cancel() }
    }
}

/// A connection to the relay.
@MainActor
public protocol RoomSocket: AnyObject {
    func open(opened: @escaping @MainActor () -> Void, heard: @escaping @MainActor (String) -> Void, closed: @escaping @MainActor () -> Void)
    func send(_ text: String)
    /// Everything sent before goes out first.
    func close()
}

/// The room as the relay last described it.
public struct RoomSnapshot: Hashable, Sendable {
    public enum Phase: Hashable, Sendable { case off, connecting, joined, failed(RoomFailure) }
    public var phase = Phase.off
    public var room: String?
    public var people: [RoomPerson] = []
    public var state: RoomState?
    public var host: String?
    public var started = false
    public var relayVersion: Int?
    /// Who said they are loading, and how far from the host each is.
    public var loading: Set<String> = []
    public var offsets: [String: Double] = [:]
    public var hostAway = false
    public init() {}

    public var joined: Bool { phase == .joined }
    public func name(_ id: String?) -> String? { people.first { $0.id == id }?.name }
    public var knowsStatus: Bool { (relayVersion ?? 0) >= RoomProtocol.statusRelay }
    public var social: Bool { (relayVersion ?? 0) >= RoomProtocol.socialRelay }
}

public enum RoomFailure: Hashable, Sendable {
    /// Its daily allowance is used up; for certain, or most likely.
    case overLimit, refused
    case answered(Int)
    case unreachable
    /// What the relay itself said.
    case said(String)
}

public enum RoomEvent: Sendable {
    case state(RoomState)
    case command(from: String, RoomCommand)
    case chat(RoomMessage)
    case reaction(from: String, name: String, String)
    case invite(from: String, name: String, RoomInvite)
    case hostLeaving(from: String, name: String)
    case summons(from: String, name: String, RoomSummons)
    case left(RoomPerson)
    case presence(from: String, at: Double, RoomPlace?)
    case pen(from: String, name: String, RoomPen)
    case pointer(RoomPointer)
}

/// One place in a room on the relay (client.ts): joins, keeps the connection alive, comes back
/// after a drop, turns the relay's times into this Mac's, and passes on what the room says.
@MainActor
@Observable
public final class RoomClient {
    public private(set) var snapshot = RoomSnapshot()
    @ObservationIgnored public var heard: ((RoomEvent) -> Void)?

    @ObservationIgnored public let relay: String
    @ObservationIgnored public let id: String
    @ObservationIgnored private let clock: RoomClock
    @ObservationIgnored private let makeSocket: @MainActor (URL) -> RoomSocket
    @ObservationIgnored private let diagnose: @MainActor (String) async -> RoomFailure

    @ObservationIgnored private var name: String
    @ObservationIgnored private var givenName: String
    @ObservationIgnored private var avatar: String?
    @ObservationIgnored private var color: String?
    @ObservationIgnored private var renames = 0

    @ObservationIgnored private var socket: RoomSocket?
    @ObservationIgnored private var isOpen = false
    @ObservationIgnored private var room: String?
    @ObservationIgnored private var waitingToSend: [JSON] = []
    @ObservationIgnored private var lastCommand: (command: RoomCommand, at: Double)?
    @ObservationIgnored private var lastInvite: RoomInvite?
    @ObservationIgnored private var claimed = false
    @ObservationIgnored private var playing: String?

    @ObservationIgnored private var pings: RoomTimer?
    @ObservationIgnored private var reconnecting: RoomTimer?
    @ObservationIgnored private var watchdog: RoomTimer?
    @ObservationIgnored private var renaming: RoomTimer?
    @ObservationIgnored private var tries = 0
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var everJoined = false
    @ObservationIgnored private var joinedNow = false
    @ObservationIgnored private var resolved = false
    @ObservationIgnored private var over = false

    /// The relay's clock less this Mac's.
    @ObservationIgnored private var offset: Double?
    @ObservationIgnored private var measured = false
    @ObservationIgnored private var pingedAt = 0.0
    @ObservationIgnored private var heardAt = 0.0

    /// While a jump settles, what the host says is held back; only the newest is kept.
    @ObservationIgnored private var quietUntil = 0.0
    @ObservationIgnored private var held: RoomState?
    @ObservationIgnored private var letGo: RoomTimer?

    public init(relay: String, id: String, name: String, avatar: String? = nil, color: String? = nil, clock: RoomClock? = nil,
                socket: @escaping @MainActor (URL) -> RoomSocket, diagnose: @escaping @MainActor (String) async -> RoomFailure) {
        self.relay = relay; self.id = id; self.name = name; givenName = name
        self.avatar = Self.shareable(avatar); self.color = color
        self.clock = clock ?? SystemRoomClock()
        makeSocket = socket
        self.diagnose = diagnose
    }

    /// The relay takes pictures up to its first frame's size, and only ones others can open.
    static func shareable(_ avatar: String?) -> String? {
        guard let a = avatar, a.utf8.count <= 590_000, a.hasPrefix("data:") || a.lowercased().hasPrefix("http") else { return nil }
        return a
    }

    // MARK: Coming and going

    public func join(_ code: String) {
        if isOpen, let room, room != code { sendNow(message("leave")) }
        cleanUp()
        forgetRoom()
        room = code
        everJoined = false
        failures = 0
        over = false
        snapshot = RoomSnapshot()
        snapshot.phase = .connecting
        snapshot.room = code
        connect()
    }

    public func leave() {
        if isOpen, room != nil { sendNow(message("leave")) }
        cleanUp()
        forgetRoom()
        room = nil
        snapshot = RoomSnapshot()
    }

    public func retry() {
        guard room != nil else { return }
        cleanUp()
        over = false
        failures = 0
        tries = 0
        everJoined = false
        snapshot.phase = .connecting
        connect()
    }

    private func forgetRoom() {
        waitingToSend = []
        lastCommand = nil
        lastInvite = nil
        claimed = false
        tries = 0
        renames = 0
        held = nil
        letGo?.cancel()
        letGo = nil
        quietUntil = 0
    }

    public func set(name: String, avatar: String?, color: String?) {
        let avatar = Self.shareable(avatar)
        guard name != givenName || avatar != self.avatar || color != self.color else { return }
        if name != givenName { self.name = name; givenName = name; renames = 0 }
        self.avatar = avatar
        self.color = color
        if snapshot.joined { send(profile("profile")) }
    }

    /// What this app plays, or nil: an invite to that must not pull the viewer out of it, and while
    /// something plays the connection is looked at more often.
    public func set(playing key: String?) {
        let was = playing != nil
        playing = key
        if was != (key != nil), pings != nil { startPings() }
    }

    // MARK: What is said

    private func message(_ t: String, _ more: [(String, JSON)] = []) -> JSON {
        .object(JSON.Object([("t", .string(t)), ("room", .string(room ?? "")), ("clientId", .string(id))] + more))
    }

    private func profile(_ t: String) -> JSON { message(t, [("name", .string(name)), ("avatar", JSON(avatar)), ("color", JSON(color))]) }

    public func publish(_ state: RoomState) {
        guard room != nil else { return }
        if clock.now < quietUntil {
            held = state
            if letGo == nil { letGo = clock.after(quietUntil - clock.now) { [weak self] in self?.letGo = nil; self?.letHeldGo() } }
            return
        }
        var s = state
        s.updatedAt = clock.now
        s.updatedBy = id
        snapshot.state = s
        if let offset {
            s.sampledAt = s.sampledAt.map { $0 + offset }
            s.playAt = s.playAt.map { $0 + offset }
        } else {
            s.sampledAt = nil
            s.playAt = nil
        }
        send(message("state", [("state", s.json)]))
    }

    public func quiet(for ms: Double) {
        quietUntil = clock.now + ms
        letGo?.cancel()
        letGo = nil
        if ms <= 0 { return letHeldGo() }
        if held != nil { letGo = clock.after(ms) { [weak self] in self?.letGo = nil; self?.letHeldGo() } }
    }

    private func letHeldGo() {
        guard let s = held else { return }
        held = nil
        publish(s)
    }

    public func ask(_ command: RoomCommand) {
        guard room != nil else { return }
        // Only the newest request matters, and only if the room is back soon.
        guard isOpen else { lastCommand = (command, clock.now); return }
        sendNow(message("cmd", [("command", command.json)]))
    }

    public func status(loading: Bool, offset: Double?) {
        guard room != nil, isOpen else { return }
        sendNow(message("status", [("phase", loading ? "buffering" : "ready")] + (offset.map { [("offset", JSON($0))] } ?? [])))
    }

    /// Reactions are of the moment: one that can't go out now is dropped.
    public func react(_ emoji: String) {
        guard room != nil, isOpen else { return }
        sendNow(message("react", [("emoji", .string(emoji))]))
    }

    /// A step of drawing. One that can't go now isn't worth sending later.
    public func draw(_ p: RoomPen) {
        guard room != nil, isOpen else { return }
        sendNow(message("draw", p.parts))
    }

    /// Where this viewer's pointer is on the page called `page`, or that it is gone from there.
    public func point(_ at: RoomPoint, visible: Bool, page: String) {
        guard room != nil, isOpen else { return }
        sendNow(message("cursor", [("x", JSON(at.x)), ("y", JSON(at.y)), ("visible", JSON(visible)), ("path", .string(page))]))
    }

    public func chat(_ text: String) {
        let text = text.trimmed
        guard room != nil, !text.isEmpty else { return }
        send(message("chat", [("text", .string(text.take(500)))]))
    }

    public func invite(_ invite: RoomInvite) {
        guard room != nil else { return }
        lastInvite = invite
        send(message("invite", [("invite", invite.json)]))
    }

    public func clearInvite() { lastInvite = nil }
    public func ready(_ on: Bool) { if room != nil { send(message("ready", [("ready", JSON(on))])) } }
    public func start() { if room != nil { send(message("start")) } }
    public func summon(_ s: RoomSummons) { if room != nil { send(message("summon", [("target", s.json)])) } }
    public func hostLeaves() { if room != nil { send(message("host-leaving")) } }

    public func claim(fresh: Bool) {
        guard room != nil else { return }
        claimed = true
        // At once, not when the relay says so: a "started" left from the last film would skip this one's lobby.
        snapshot.host = id
        snapshot.hostAway = false
        if fresh {
            snapshot.started = false
            for i in snapshot.people.indices { snapshot.people[i].ready = false }
        }
        if isOpen { sendNow(message("claim-host", [("fresh", JSON(fresh))])) }
    }

    public func presence(_ place: RoomPlace?) {
        guard room != nil, isOpen else { return }
        sendNow(message("presence", [("activeAt", JSON(clock.now.rounded()))] + (place.map { [("location", $0.json)] } ?? [])))
    }

    private static let momentary: Set<String> = ["leave", "hello", "profile"]

    private func send(_ m: JSON) {
        if isOpen { return sendNow(m) }
        let t = m["t"]?.string ?? ""
        if Self.momentary.contains(t) { return }
        if t == "state" { waitingToSend.removeAll { $0["t"]?.string == "state" } }
        waitingToSend.append(m)
    }

    private func sendNow(_ m: JSON) { socket?.send(m.serialized) }

    // MARK: The connection

    private func connect() {
        guard let room else { return }
        resolved = false
        joinedNow = false
        guard let url = Self.address(relay, "ws").flatMap({ URL(string: "\($0)/r/\(room)") }) else { return fail() }
        let s = makeSocket(url)
        socket = s
        watchdog?.cancel()
        watchdog = clock.after(10_000) { [weak self] in
            guard let self, self.socket === s, !self.joinedNow, !self.resolved else { return }
            self.drop()
            self.fail()
        }
        s.open(opened: { [weak self, weak s] in if let self, let s, self.socket === s { self.opened() } },
               heard: { [weak self, weak s] text in if let self, let s, self.socket === s { self.took(text) } },
               closed: { [weak self, weak s] in if let self, let s, self.socket === s { self.closed() } })
    }

    /// The relay's address with the scheme a socket or a page wants; one without any is taken as secure.
    static func address(_ relay: String, _ scheme: String) -> String? {
        var a = relay.trimmed
        while a.hasSuffix("/") { a.removeLast() }
        guard !a.isEmpty else { return nil }
        for (from, secure) in [("wss://", true), ("https://", true), ("ws://", false), ("http://", false)] where a.lowercased().hasPrefix(from) {
            return scheme + (secure ? "s" : "") + "://" + a.dropFirst(from.count)
        }
        return a.contains("://") ? nil : "\(scheme)s://\(a)"
    }

    private func opened() {
        isOpen = true
        tries = 0
        heardAt = clock.now
        // First of all: only the first frame may be as large as a picture.
        sendNow(profile("hello"))
        ping()
        let waiting = waitingToSend
        waitingToSend = []
        for m in waiting { sendNow(m) }
        // After a long gap the room has moved on; an old jump would drag everyone back.
        if let last = lastCommand, clock.now - last.at <= 5000 { sendNow(message("cmd", [("command", last.command.json)])) }
        lastCommand = nil
        if claimed { sendNow(message("claim-host", [("fresh", false)])) }
        if let lastInvite { sendNow(message("invite", [("invite", lastInvite.json)])) }
        startPings()
    }

    private func closed() {
        socket = nil
        isOpen = false
        stopPings()
        offset = nil
        measured = false
        pingedAt = 0
        watchdog?.cancel()
        if over || room == nil { return }
        // Having joined settles that attempt; a later drop is a new failure.
        if joinedNow { joinedNow = false; resolved = false }
        fail()
    }

    /// Lets go of the socket without hearing of it again.
    private func drop() {
        let s = socket
        socket = nil
        isOpen = false
        stopPings()
        offset = nil
        measured = false
        pingedAt = 0
        s?.close()
    }

    private func fail() {
        guard !resolved else { return }
        resolved = true
        watchdog?.cancel()
        failures += 1
        if failures >= (everJoined ? 12 : 4) { return giveUp() }
        snapshot.phase = .connecting
        guard reconnecting == nil else { return }
        let wait = min(1000 * pow(2, Double(tries)), 30_000)
        tries += 1
        reconnecting = clock.after(wait * (1 + .random(in: 0...0.3))) { [weak self] in
            self?.reconnecting = nil
            self?.connect()
        }
    }

    private func giveUp() {
        over = true
        drop()
        reconnecting?.cancel()
        reconnecting = nil
        let at = room
        Task {
            let why = await diagnose(Self.address(relay, "http") ?? "")
            guard over, room == at else { return }
            snapshot.phase = .failed(why)
        }
    }

    private func cleanUp() {
        watchdog?.cancel()
        reconnecting?.cancel()
        reconnecting = nil
        renaming?.cancel()
        drop()
    }

    private func startPings() {
        stopPings()
        let every = playing != nil ? 5000.0 : 25_000, silence = playing != nil ? 12_000.0 : 40_000
        pings = clock.after(every) { [weak self] in
            guard let self else { return }
            if self.clock.now - self.heardAt > silence {
                self.drop()
                self.closed()
                return
            }
            self.ping()
            self.startPings()
        }
    }

    private func stopPings() { pings?.cancel(); pings = nil }

    private func ping() {
        guard isOpen, room != nil else { return }
        pingedAt = clock.now
        sendNow(message("ping"))
    }

    // MARK: What the relay says

    private func took(_ text: String) {
        heardAt = clock.now
        guard let m = try? JSON(parsing: text), let t = m["t"]?.string else { return }
        let from = m["from"]?.string ?? "", who = m["clientId"]?.string ?? "", name = m["name"]?.string ?? ""
        switch t {
        case "joined": joined(m)
        case "host":
            snapshot.host = m["hostClientId"]?.string
            snapshot.hostAway = false
            if let host = snapshot.host { claimed = host == id }
        case "started": snapshot.started = m["started"]?.bool ?? false
        case "participant-joined":
            guard let p = RoomPerson(m["participant"]) else { return }
            let people = snapshot.people.filter { $0.id != p.id } + [p]
            if p.id != id, p.name == self.name, id > p.id, renamed(people) { return }
            snapshot.people = people
            // Whoever comes (back) has said nothing yet: an old "loading" must not hold the room.
            snapshot.loading.remove(p.id)
            snapshot.offsets[p.id] = nil
            if p.id == snapshot.host { snapshot.hostAway = false }
            guard p.id != id, isOpen else { return }
            sendNow(profile("profile"))
            if let lastInvite, snapshot.host == id { sendNow(message("invite", [("invite", lastInvite.json)])) }
        case "participant-left":
            let gone = snapshot.people.first { $0.id == who }
            snapshot.people.removeAll { $0.id == who }
            snapshot.loading.remove(who)
            snapshot.offsets[who] = nil
            heard?(.left(RoomPerson(id: who, name: m["name"]?.string ?? gone?.name ?? "", avatar: gone?.avatar, color: gone?.color)))
        case "participant-status":
            guard let phase = m["phase"]?.string, ["ready", "buffering"].contains(phase) else { return }
            if phase == "buffering" { snapshot.loading.insert(who) } else { snapshot.loading.remove(who) }
            snapshot.offsets[who] = m["offset"]?.double
        case "participant-away":
            change(who) { $0.away = true; $0.ready = false }
            if who == snapshot.host { snapshot.hostAway = true }
        case "host-away": if who == snapshot.host { snapshot.hostAway = true }
        case "participant-ready": change(who) { $0.ready = m["ready"]?.bool ?? false }
        case "participant-profile":
            guard let p = RoomPerson(m["participant"]) else { return }
            change(p.id) { $0.name = p.name; $0.avatar = p.avatar; $0.color = p.color }
        case "state":
            guard let s = RoomState(m["state"]).map({ localized($0, server: m["srvAt"]?.double) }) else { return }
            snapshot.state = s
            heard?(.state(s))
        case "cmd": if let c = RoomCommand(m["command"]) { heard?(.command(from: from, c)) }
        case "chat": heard?(.chat(RoomMessage(from: from, name: name, text: m["text"]?.string ?? "", at: m["at"]?.double ?? clock.now)))
        case "reaction":
            guard from != id, let e = m["emoji"]?.string, RoomProtocol.reactions.contains(e) else { return }
            heard?(.reaction(from: from, name: name, e))
        case "draw":
            guard from != id, let p = RoomPen(m) else { return }
            heard?(.pen(from: from, name: name, p))
        case "cursor": if from != id, let p = RoomPointer(m) { heard?(.pointer(p)) }
        case "invite":
            // Hosts invite again on every reconnect and arrival: who watches that already stays in it.
            guard from != id, let i = RoomInvite(m["invite"]), playing != i.film.key else { return }
            heard?(.invite(from: from, name: name, i))
        case "host-leaving": heard?(.hostLeaving(from: from, name: name))
        case "summon": if let s = RoomSummons(m["target"]) { heard?(.summons(from: from, name: name, s)) }
        case "presence": heard?(.presence(from: from, at: clock.now, RoomPlace(m["location"])))
        case "error":
            snapshot.phase = .failed(.said(m["message"]?.string ?? ""))
        case "pong": ponged(m["srvAt"]?.double)
        default: break
        }
    }

    private func change(_ who: String, _ change: (inout RoomPerson) -> Void) {
        if let i = snapshot.people.firstIndex(where: { $0.id == who }) { change(&snapshot.people[i]) }
    }

    private func joined(_ m: JSON) {
        let people = (m["participants"]?.array ?? []).compactMap { RoomPerson($0) }
        if renamed(people) { return }
        renames = 0
        everJoined = true
        joinedNow = true
        resolved = true
        failures = 0
        watchdog?.cancel()
        let server = m["srvAt"]?.double
        if let server, offset == nil { offset = server - clock.now }
        var s = snapshot
        s.phase = .joined
        s.people = people
        s.state = RoomState(m["state"]).map { localized($0, server: server, seen: m["observedAt"]?.double) }
        s.host = m["hostClientId"]?.string
        s.started = m["started"]?.bool ?? false
        s.relayVersion = m["relayVersion"]?.int
        s.loading = Set((m["statuses"]?.object.map { Array($0) } ?? []).filter { $0.value.string == "buffering" }.map(\.key))
        s.offsets = Dictionary(uniqueKeysWithValues: (m["offsets"]?.object.map { Array($0) } ?? []).compactMap { e in e.value.double.map { (e.key, $0) } })
        s.hostAway = m["hostAway"]?.bool ?? false
        snapshot = s
        if let host = s.host { claimed = host == id }
        guard let state = s.state else { return }
        heard?(.state(state))
        // The room is watching something: that is its invitation.
        if let film = state.film, state.updatedBy != id, let author = people.first(where: { $0.id == state.updatedBy }), playing != film.key {
            heard?(.invite(from: author.id, name: author.name,
                           RoomInvite(film: film, movie: film.episode == nil, proto: state.source == nil ? nil : RoomProtocol.version, guestPick: state.guestPick)))
        }
    }

    /// Two people of one name: the later id takes "Name (2)" and comes in again under it.
    private func renamed(_ people: [RoomPerson]) -> Bool {
        guard renames < 5 else { return false }
        let taken = Set(people.filter { $0.id != id }.map(\.name))
        guard taken.contains(name) else { return false }
        var n = 2
        while taken.contains("\(givenName) (\(n))") { n += 1 }
        name = "\(givenName) (\(n))"
        renames += 1
        if isOpen { sendNow(message("leave")) }
        watchdog?.cancel()
        drop()
        renaming = clock.after(200) { [weak self] in self?.connect() }
        return true
    }

    private func ponged(_ server: Double?) {
        guard let server, pingedAt > 0 else { return }
        let trip = clock.now - pingedAt
        guard trip >= 0, trip <= 10_000 else { return }
        let sample = server - (pingedAt + trip / 2)
        offset = measured ? (offset ?? sample) * 0.7 + sample * 0.3 : sample
        measured = true
        pingedAt = 0
    }

    /// A state's times in this Mac's clock.
    private func localized(_ state: RoomState, server: Double?, seen: Double? = nil) -> RoomState {
        var s = state
        guard let server else { s.sampledAt = nil; s.playAt = nil; return s }
        let offset = self.offset ?? (server - clock.now)
        self.offset = offset
        s.updatedAt = (seen.map { min(server, $0) } ?? server) - offset
        s.sampledAt = s.sampledAt.map { $0 - offset }
        // The host read its position before the relay had it. Anything else is a clock gone wrong.
        if let at = s.sampledAt, at > s.updatedAt + 1000 || s.updatedAt - at > 10_000 { s.sampledAt = nil }
        s.playAt = s.playAt.map { $0 - offset }
        return s
    }
}

// MARK: The real network

/// A WebSocket by URLSession. Sends go out one after the other, and closing waits for them.
@MainActor
public final class URLRoomSocket: NSObject, RoomSocket {
    private var task: URLSessionWebSocketTask?
    private let out = AsyncStream<String>.makeStream()
    private var sending: Task<Void, Never>?
    private var opened: (@MainActor () -> Void)?
    private var closed: (@MainActor () -> Void)?
    private let url: URL
    private static var closing: [Task<Void, Never>] = []

    public init(_ url: URL) { self.url = url }

    /// Waits until what the closed sockets still had to say is out; for quitting.
    public static func settle() async { for t in closing { await t.value } }

    public func open(opened: @escaping @MainActor () -> Void, heard: @escaping @MainActor (String) -> Void, closed: @escaping @MainActor () -> Void) {
        self.opened = opened
        self.closed = closed
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        let session = URLSession(configuration: .ephemeral, delegate: Ears { [weak self] in Task { @MainActor in self?.opened?(); self?.opened = nil } }, delegateQueue: nil)
        let task = session.webSocketTask(with: request)
        // A full room's pictures arrive in one message.
        task.maximumMessageSize = 32 << 20
        self.task = task
        task.resume()
        session.finishTasksAndInvalidate()
        let lines = out.stream, counts = Meter.shared.takes(url)
        sending = Task.detached {
            for await text in lines {
                try? await task.send(.string(text))
                if counts { Meter.shared.add(.other, received: 0, sent: Int64(text.utf8.count)) }
            }
            task.cancel(with: .normalClosure, reason: nil)
        }
        Task { [weak self] in
            while let m = try? await task.receive() {
                guard let self, self.closed != nil else { return }
                switch m {
                case .string(let s):
                    if counts { Meter.shared.add(.other, received: Int64(s.utf8.count)) }
                    heard(s)
                case .data(let d): heard(String(decoding: d, as: UTF8.self))
                @unknown default: break
                }
            }
            guard let self, let done = self.closed else { return }
            self.closed = nil
            self.out.continuation.finish()
            done()
        }
    }

    public func send(_ text: String) { out.continuation.yield(text) }

    public func close() {
        opened = nil
        closed = nil
        out.continuation.finish()
        guard let sending, let task else { return }
        Self.closing.removeAll { $0.isCancelled }
        Self.closing = Self.closing.suffix(3) + [Task {
            // A dead connection never finishes sending.
            let limit = Task { try? await Task.sleep(for: .seconds(1)); task.cancel(with: .normalClosure, reason: nil) }
            await sending.value
            limit.cancel()
        }]
    }

    private final class Ears: NSObject, URLSessionWebSocketDelegate {
        let opened: @Sendable () -> Void
        init(_ opened: @escaping @Sendable () -> Void) { self.opened = opened }
        func urlSession(_: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol: String?) { opened() }
    }
}

extension RoomFailure {
    /// Asks the relay how it is, once joining has failed for good.
    public static func ask(_ relay: String, http: HTTPClient = URLSessionHTTP()) async -> RoomFailure {
        guard let r = await health(relay, http) else { return .unreachable }
        return r.status == 429 ? .overLimit : r.ok ? .refused : .answered(r.status)
    }

    public static func healthy(_ relay: String, http: HTTPClient = URLSessionHTTP()) async -> Bool { await health(relay, http)?.ok ?? false }

    /// Asked over http, on the address the socket has.
    private static func health(_ relay: String, _ http: HTTPClient) async -> HTTPResponse? {
        guard !relay.isEmpty else { return nil }
        let base = relay.hasPrefix("ws") ? "http" + relay.dropFirst(2) : relay
        return try? await http.send(HTTPRequest("GET", "\(base.withoutEndSlash)/health"))
    }
}
