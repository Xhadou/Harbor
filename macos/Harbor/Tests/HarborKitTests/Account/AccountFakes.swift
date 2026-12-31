import Foundation
import Synchronization
@testable import HarborKit

// What the account tests stand on: storage, the sync service and the network, all in memory.
// Nothing here reaches a real server.

/// The service in memory: one revision per document, a write on a stale one refused with the current (VaultFakes.kt).
final class FakeService: SyncDocs {
    private let state_ = Mutex<(docs: [String: (rev: Int, value: JSON)], writes: [String])>(([:], []))

    var writes: [String] { state_.withLock { $0.writes } }
    func clearWrites() { state_.withLock { $0.writes = [] } }
    func put(_ key: String, rev: Int, _ value: JSON) { state_.withLock { $0.docs[key] = (rev, value) } }
    func value(_ key: String) -> JSON? { state_.withLock { $0.docs[key]?.value } }
    func rev(_ key: String) -> Int? { state_.withLock { $0.docs[key]?.rev } }

    private static func doc(_ key: String, _ d: (rev: Int, value: JSON)) -> JSON.Object {
        ["key": .string(key), "rev": JSON(d.rev), "value": d.value]
    }

    func state() async throws -> [JSON] {
        state_.withLock { s in s.docs.sorted { $0.key < $1.key }.map { .object(Self.doc($0.key, $0.value)) } }
    }

    func push(_ key: String, baseRev: Int, value: JSON?) async throws -> JSON.Object? {
        state_.withLock { s in
            let rev = s.docs[key]?.rev ?? 0
            if rev != baseRev { return s.docs[key].map { Self.doc(key, $0) } ?? ["key": .string(key), "rev": 0, "value": nil] }
            s.writes.append(key)
            if let value { s.docs[key] = (rev + 1, value) } else { s.docs[key] = nil }
            return nil
        }
    }
}

/// `FakeService` where the answer to the first write is lost on its way; what was written is there, or never came through.
final class LosesTheAnswer: SyncDocs {
    let inner: FakeService
    private let lands: Bool, left: Mutex<Int>, before: @Sendable (JSON?) -> Void
    init(_ inner: FakeService, lands: Bool = true, times: Int = 1, before: @escaping @Sendable (JSON?) -> Void = { _ in }) { self.inner = inner; self.lands = lands; left = Mutex(times); self.before = before }
    func state() async throws -> [JSON] { try await inner.state() }
    func push(_ key: String, baseRev: Int, value: JSON?) async throws -> JSON.Object? {
        before(value)
        let lost = left.withLock { n in defer { n -= 1 }; return n > 0 }
        if !lost { return try await inner.push(key, baseRev: baseRev, value: value) }
        if lands { _ = try await inner.push(key, baseRev: baseRev, value: value) }
        throw HarborError(status: 0, code: "network", message: "x")
    }
}

/// Canned answers by request; every request is kept to look at.
final class StubHTTP: HTTPClient {
    let titleService = TitleService(base: "https://harbor.invalid", near: nil)
    private let sent_ = Mutex<[HTTPRequest]>([])
    private let answer: @Sendable (HTTPRequest) async throws -> HTTPResponse

    init(_ answer: @escaping @Sendable (HTTPRequest) async throws -> HTTPResponse) { self.answer = answer }

    var sent: [HTTPRequest] { sent_.withLock { $0 } }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        sent_.withLock { $0.append(request) }
        return try await answer(request)
    }
}

/// A clock a test moves by hand.
final class TestClock: Sendable {
    private let t: Mutex<Int>
    init(_ start: Int = 1_700_000_000_000) { t = Mutex(start) }
    var now: Int { t.withLock { $0 } }
    func advance(_ ms: Int) { t.withLock { $0 += ms } }
    var read: @Sendable () -> Int { { self.now } }
}

let testVaultKey = Data((0..<32).map { UInt8(truncatingIfNeeded: $0 * 7 + 3) })

/// An account `acct` signed in on a store, its vault key on the secrets, and a vault over `service`.
func unlockedVault(
    account: String = "acct", store: MemoryStore = MemoryStore(), secrets: MemoryStore = MemoryStore(), service: FakeService = FakeService(),
    now: @escaping @Sendable () -> Int = nowMs
) -> (store: MemoryStore, secrets: MemoryStore, service: FakeService, vault: Vault) {
    store.set(account, for: "harborUserId")
    secrets.set(testVaultKey.base64EncodedString(), for: "vaultKey.\(account)")
    let harbor = HarborAccount(store: store, secrets: secrets, http: StubHTTP { _ in throw Unreachable() }, api: "https://harbor.test")
    return (store, secrets, service, Vault(store: store, secrets: secrets, harbor: harbor, sync: service, now: now))
}

extension JSON {
    static func parse(_ s: String) -> JSON { try! JSON(parsing: s) }
}

/// A draft with just a name, and the colour the form would start with.
func named(_ name: String, _ profiles: [Profile]) -> ProfileDraft {
    var d = ProfileDraft(colour: freeColour(taken: profiles.map(\.color)))
    d.name = name
    return d
}
