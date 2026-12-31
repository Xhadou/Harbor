import Foundation
import Testing
@testable import HarborKit

/// Time that moves only when told to; timers fire at their moment, films play on in between.
@MainActor
private final class HandClock: RoomClock {
    var now = 1_800_000_000_000.0
    private var timers: [(id: Int, at: Double, work: @MainActor () -> Void)] = []
    private var ids = 0
    var each: [@MainActor (Double) -> Void] = []

    func after(_ ms: Double, _ work: @escaping @MainActor () -> Void) -> RoomTimer {
        ids += 1
        let id = ids
        timers.append((id, now + max(0, ms), work))
        return RoomTimer { [weak self] in self?.timers.removeAll { $0.id == id } }
    }

    func advance(_ ms: Double) {
        let end = now + ms
        while now < end {
            let next = min(end, now + 50, timers.map(\.at).min() ?? end)
            let step = max(0, next - now)
            now += step
            for e in each { e(step) }
            while let i = timers.indices.filter({ timers[$0].at <= now }).min(by: { timers[$0].at < timers[$1].at }) {
                timers.remove(at: i).work()
            }
            if step == 0, timers.allSatisfy({ $0.at > now }) == false { continue }
        }
    }
}

/// The relay's side of the protocol, as far as these tests need it. Its clock is ten seconds ahead.
@MainActor
private final class HandRelay {
    static let ahead = 10_000.0
    let clock: HandClock
    var version = 13
    var refuse = false
    var sockets: [HandSocket] = []
    var people: [JSON] = []
    var host: String?
    var started = false
    var state: JSON = .null
    var stateAt: Double?
    var log: [(from: String, message: JSON)] = []

    init(_ clock: HandClock) { self.clock = clock }
    func types(_ from: String) -> [String] { log.filter { $0.from == from }.compactMap { $0.message["t"]?.string } }
    func last(_ t: String) -> JSON? { log.last { $0.message["t"]?.string == t }?.message }

    func all(_ m: JSON, but: HandSocket? = nil) { for s in sockets where s !== but { s.tell(m) } }

    func heard(_ s: HandSocket, _ text: String) {
        guard let m = try? JSON(parsing: text), let t = m["t"]?.string, let who = m["clientId"]?.string else { return }
        log.append((who, m))
        let time = JSON(clock.now + Self.ahead)
        switch t {
        case "hello":
            s.who = who
            sockets.append(s)
            let me: JSON = ["id": .string(who), "name": m["name"] ?? "", "joinedAt": time, "ready": false, "avatar": m["avatar"] ?? .null, "color": m["color"] ?? .null]
            people.removeAll { $0["id"]?.string == who }
            people.append(me)
            if host == nil { host = who }
            s.tell(["t": "joined", "participants": .array(people), "state": state, "hostClientId": JSON(host), "started": JSON(started), "srvAt": time,
                    "observedAt": stateAt.map { JSON($0) } ?? .null, "statuses": [:], "offsets": [:], "hostAway": false, "relayVersion": JSON(version)])
            all(["t": "participant-joined", "participant": me], but: s)
        case "leave": drop(s)
        case "state":
            state = m["state"] ?? .null
            stateAt = clock.now + Self.ahead
            all(["t": "state", "state": state, "srvAt": time], but: s)
        case "cmd": all(["t": "cmd", "from": .string(who), "command": m["command"] ?? .null], but: s)
        case "ping": s.tell(["t": "pong", "srvAt": time])
        case "ready":
            people = people.map { p in
                guard p["id"]?.string == who, var o = p.object else { return p }
                o["ready"] = m["ready"] ?? false
                return .object(o)
            }
            all(["t": "participant-ready", "clientId": .string(who), "ready": m["ready"] ?? false])
        case "start": if host == who { started = true; all(["t": "started", "started": true]) }
        case "claim-host":
            host = who
            all(["t": "host", "hostClientId": .string(who)])
        case "status": all(["t": "participant-status", "clientId": .string(who), "phase": m["phase"] ?? .null, "offset": m["offset"] ?? .null])
        case "chat": all(["t": "chat", "from": .string(who), "name": "x", "text": m["text"] ?? "", "at": time])
        case "react": all(["t": "reaction", "from": .string(who), "name": "x", "emoji": m["emoji"] ?? ""], but: s)
        case "draw":
            guard var o = m.object else { return }
            o["from"] = .string(who); o["name"] = "x"; o["clientId"] = nil; o["room"] = nil
            all(.object(o), but: s)
        case "cursor":
            guard var o = m.object else { return }
            o["from"] = .string(who); o["name"] = "x"; o["clientId"] = nil; o["room"] = nil
            all(.object(o), but: s)
        case "summon": all(["t": "summon", "from": .string(who), "name": "x", "target": m["target"] ?? .null], but: s)
        case "invite": all(["t": "invite", "from": .string(who), "name": "x", "invite": m["invite"] ?? .null], but: s)
        case "host-leaving": all(["t": "host-leaving", "from": .string(who), "name": "x"], but: s)
        default: break
        }
    }

    func drop(_ s: HandSocket) {
        sockets.removeAll { $0 === s }
        guard let who = s.who else { return }
        s.who = nil
        people.removeAll { $0["id"]?.string == who }
        all(["t": "participant-left", "clientId": .string(who)])
        if host == who { host = people.first?["id"]?.string; all(["t": "host", "hostClientId": JSON(host)]) }
    }
}

@MainActor
private final class HandSocket: RoomSocket {
    let relay: HandRelay
    var who: String?
    var heard: (@MainActor (String) -> Void)?
    var closed: (@MainActor () -> Void)?
    init(_ relay: HandRelay) { self.relay = relay }

    /// Every message takes 20 ms.
    func open(opened: @escaping @MainActor () -> Void, heard: @escaping @MainActor (String) -> Void, closed: @escaping @MainActor () -> Void) {
        self.heard = heard
        self.closed = closed
        _ = relay.clock.after(20) { [weak self] in
            guard let self, self.closed != nil else { return }
            if self.relay.refuse { let c = self.closed; self.closed = nil; c?() } else { opened() }
        }
    }
    func send(_ text: String) { _ = relay.clock.after(20) { self.relay.heard(self, text) } }
    func tell(_ m: JSON) { _ = relay.clock.after(20) { [weak self] in self?.heard?(m.serialized) } }
    func close() { heard = nil; closed = nil; _ = relay.clock.after(21) { self.relay.drop(self) } }
    func cut() { let c = closed; closed = nil; heard = nil; relay.drop(self); c?() }
}

@MainActor
private final class HandPlayer: RoomPlayer {
    var roomFilm = RoomFilm(id: "tt1", title: "Film")
    var roomSource: RoomSource? = RoomSource(title: "Film 1080p", durationSec: 3600)
    var roomOpen = true
    var roomAt: Double
    var roomLength = 3600.0
    var roomPaused = true
    var roomLoading = false
    var roomAhead: Double { roomLoading ? 0 : 30 }
    var roomSpeed = 1.0
    var roomCasting = false
    var factor = 1.0
    var jumps: [Double] = []

    init(_ clock: HandClock, at: Double = 5) {
        roomAt = at
        clock.each.append { [weak self] ms in
            guard let self, !self.roomPaused, !self.roomLoading else { return }
            self.roomAt = min(self.roomLength, self.roomAt + ms / 1000 * self.roomSpeed * self.factor)
        }
    }
    func roomRun() { roomPaused = false }
    func roomRest() { roomPaused = true }
    func roomGo(to s: Double) { jumps.append(s); roomAt = s }
    func roomSpeed(_ s: Double) { roomSpeed = s }
    func roomNudge(_ f: Double) { factor = f }
}

/// One person's app.
@MainActor
private final class Seat {
    let client: RoomClient
    let player: HandPlayer
    var playback: RoomPlayback!
    var settings: JSON.Object = [:]
    var events: [RoomEvent] = []
    private(set) var socket: HandSocket?

    init(_ id: String, _ name: String, _ relay: HandRelay, at: Double = 5) {
        let box = Box()
        client = RoomClient(relay: "ws://relay", id: id, name: name, clock: relay.clock, socket: { _ in let s = HandSocket(relay); box.socket = s; return s }, diagnose: { _ in .unreachable })
        player = HandPlayer(relay.clock, at: at)
        latest = box
        client.heard = { [weak self] e in self?.took(e) }
    }

    private final class Box { var socket: HandSocket? }
    private let latest: Box
    var line: HandSocket? { latest.socket }

    private func took(_ e: RoomEvent) {
        events.append(e)
        switch e {
        case .state(let s): playback?.take(s)
        case .command(let from, let c): playback?.take(c, from: from)
        default: break
        }
    }

    func watch(_ clock: HandClock) {
        playback = RoomPlayback(client: client, player: player, clock: clock) { [weak self] in RoomSettings(settings: self?.settings) }
        looking(clock)
    }
    private func looking(_ clock: HandClock) {
        _ = clock.after(250) { [weak self] in self?.playback.look(); self?.looking(clock) }
    }
}

@MainActor
private struct Party {
    let clock = HandClock()
    let relay: HandRelay
    let host: Seat, guest: Seat

    init(guestAt: Double = 5, hostSettings: JSON.Object = [:]) {
        relay = HandRelay(clock)
        host = Seat("a", "Ann", relay)
        guest = Seat("b", "Ben", relay, at: guestAt)
        host.settings = hostSettings
        host.client.join("ROOM22")
        clock.advance(200)
        guest.client.join("ROOM22")
        clock.advance(200)
        host.watch(clock)
        guest.watch(clock)
        clock.advance(1000)
    }

    /// Past the lobby and settled.
    func begin() {
        host.playback.start()
        clock.advance(4000)
    }
    var gap: Double { guest.player.roomAt - host.player.roomAt }
}

@MainActor
struct RoomTests {
    // MARK: The words on the wire

    @Test func saysAStateAsTheReleasedAppsDo() throws {
        let s = RoomState(film: RoomFilm(id: "tt1", title: "Show", episode: RoomEpisode(season: 1, episode: 2, name: "Two")), position: 12.5, playing: true, speed: 1.25,
                          source: RoomSource(title: "Show S01E02", infoHash: "ab", fileIdx: 3), guestPick: true, buffering: false, sampledAt: 1000.4, playAt: 2000,
                          hostOnly: true, cause: RoomCause(by: "x", action: .seek, id: 7), updatedAt: 1000, updatedBy: "a")
        let j = s.json
        #expect(j["mediaId"]?.string == "tt1" && j["mediaTitle"]?.string == "Show" && j["positionSeconds"]?.double == 12.5 && j["playing"]?.bool == true)
        #expect(j["episode"]?["season"]?.int == 1 && j["source"]?["fileIdx"]?.int == 3 && j["cause"]?["action"]?.string == "seek" && j["sampledAt"]?.double == 1000)
        #expect(j["waitOnDrop"] == nil && j["hostOnly"]?.bool == true && j["posterUrl"] == .null)
        var back = try #require(RoomState(try JSON(parsing: j.serialized)))
        back.sampledAt = s.sampledAt
        #expect(back == s)
        #expect(RoomState(film: nil).json["mediaId"] == .null)
        #expect(RoomState(RoomState(film: nil).json)?.film == nil)
    }

    @Test func readsCommandsAndRefusesHalfOnes() {
        #expect(RoomCommand(["action": "seek", "positionSeconds": 4, "seq": 2]) == .seek(4, seq: 2, at: nil))
        #expect(RoomCommand(["action": "seek"]) == nil)
        #expect(RoomCommand(["action": "dance"]) == nil)
        #expect(RoomInvite(["mediaId": ""]) == nil)
        #expect(RoomPerson(["name": "No id"]) == nil)
    }

    @Test func makesAndTidiesCodes() {
        let c = RoomCode.make()
        #expect(c.count == 6 && RoomCode.tidy(c.lowercased()) == c)
        #expect(RoomCode.tidy(" ab-c 12é34") == "ABC123")
    }

    @Test func linksGoBothWays() throws {
        let link = RoomLink(relay: "wss://relay.example/x", room: "ABC234")
        #expect(RoomLink(link.url) == link)
        #expect(RoomLink("https://site.example/?harbor-relay=wss%3A%2F%2Frelay.example%2Fx&harbor-room=abc234") == link)
        #expect(RoomLink("harbor-relay=wss://relay.example/x&harbor-room=ABC234") == link)
        #expect(RoomLink("loaf://together?harbor-relay=wss%3A%2F%2Frelay.example%2Fx&harbor-room=ABC234") == link)
        for bad in ["", "ABC234", "loaf://other?harbor-relay=wss://a&harbor-room=ABC234", "harbor://other?harbor-relay=wss://a&harbor-room=ABC234", "harbor://together?harbor-relay=http://a&harbor-room=ABC234",
                    "harbor://together?harbor-relay=wss://u:p@a&harbor-room=ABC234", "harbor://together?harbor-relay=wss://a&harbor-room=ABC",
                    "harbor://together?harbor-relay=wss://a&harbor-relay=wss://b&harbor-room=ABC234", "file:///x?harbor-relay=wss://a&harbor-room=ABC234"] {
            #expect(RoomLink(bad) == nil, "\(bad)")
        }
    }

    // MARK: Small rules

    @Test func anchorsSayWhereTheFilmShouldBe() {
        let a = RoomAnchor(position: 100, startedAt: 1000, rate: 2, playing: true)
        #expect(a.at(2000) == 102 && a.at(500) == 100)
        #expect(a.at(1_000_000) == 160)
        #expect(a.at(2000, duration: 101) == 100.75)
        #expect(a.target(2000, duration: 0) == 102.8)
        #expect(!RoomAnchor(RoomState(film: nil, playing: true, buffering: true)).playing)
        #expect(RoomAnchor(RoomState(film: nil, playing: true, sampledAt: 5, playAt: 9)).startedAt == 9)
        #expect(RoomSync.correct(gap: 0.1, nudging: false) == .none && RoomSync.correct(gap: 0.1, nudging: true) == .nudge(1.05))
        #expect(RoomSync.correct(gap: -0.05, nudging: true) == .nudge(0.975) && RoomSync.correct(gap: -4, nudging: false) == .seek)
        #expect(RoomSync.reported(0.9) == 0 && RoomSync.reported(-2.3) == -2.5 && RoomSync.reported(.nan) == 0)
        #expect(RoomHealth(loading: false, offset: -4.2) == .behind(4) && RoomHealth(loading: true, offset: 0) == .loading)
        #expect(!RoomHealth.behind(2).needsAttention && RoomHealth.ahead(3).needsAttention)
    }

    @Test func findsTheHostsSource() throws {
        func parsed(_ title: String, hash: String? = nil) -> ParsedStream {
            var s = AddonStream(addonId: "a", addonName: "A")
            s.title = title
            s.infoHash = hash
            return StreamParser.parse(s)
        }
        let hash = String(repeating: "ab", count: 20)
        let mine = parsed("Test Show S01E02 1080p WEB-DL x265-GRP", hash: hash)
        let source = try #require(RoomSource(mine, duration: 120.04))
        #expect(source.infoHash == hash && source.durationSec == 120 && source.resolution == "1080p")
        #expect(source.closeness(mine) == .same)
        #expect(source.closeness(parsed("Test Show S01E02 1080p WEB-DL x265-GRP")) == .close)
        #expect(source.closeness(parsed("Another 480p")) == nil)
        #expect(source.stream?.infoHash == hash && RoomSource(title: "x").stream == nil)
        #expect(RoomSource(nil) == nil)

        func scored(_ p: ParsedStream) -> ScoredStream { ScoredStream(parsed: p, score: 0, reasons: [], tier: .p1080) }
        let list = [parsed("Another 480p"), parsed("Test Show S01E02 1080p WEB-DL x265-GRP"), parsed("Something 720p"), mine].map(scored)
        #expect(source.nearest(list).prefix(2).map(\.parsed) == [list[3].parsed, list[1].parsed])
    }

    @Test func remembersTheRoomForItsProfileOnly() {
        let store = MemoryStore()
        SavedRoom(profile: "p", relay: "ws://r", room: "ABC234", at: 1000, film: RoomFilm(id: "tt1", title: "Film")).keep(store)
        #expect(SavedRoom.recent(store, profile: "q", relay: "ws://r", now: 2000) == nil)
        #expect(SavedRoom.recent(store, profile: "p", relay: "ws://other", now: 2000) == nil)
        #expect(SavedRoom.recent(store, profile: "p", relay: "ws://r", now: 2000)?.film?.title == "Film")
        #expect(SavedRoom.recent(store, profile: "p", relay: "ws://r", now: 2000 + 16 * 60_000) == nil)
        #expect(SavedRoom.recent(store, profile: "p", relay: "ws://r", now: 2000) == nil)
    }

    @Test func readsTheSettings() {
        #expect(RoomSettings(settings: nil).relay.isEmpty && RoomSettings(settings: nil).drop == .keepPlaying)
        #expect(RoomSettings(settings: ["togetherRelayUrl": "wss://pub.harbor.site/"]).relay == RoomSettings.publicRelay)
        #expect(RoomSettings.outdated(relay: "wss://mine.example", version: 10) && !RoomSettings.outdated(relay: RoomSettings.publicRelay, version: nil))
        #expect(DropPolicy.auto.waits(people: 3, relay: 12) && !DropPolicy.auto.waits(people: 4, relay: 12) && !DropPolicy.always.waits(people: 2, relay: 11))
        var limit = ReactionLimit()
        #expect((0..<6).map { limit.take(Double($0)) } == [true, true, true, true, true, false])
        let later = limit.take(2500)
        #expect(later)
        let old = RoomMessage(from: "a", name: "A", text: "old", at: 0), new = RoomMessage(from: "a", name: "A", text: "new", at: 9000)
        #expect(RoomMessage.overFilm([old, new], now: 10_000, history: false) == [new] && RoomMessage.follows(new, old))
    }

    // MARK: The connection

    @Test func introducesItselfFirstAndLearnsTheRelaysClock() {
        let p = Party()
        #expect(p.relay.types("b").first == "hello")
        #expect(p.host.client.snapshot.people.map(\.name) == ["Ann", "Ben"] && p.host.client.snapshot.host == "a")
        p.begin()
        // The relay runs ten seconds ahead; the guest still reads the host's moments in its own time.
        let s = p.guest.client.snapshot.state!
        #expect(abs((s.sampledAt ?? 0) - p.clock.now) < 1500)
        #expect((p.relay.last("state")?["state"]?["sampledAt"]?.double ?? 0) > p.clock.now + 8000)
    }

    @Test func takesAnotherNameWhenItsOwnIsTaken() {
        let clock = HandClock(), relay = HandRelay(clock)
        let one = Seat("a", "Sam", relay), two = Seat("b", "Sam", relay)
        one.client.join("ROOM22")
        clock.advance(200)
        two.client.join("ROOM22")
        clock.advance(1000)
        #expect(Set(one.client.snapshot.people.map(\.name)) == ["Sam", "Sam (2)"])
    }

    @Test func comesBackAfterADropAndGivesUpOnARelayThatNeverAnswers() async {
        let p = Party()
        p.guest.line?.cut()
        #expect(p.guest.client.snapshot.phase == .connecting)
        p.guest.client.chat("still here")
        p.clock.advance(3000)
        #expect(p.guest.client.snapshot.joined && p.host.client.snapshot.people.count == 2)
        #expect(p.relay.last("chat")?["text"]?.string == "still here")

        let clock = HandClock(), relay = HandRelay(clock)
        relay.refuse = true
        let alone = Seat("z", "Zed", relay)
        alone.client.join("ROOM22")
        clock.advance(30_000)
        for _ in 0..<50 where alone.client.snapshot.phase == .connecting { await Task.yield() }
        #expect(alone.client.snapshot.phase == .failed(.unreachable))
        relay.refuse = false
        alone.client.retry()
        clock.advance(500)
        #expect(alone.client.snapshot.joined)
    }

    @Test func drawsForTheOthersOnly() {
        let p = Party()
        let place = RoomPen.place(p.host.player.roomFilm)
        #expect(place == "player:tt1")
        #expect(RoomPen.place(RoomFilm(id: "tt2", title: nil, episode: RoomEpisode(season: 1, episode: 4))) == "player:tt2:1:4")
        let pen = RoomPen(stroke: "s1", phase: .start, point: RoomPoint(x: 0.25, y: 0.5), color: "#ff8800", place: place)
        p.guest.events = []; p.host.events = []
        p.guest.client.draw(pen)
        p.clock.advance(200)
        let sent = p.relay.last("draw")
        #expect(sent?["strokeId"]?.string == "s1" && sent?["phase"]?.string == "start" && sent?["x"]?.double == 0.25 && sent?["path"]?.string == place)
        #expect(p.host.events.contains { if case .pen(let from, _, let got) = $0 { from == p.guest.client.id && got == pen } else { false } })
        #expect(!p.guest.events.contains { if case .pen = $0 { true } else { false } })
        // Not kept for later: by then nobody knows what it pointed at.
        p.guest.line?.cut()
        p.guest.client.draw(RoomPen(stroke: "s2", phase: .start, point: RoomPoint(x: 0, y: 0), place: place))
        p.clock.advance(3000)
        #expect(p.relay.last("draw")?["strokeId"]?.string == "s1")
    }

    @Test func linesFadeAndBelongToTheirHand() {
        var d = RoomDrawing()
        func pen(_ s: String, _ phase: RoomPen.Phase, _ x: Double) -> RoomPen { RoomPen(stroke: s, phase: phase, point: RoomPoint(x: x, y: 0.5), place: "p") }
        d.take(pen("1", .start, 0.1), from: "a", name: "Ann", now: 0)
        d.take(pen("1", .point, 0.2), from: "a", name: "Ann", now: 10)
        d.take(pen("1", .point, 0.9), from: "b", name: "Ben", now: 20)
        d.take(RoomPen(stroke: "1", phase: .end, place: "p"), from: "a", name: "Ann", now: 30)
        #expect(d.strokes.count == 1 && d.strokes[0].points.map(\.x) == [0.1, 0.2])
        #expect(!d.moves("1", to: RoomPoint(x: 0.203, y: 0.5)) && d.moves("1", to: RoomPoint(x: 0.205, y: 0.5)))
        #expect(d.strokes[0].opacity(now: 5000) == 1 && abs(d.strokes[0].opacity(now: 7200) - 0.5) < 0.01 && d.strokes[0].opacity(now: 9500) == 0)
        d.take(pen("2", .start, 90), from: "b", name: "Ben", now: 8000)
        #expect(d.strokes.last?.points[0].x == 3)
        d.prune(9000)
        #expect(d.strokes.map(\.id) == ["2"])
        for n in 0..<300 { d.take(pen("n\(n)", .start, 0.5), from: "b", name: "Ben", now: 9000) }
        #expect(d.strokes.count == RoomDrawing.mostStrokes)
        for _ in 0..<4000 { d.take(pen("n299", .point, 0.5), from: "b", name: "Ben", now: 9000) }
        #expect(d.strokes.last?.points.count == RoomDrawing.mostPoints)
        d.take(RoomPen(phase: .clear, place: "p"), from: "a", name: "Ann", now: 9001)
        #expect(d.strokes.isEmpty)
        #expect(RoomPen(["phase": "wave", "path": "p"]) == nil && RoomPen(["phase": "start"]) == nil)
    }

    @Test func aLineStaysOnTheSamePartOfThePicture() {
        let view = CGSize(width: 1600, height: 1000), film = CGSize(width: 1920, height: 800)
        func near(_ a: CGRect, _ b: CGRect) -> Bool { abs(a.minX - b.minX) < 0.5 && abs(a.minY - b.minY) < 0.5 && abs(a.width - b.width) < 0.5 && abs(a.height - b.height) < 0.5 }
        var fill = PictureFill()
        #expect(near(fill.box(in: view, picture: film), CGRect(x: 0, y: 166.7, width: 1600, height: 666.7)))
        fill.pick("fill")
        #expect(near(fill.box(in: view, picture: film), CGRect(x: -400, y: 0, width: 2400, height: 1000)))
        fill.pick("stretch")
        #expect(near(fill.box(in: view, picture: film), CGRect(origin: .zero, size: view)))
        fill.pick("zoom")
        for _ in 0..<40 { fill.step(1) }
        #expect(near(fill.box(in: view, picture: film), CGRect(x: -800, y: -166.7, width: 3200, height: 1333.3)))
        fill.pick("fit")
        #expect(near(fill.box(in: view, picture: .zero), CGRect(origin: .zero, size: view)))
    }

    @Test func invitesWhoeverComesLaterButNotWhoAlreadyWatches() {
        let clock = HandClock(), relay = HandRelay(clock)
        let host = Seat("a", "Ann", relay), guest = Seat("b", "Ben", relay)
        host.client.join("ROOM22")
        clock.advance(200)
        host.client.invite(RoomInvite(film: host.player.roomFilm, movie: true))
        guest.client.join("ROOM22")
        clock.advance(500)
        #expect(guest.events.contains { if case .invite(_, _, let i) = $0 { i.film.id == "tt1" } else { false } })
        guest.events = []
        guest.client.set(playing: "tt1||")
        host.client.invite(RoomInvite(film: host.player.roomFilm, movie: true))
        clock.advance(200)
        #expect(!guest.events.contains { if case .invite = $0 { true } else { false } })
    }

    // MARK: Watching

    @Test func bringsTheOthersToATitle() {
        let clock = HandClock(), relay = HandRelay(clock)
        let host = Seat("a", "Ann", relay), guest = Seat("b", "Ben", relay)
        for seat in [host, guest] { seat.client.join("ROOM22") }
        clock.advance(500)
        host.client.summon(RoomSummons(film: RoomFilm(id: "tt0944947", title: "Show", poster: "https://p"), movie: false, background: "https://b", year: "2011"))
        clock.advance(200)
        #expect(guest.events.contains {
            guard case .summons(_, _, let s) = $0 else { return false }
            return s.film?.id == "tt0944947" && s.film?.title == "Show" && s.film?.poster == "https://p" && !s.movie && s.background == "https://b" && s.year == "2011"
        })
        #expect(!host.events.contains { if case .summons = $0 { true } else { false } })
    }

    @Test func waitsInTheLobbyAndStartsTogether() {
        let p = Party(guestAt: 40)
        #expect(p.host.playback.inRoom && p.host.playback.isHost && !p.host.playback.begun)
        #expect(p.guest.player.roomPaused && p.guest.player.roomAt == 5, "guests wait on the host's picture")
        #expect(!p.host.client.snapshot.people.contains { !$0.ready })
        #expect(p.host.playback.wants(.play) == .handled)
        #expect(p.host.playback.begun && p.host.playback.countdownAt != nil)
        p.clock.advance(1000)
        #expect(p.host.player.roomPaused && p.guest.player.roomPaused && p.guest.playback.countdownAt != nil)
        p.clock.advance(3000)
        #expect(!p.host.player.roomPaused && !p.guest.player.roomPaused)
        #expect(abs(p.gap) < 0.15)
    }

    @Test func guestsAskAndTheHostAnswers() {
        let p = Party()
        p.begin()
        #expect(p.guest.playback.wants(.pause) == .handled)
        p.clock.advance(500)
        #expect(p.host.player.roomPaused && p.guest.player.roomPaused && abs(p.gap) <= 0.11)
        #expect(p.host.playback.notice == .did(name: "Ben", .pause, to: nil))
        #expect(p.host.client.snapshot.state?.pausedBy == "b")
        #expect(p.guest.playback.wants(.seek, to: 900) == .handled)
        #expect(p.guest.playback.wants(.seek, to: 1200) == .handled)
        p.clock.advance(1500)
        #expect(p.host.player.roomAt == 1200 && abs(p.gap) <= 0.11)
        _ = p.guest.playback.wants(.play)
        p.clock.advance(2000)
        #expect(!p.guest.player.roomPaused && abs(p.gap) < 0.2)
    }

    @Test func tellsGuestsWhatTheHostDid() {
        let p = Party()
        p.begin()
        #expect(p.host.playback.wants(.pause) == .here)
        p.host.player.roomRest()
        p.clock.advance(400)
        #expect(p.guest.player.roomPaused && p.guest.playback.notice == .did(name: "Ann", .pause, to: nil))
        p.clock.advance(3100)
        #expect(p.guest.playback.notice == nil)
        #expect(p.host.playback.wants(.seek) == .here)
        p.host.player.roomAt = 600
        p.clock.advance(1000)
        #expect(abs(p.gap) <= 0.11)
        guard case .did("Ann", .seek, let to?) = p.guest.playback.notice else { Issue.record("no notice"); return }
        #expect(abs(to - 600) < 1)
    }

    @Test func closesASmallGapBySpeedAndALargeOneByAJump() {
        let p = Party()
        p.begin()
        p.clock.advance(3000)
        p.guest.player.jumps = []
        p.guest.player.roomAt -= 1
        p.clock.advance(1000)
        #expect(p.guest.player.factor > 1.01 && p.guest.player.jumps.isEmpty)
        p.clock.advance(60_000)
        #expect(abs(p.gap) < 0.1 && p.guest.player.factor == 1 && p.guest.player.jumps.isEmpty)
        p.guest.player.roomAt -= 20
        p.clock.advance(4000)
        #expect(p.guest.player.jumps.count == 1 && abs(p.gap) < 0.6)
    }

    @Test func holdsForAGuestWhoLoads() {
        let p = Party()
        p.begin()
        p.guest.player.roomLoading = true
        p.clock.advance(2500)
        #expect(p.host.playback.waitingFor == ["b"] && p.host.player.roomPaused)
        p.guest.player.roomLoading = false
        p.clock.advance(3000)
        #expect(p.host.playback.waitingFor.isEmpty && !p.host.player.roomPaused && !p.guest.player.roomPaused)
        // Nobody holds the room for ever.
        p.guest.player.roomLoading = true
        p.clock.advance(20_000)
        #expect(p.host.playback.waitingFor.isEmpty && !p.host.player.roomPaused)
    }

    @Test func theHostsLoadingShowsAtTheGuest() {
        let p = Party()
        p.begin()
        p.host.player.roomLoading = true
        p.clock.advance(1000)
        #expect(p.guest.playback.hostLoading && p.guest.player.roomPaused)
        p.host.player.roomLoading = false
        p.clock.advance(2000)
        #expect(!p.guest.playback.hostLoading && !p.guest.player.roomPaused)
    }

    @Test func onlyTheHostControlsWhenItSaysSo() {
        let p = Party(hostSettings: ["togetherHostOnlyControls": true])
        p.host.playback.start()
        p.clock.advance(2500)
        #expect(p.guest.playback.notice == .locked(name: "Ann"))
        #expect(p.guest.playback.wants(.pause) == .handled)
        #expect(p.guest.playback.notice == .onlyHost(name: "Ann"))
        p.clock.advance(500)
        #expect(!p.host.player.roomPaused && !p.relay.types("b").contains("cmd"))
        p.host.settings = [:]
        p.clock.advance(1500)
        #expect(p.guest.playback.notice == .unlocked(name: "Ann"))
    }

    @Test func startsByItselfWhenAsked() {
        let p = Party(hostSettings: ["togetherAutoStart": true])
        #expect(p.host.playback.autoStartAt != nil)
        p.host.playback.cancelAutoStart()
        p.clock.advance(6000)
        #expect(p.host.playback.autoStartAt == nil && !p.host.playback.begun)
        let q = Party(hostSettings: ["togetherAutoStart": true])
        q.clock.advance(8000)
        #expect(q.host.playback.begun && !q.guest.player.roomPaused)
    }

    @Test func aHostWhoLeavesSaysSoUnlessItOnlyMovesOn() {
        let p = Party()
        p.begin()
        p.host.playback.end(movingOn: true)
        p.clock.advance(200)
        #expect(!p.relay.types("a").contains("host-leaving"))
        let q = Party()
        q.begin()
        q.host.playback.end()
        q.clock.advance(200)
        #expect(q.relay.types("a").contains("host-leaving") && q.relay.state["mediaId"] == .null)
        #expect(q.guest.events.contains { if case .hostLeaving = $0 { true } else { false } })
    }

    @Test func aGuestAloneWatchesFreely() {
        let p = Party()
        p.begin()
        p.host.client.leave()
        p.clock.advance(1000)
        #expect(!p.guest.playback.inRoom && p.guest.playback.wants(.pause) == .here && !p.guest.player.roomPaused)
    }

    @Test func playsOnThroughADroppedRelayThatForgotTheRoom() {
        let p = Party()
        p.begin()
        p.clock.advance(20_000)
        let at = p.host.player.roomAt
        p.relay.refuse = true
        p.host.line?.cut()
        p.guest.line?.cut()
        p.relay.people = []; p.relay.host = nil; p.relay.started = false; p.relay.state = .null; p.relay.stateAt = nil
        p.clock.advance(2000)
        #expect(!p.host.playback.inRoom && !p.host.player.roomPaused && !p.guest.player.roomPaused)
        p.relay.refuse = false
        p.clock.advance(15_000)
        #expect(p.host.playback.inRoom && p.host.playback.isHost && p.relay.started)
        #expect(!p.host.playback.inLobby && !p.guest.playback.inLobby)
        #expect(!p.host.player.roomPaused && !p.guest.player.roomPaused)
        #expect(p.host.player.roomAt > at + 16 && abs(p.gap) < 0.6)
        _ = p.guest.playback.wants(.pause)
        p.clock.advance(500)
        #expect(p.host.player.roomPaused && p.guest.player.roomPaused)
    }

    @Test func aPointerReachesTheOthersOnly() {
        let p = Party()
        p.host.client.point(RoomPoint(x: 0.25, y: 0.5), visible: true, page: "home")
        p.clock.advance(100)
        func got(_ s: Seat) -> [RoomPointer] { s.events.compactMap { if case .pointer(let p) = $0 { p } else { nil } } }
        #expect(got(p.guest) == [RoomPointer(from: "a", name: "x", at: RoomPoint(x: 0.25, y: 0.5), visible: true, page: "home")] && got(p.host).isEmpty)
        #expect(RoomSettings(settings: nil).pointers && !RoomSettings(settings: ["togetherShareCursors": false]).pointers)
    }

    @Test func whoComesAfterTheOthersLeftJoinsTheFilmAsItRuns() {
        let p = Party()
        p.begin()
        p.guest.client.leave()
        p.clock.advance(1000)
        #expect(!p.host.playback.inRoom && !p.host.player.roomPaused)
        p.guest.client.join("ROOM22")
        p.clock.advance(6000)
        #expect(!p.host.playback.inLobby && !p.host.player.roomPaused && !p.guest.playback.inLobby && abs(p.gap) < 0.6)
    }
}
