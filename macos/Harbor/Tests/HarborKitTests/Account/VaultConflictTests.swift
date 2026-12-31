import Foundation
import Synchronization
import Testing
@testable import HarborKit

/// The service as service/src/sync.ts has it: a new document starts from a mark no document ever reached.
private final class CountingService: SyncDocs {
    private struct Held { var docs: [String: (rev: Int, value: JSON)] = [:]; var mark = 1_000, asked = 0, sent = 0, loses = 0 }
    private let held = Mutex(Held())
    /// Runs once, before the next write is looked at.
    private let first = Mutex<(@Sendable () async -> Void)?>(nil)

    private static func doc(_ key: String, _ rev: Int, _ value: JSON) -> JSON.Object { ["key": .string(key), "rev": JSON(rev), "value": value] }
    func doc(_ key: String) -> JSON.Object? { held.withLock { h in h.docs[key].map { Self.doc(key, $0.rev, $0.value) } } }
    func rev(_ key: String) -> Int { held.withLock { $0.docs[key]?.rev ?? 0 } }
    var all: [JSON] { held.withLock { h in h.docs.map { .object(Self.doc($0.key, $0.value.rev, $0.value.value)) } } }
    @discardableResult
    func write(_ key: String, _ baseRev: Int, _ value: JSON?) -> JSON.Object? {
        held.withLock { h in
            h.mark += 1
            let there = h.docs[key]
            if (there?.rev ?? 0) != baseRev { return Self.doc(key, there?.rev ?? 0, there?.value ?? nil) }
            h.docs[key] = value.map { (baseRev == 0 ? h.mark : baseRev + 1, $0) }
            return nil
        }
    }
    func before(_ f: (@Sendable () async -> Void)?) { first.withLock { $0 = f } }
    func loseAnswers(_ n: Int) { held.withLock { $0.loses = n } }
    /// Questions and writes since the last time.
    func counts() -> [Int] { held.withLock { h in defer { h.asked = 0; h.sent = 0 }; return [h.asked, h.sent] } }

    func state() async throws -> [JSON] { held.withLock { $0.asked += 1 }; return all }
    func push(_ key: String, baseRev: Int, value: JSON?) async throws -> JSON.Object? {
        held.withLock { $0.sent += 1 }
        if let f = first.withLock({ let f = $0; $0 = nil; return f }) { await f() }
        let answer = write(key, baseRev, value)
        if held.withLock({ h in defer { h.loses = max(0, h.loses - 1) }; return h.loses > 0 }) { throw HarborError(status: 0, code: "network", message: "x") }
        return answer
    }
}

/// The same numbers for the same seed.
private struct Seeded: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 {
        s &+= 0x9E37_79B9_7F4A_7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

private extension Vault {
    func tick(_ name: String) async throws -> Bool { try await writeServices("p", [name: true]) }
    func note(_ name: String) async throws -> Bool { try await editSealedIf("p", "sealed.library") { $0[name] = true; return true } }
}

/// A change starts from the document as this device last knew it: nothing another device wrote may be lost by that.
struct VaultConflictTests {
    private let service = CountingService()

    private func device(_ store: MemoryStore = MemoryStore(), on service: CountingService? = nil) -> Vault {
        store.set("acct", for: "harborUserId")
        let secrets = MemoryStore(["vaultKey.acct": testVaultKey.base64EncodedString()])
        let harbor = HarborAccount(store: store, secrets: secrets, http: StubHTTP { _ in throw Unreachable() }, api: "https://harbor.test")
        return Vault(store: store, secrets: secrets, harbor: harbor, sync: service ?? self.service)
    }
    private func pull(_ v: Vault) async { await v.ingest(service.all) }
    private func ticked() -> Set<String> { Set(service.doc("p:services")?["value"]?.object?.keys ?? []) }
    private func noted() async -> Set<String> {
        let v = device()
        await pull(v)
        return Set(await v.open("p", "sealed.library")?.object?.keys ?? [])
    }

    @Test func aKnownDocumentIsSentAtOnce() async throws {
        let mac = device()
        _ = try await (mac.tick("a"), mac.note("a"))
        await pull(mac)
        _ = service.counts()
        for n in ["b", "c", "d"] { #expect(try await mac.tick(n)); #expect(try await mac.note(n)) }
        #expect(service.counts() == [0, 6])
        #expect(ticked() == ["a", "b", "c", "d"])
        #expect(await noted() == ["a", "b", "c", "d"])
    }

    @Test func oneThatIsntKnownIsAskedForFirst() async throws {
        _ = try await device().tick("theirs")
        _ = service.counts()
        #expect(try await device().tick("mine"))
        #expect(service.counts() == [1, 1])
        #expect(ticked() == ["theirs", "mine"])
    }

    @Test func whatAnotherDeviceWroteMeanwhileStays() async throws {
        let mac = device(), phone = device()
        _ = try await (mac.tick("a"), mac.note("a"))
        await pull(mac); await pull(phone)
        _ = try await (phone.tick("phone"), phone.note("phone"))
        _ = try await (mac.tick("mac"), mac.note("mac"))
        _ = try await (phone.tick("again"), phone.note("again"))
        #expect(ticked() == ["a", "phone", "mac", "again"])
        #expect(await noted() == ["a", "phone", "mac", "again"])
    }

    @Test func anotherDeviceAMomentQuickerIsMergedWith() async throws {
        let mac = device(), phone = device()
        _ = try await mac.tick("a")
        await pull(mac); await pull(phone)
        service.before { _ = try? await phone.tick("phone") }
        #expect(try await mac.tick("mac"))
        #expect(ticked() == ["a", "phone", "mac"])
    }

    @Test func aLostAnswerLosesNothing() async throws {
        let mac = device()
        _ = try await mac.tick("a")
        await pull(mac)
        service.loseAnswers(1)
        await #expect(throws: HarborError.self) { try await mac.tick("b") }
        _ = try await device().tick("phone")
        #expect(try await mac.tick("c"))
        // The one whose answer was lost had arrived.
        #expect(ticked() == ["a", "b", "phone", "c"])
    }

    @Test func oneThatWasClearedAndMadeAnewIsNotTakenForTheOld() async throws {
        let mac = device()
        _ = try await mac.tick("old")
        await pull(mac)
        service.write("p:services", service.rev("p:services"), nil)
        #expect(try await mac.tick("mac"))
        #expect(ticked() == ["mac"])
        await pull(mac)
        service.write("p:services", service.rev("p:services"), nil)
        _ = try await device().tick("new")
        #expect(try await mac.tick("late"))
        #expect(ticked() == ["new", "late"])
    }

    @Test func nothingToSendIsNeverDecidedByACopyThatIsBehind() async throws {
        let mac = device(), phone = device()
        _ = try await mac.writeSealedSetting("p", "tmdbKey", "one")
        await pull(mac); await pull(phone)
        _ = try await phone.writeSealedSetting("p", "tmdbKey", "two")
        // By its own copy the Mac has "one" already.
        #expect(try await mac.writeSealedSetting("p", "tmdbKey", "one"))
        let other = device()
        await pull(other)
        #expect(await other.sealedSetting("p", "tmdbKey") == "one")
        _ = service.counts()
        #expect(try await mac.writeSealedSetting("p", "tmdbKey", "one"))
        #expect(service.counts() == [1, 0])
    }

    @Test func aDocumentUnderAnotherKeyIsLeftAlone() async throws {
        let mac = device(), key = "p:sealed.library"
        _ = try await mac.note("a")
        await pull(mac)
        let foreign = VaultCrypto.sealVault(VaultCrypto.newVaultKey(), context: "acct|p|sealed.library", plain: "{}")
        service.write(key, service.rev(key), foreign)
        #expect(try await !mac.note("b"))
        #expect(service.doc(key)?["value"] == foreign)
        // And one that could not be opened when it was pulled is looked at again.
        let late = device()
        await pull(late)
        service.write(key, service.rev(key), nil)
        #expect(try await late.note("c"))
        #expect(await noted() == ["c"])
    }

    @Test func afterASignOutNothingIsKnown() async throws {
        let store = MemoryStore(), mac = device(store)
        _ = try await mac.tick("a")
        await pull(mac)
        await mac.forget()
        _ = service.counts()
        _ = try await mac.tick("b")
        #expect(service.counts() == [1, 1])
        #expect(ticked() == ["a", "b"])
    }

    /// Someone else signs in while a change is on its way: it is not kept for them.
    @Test func aChangeIsNotKeptForAnotherAccount() async throws {
        let store = MemoryStore(), mac = device(store)
        _ = try await mac.tick("a")
        await pull(mac)
        let before = store.string("vaultDocs")
        service.before { store.set("next", for: "harborUserId") }
        #expect(try await mac.tick("b"))
        #expect(store.string("vaultDocs") == before)
        // Back again, the Mac still goes by what it knew, and nothing is lost by that.
        store.set("acct", for: "harborUserId")
        #expect(try await mac.tick("c"))
        #expect(ticked() == ["a", "b", "c"])
    }

    /// Someone else signs in after a first try was refused: the second would be made with their session.
    @Test func aChangeIsNotSentToAnotherAccount() async throws {
        let store = MemoryStore(), mac = device(store), phone = device()
        _ = try await mac.tick("a")
        await pull(mac); await pull(phone)
        service.before { _ = try? await phone.tick("phone"); store.set("next", for: "harborUserId") }
        _ = service.counts()
        #expect(try await !mac.tick("b"))
        // Theirs and the refused one.
        #expect(service.counts()[1] == 2)
        #expect(ticked() == ["a", "phone"])
    }

    @Test func tooLargeIsNeverDecidedByACopyThatIsBehind() async throws {
        let mac = device(), phone = device(), room = SyncLimits.limit("p:services") - 60
        func fill(_ v: Vault, _ size: Int) async throws { _ = try await v.writeServices("p", ["much": .string(String(repeating: "x", count: size))]) }
        try await fill(mac, room)
        await pull(mac); await pull(phone)
        try await fill(phone, 1)
        // There is room by now.
        #expect(try await mac.tick(String(repeating: "a", count: 80)))
        #expect(await mac.leftBehind.isEmpty)
        try await fill(phone, room - 80)
        let late = device()
        await pull(late)
        _ = service.counts()
        do { _ = try await late.tick(String(repeating: "b", count: 80)); Issue.record("it was sent") } catch let e as HarborError { #expect(e.code == "too_large") }
        // Looked again, and sent nothing.
        #expect(service.counts() == [1, 0])
        #expect(await late.leftBehind == ["p:services": 1])
    }

    @Test func manyAtOnceOnOneDeviceAllArrive() async throws {
        let mac = device()
        _ = try await mac.tick("a")
        await pull(mac)
        let sent = await withTaskGroup(of: String?.self) { group in
            for i in 0..<4 { group.addTask { (try? await mac.tick("n\(i)")) == true ? "n\(i)" : nil } }
            return await group.reduce(into: Set<String>()) { if let n = $1 { $0.insert(n) } }
        }
        #expect(sent.count >= 3)
        #expect(ticked().isSuperset(of: sent.union(["a"])))
    }

    /// Whatever the order of changes, pulls, clears and lost answers: what was reported as sent is there.
    @Test func nothingReportedAsSentIsEverLost() async throws {
        for seed in 1...150 {
            var r = Seeded(s: UInt64(seed))
            let service = CountingService(), devices = (0..<3).map { _ in device(on: service) }
            let must = Mutex<Set<String>>([])
            var stale: [Int: (asked: Int, docs: [JSON])] = [:]
            @Sendable func change(_ name: String, _ v: Vault) async { if (try? await v.tick(name)) == true { must.withLock { _ = $0.insert(name) } } }
            for step in 0..<40 {
                let i = Int.random(in: 0..<3, using: &r), v = devices[i]
                switch Int.random(in: 0..<12, using: &r) {
                case 0, 1: await v.ingest(service.all)
                case 2: stale[i] = (await v.asks(), service.all)
                // An answer that took its time arrives after what was done meanwhile, and says when it was asked for, or doesn't.
                case 3: if let s = stale[i] { await v.ingest(s.docs, asked: Bool.random(using: &r) ? s.asked : nil) }
                case 4: service.loseAnswers(1); await change("s\(step)", v); service.loseAnswers(0)
                case 5:
                    let other = devices[(i + 1) % 3]
                    service.before { await change("q\(step)", other) }
                    await change("s\(step)", v)
                    service.before(nil)
                case 6:
                    if Int.random(in: 0..<4, using: &r) == 0, service.rev("p:services") > 0 {
                        service.write("p:services", service.rev("p:services"), nil)
                        must.withLock { $0 = [] }
                    }
                default: await change("s\(step)", v)
                }
                let lost = must.withLock { $0 }.subtracting(service.doc("p:services")?["value"]?.object?.keys ?? [])
                try #require(lost.isEmpty, "seed \(seed), step \(step)")
            }
        }
    }
}

/// Asking whether anything changed (service/src/sync.ts `state`), against a service that answers as it does.
struct UnchangedStateTests {
    private final class Service: Sendable {
        let now = Mutex<(changes: Int?, value: String)>((100, "a"))
        /// Runs once, while an answer is on its way.
        let onItsWay = Mutex<(@Sendable () async -> Void)?>(nil)
        /// "Unchanged" comes with another count than was asked about.
        let misnames = Mutex(false)
        func set(_ changes: Int?, _ value: String) { now.withLock { $0 = (changes, value) } }
    }
    private let service = Service()

    private func account() async -> (HarborAccount, StubHTTP) {
        let http = StubHTTP { [service] r in
            let (changes, value) = service.now.withLock { $0 }
            if let f = service.onItsWay.withLock({ let f = $0; $0 = nil; return f }) { await f() }
            let since = r.url.split(separator: "=").last.flatMap { Int($0) }
            if let changes, since == changes { return HTTPResponse(200, #"{"serverTime":"x","changes":\#(service.misnames.withLock { $0 } ? changes + 1 : changes),"unchanged":true}"#) }
            return HTTPResponse(200, #"{"rev":1,\#(changes.map { #""changes":\#($0),"# } ?? "")"docs":[{"key":"p:services","rev":1,"value":{"\#(value)":true}}]}"#)
        }
        let harbor = HarborAccount(store: MemoryStore(), secrets: MemoryStore(), http: http, api: "https://h.test")
        await harbor.adopt(SignedSession(token: "t", refresh: "r", id: "one", username: "One"))
        return (harbor, http)
    }
    private func held(_ docs: [JSON]) -> String? { docs.first?["value"]?.object?.keys.first }
    private func asked(_ http: StubHTTP) -> [String] { http.sent.map { String($0.url.dropFirst("https://h.test/sync/v1/".count)) } }

    @Test func whatDidntChangeIsntSentAgain() async throws {
        let (harbor, http) = await account()
        let first = try await harbor.state()
        #expect(try await harbor.state() == first)
        #expect(asked(http) == ["state", "state?since=100"])
        service.set(101, "b")
        #expect(held(try await harbor.state()) == "b")
        #expect(held(try await harbor.state()) == "b")
        #expect(asked(http).last == "state?since=101")
        // The database put back to an earlier day counts lower, which is a change like any other.
        service.set(90, "old")
        #expect(held(try await harbor.state()) == "old")
    }

    @Test func aServiceThatDoesntCountIsAskedForEverything() async throws {
        service.set(nil, "a")
        let (harbor, http) = await account()
        for _ in 0..<3 { #expect(held(try await harbor.state()) == "a") }
        #expect(asked(http) == ["state", "state", "state"])
        // Nor after one that did.
        service.set(5, "a"); _ = try await harbor.state()
        service.set(nil, "a"); _ = try await harbor.state(); _ = try await harbor.state()
        #expect(asked(http).last == "state")
    }

    @Test func anotherAccountStartsAnew() async throws {
        let (harbor, http) = await account()
        _ = try await harbor.state()
        await harbor.adopt(SignedSession(token: "t2", refresh: "r2", id: "two", username: "Two"))
        service.set(100, "theirs")
        #expect(held(try await harbor.state()) == "theirs")
        #expect(asked(http).last == "state")
    }

    /// "Unchanged" is said of one account and comes in when another is on, or names another count: everything is asked for.
    @Test func unchangedCountsOnlyForWhatWasAsked() async throws {
        let (harbor, http) = await account()
        _ = try await harbor.state()
        let next = SignedSession(token: "t2", refresh: "r2", id: "two", username: "Two")
        service.onItsWay.withLock { [service] in $0 = { await harbor.adopt(next); service.set(100, "theirs") } }
        #expect(held(try await harbor.state()) == "theirs")
        #expect(asked(http).suffix(2) == ["state?since=100", "state"])
        _ = try await harbor.state()
        service.misnames.withLock { $0 = true }
        #expect(held(try await harbor.state()) == "theirs")
        #expect(asked(http).suffix(2) == ["state?since=100", "state"])
    }

    /// The answer for one account comes in when another is on: it is not kept for that one.
    @Test func anAnswerThatComesLateIsKeptForNobody() async throws {
        let (harbor, http) = await account()
        let next = SignedSession(token: "t2", refresh: "r2", id: "two", username: "Two")
        service.onItsWay.withLock { $0 = { await harbor.adopt(next) } }
        _ = try await harbor.state()
        service.set(100, "theirs")
        #expect(held(try await harbor.state()) == "theirs")
        #expect(asked(http).last == "state")
    }

    @Test func aFailureToReachItIsSaidAsOne() async throws {
        let harbor = HarborAccount(store: MemoryStore(), secrets: MemoryStore(), http: StubHTTP { _ in throw Unreachable() }, api: "https://h.test")
        await harbor.adopt(SignedSession(token: "t", refresh: "r", id: "one", username: "One"))
        do { _ = try await harbor.state(); Issue.record("it answered") } catch let e as HarborError { #expect(e.code == "network") }
    }
}
