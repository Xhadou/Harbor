import Foundation
import Synchronization

/// How many questions OMDb was asked today (omdb.ts): its free key allows a thousand, counted to
/// midnight in Greenwich. Pages with many cards stop at nine tenths, so title pages keep some.
public final class OmdbBudget: Sendable {
    public struct State: Hashable, Sendable, Codable {
        public var used = 0
        public var limit = 1000
        public var resetAt = 0
        public var exhausted = false
        public var keyInvalid = false
    }

    public static let shared = OmdbBudget()
    private static let key = "harbor.omdb.budget"
    private struct Held { var state = State(); var store: Store? }
    private let held: Mutex<Held>
    private let now: @Sendable () -> Int

    public init(store: Store? = nil, now: @escaping @Sendable () -> Int = nowMs) {
        self.now = now
        held = Mutex(Held())
        if let store { keep(in: store) }
    }

    /// Carries on from what was counted before.
    public func keep(in store: Store) {
        let had = store.string(Self.key).flatMap { try? JSONDecoder().decode(State.self, from: Data($0.utf8)) }
        held.withLock { $0.store = store; if let had { $0.state = had } }
    }

    public var state: State { change { _ in } }

    @discardableResult private func change(_ edit: (inout State) -> Void) -> State {
        let t = now()
        return held.withLock { h in
            let before = h.state
            // A refused key stays refused into the next day.
            if t >= h.state.resetAt { h.state = State(resetAt: (t / dayLength + 1) * dayLength, keyInvalid: h.state.keyInvalid) }
            edit(&h.state)
            if h.state != before, let d = try? JSONEncoder().encode(h.state) { h.store?.set(String(decoding: d, as: UTF8.self), for: Self.key) }
            return h.state
        }
    }

    public func reset() { change { $0 = State(resetAt: $0.resetAt) } }
    /// Another key was saved: what was said of the one before no longer holds.
    public func newKey() { change { $0.keyInvalid = false; $0.exhausted = false } }

    /// `list`: for a page of cards, which leaves the day's last tenth alone.
    public func allows(list: Bool = false) -> Bool {
        let s = state
        return !s.exhausted && !s.keyInvalid && (!list || s.used < s.limit * 9 / 10)
    }

    func took(_ r: HTTPResponse) {
        if r.status == 401 {
            // Both a wrong key and a spent day are a 401; the words tell which.
            let spent = (r.json?["Error"]?.string).map(Self.saysSpent) ?? false
            change { if spent { $0.exhausted = true; $0.used = $0.limit } else { $0.keyInvalid = true } }
            return
        }
        guard r.ok, let o = r.json?.object else { return }
        let error = o.string("Response") == "False" ? o.string("Error") ?? "" : nil
        change {
            if let error, error.range(of: "invalid api key|no api key|not activated", options: [.regularExpression, .caseInsensitive]) != nil { $0.keyInvalid = true }
            else if let error, Self.saysSpent(error) { $0.exhausted = true; $0.used = $0.limit; $0.keyInvalid = false }
            else { $0.used += 1; if error == nil { $0.keyInvalid = false; $0.exhausted = false } }
        }
    }

    private static func saysSpent(_ e: String) -> Bool { e.range(of: "limit|exceeded|daily|reached", options: [.regularExpression, .caseInsensitive]) != nil }
}
