import Foundation

/// Addons asked for a video before Play is pressed (prefetch-request.ts). What they said waits a minute and a half
/// for the search that asks the same; one still on its way is waited for rather than asked again.
public actor AnswersAhead {
    private struct Asked {
        var work: Task<JSON, any Error>
        var since: ContinuousClock.Instant
        var answered: ContinuousClock.Instant?
        /// Until when a finished answer is good; nil while it is on its way.
        var until: ContinuousClock.Instant?
    }

    private var asked: [String: Asked] = [:]
    private let keeps: Duration

    public init(keeps: Duration = .seconds(90)) { self.keeps = keeps }

    func begin(_ key: String, keeps: Duration? = nil, _ load: @escaping @Sendable () async throws -> JSON) {
        let now = ContinuousClock.now
        asked = asked.filter { $0.value.until.map { $0 > now } ?? true }
        guard asked[key] == nil else { return }
        let work = Task { try await load() }
        asked[key] = Asked(work: work, since: now)
        Task {
            // An addon that found nothing, or failed, is asked again by whoever needs it.
            let any = (try? await work.value)?["streams"]?.array?.isEmpty == false
            finished(key, any: any, keeps ?? self.keeps)
        }
    }

    private func finished(_ key: String, any: Bool, _ keeps: Duration) {
        if any { asked[key]?.answered = .now; asked[key]?.until = .now + keeps } else { asked[key] = nil }
    }

    /// What the addons of a search have had already, before it begins.
    public struct Head: Sendable {
        /// Since when every one of them has been asked.
        public var since: ContinuousClock.Instant
        /// Those that have answered, by their place among the addons, and when the first of them did.
        public var ready: Set<Int>
        public var first: ContinuousClock.Instant?
    }

    /// `keys`: what will be asked, by the addon's place. Nil unless all of it is on its way or here already.
    func head(_ keys: [Int: String]) -> Head? {
        let now = ContinuousClock.now
        // Two that ask the same get one answer between them: the other is asked anew.
        guard !keys.isEmpty, Set(keys.values).count == keys.count else { return nil }
        var head = Head(since: now, ready: [])
        var latest: ContinuousClock.Instant?
        for (place, key) in keys {
            guard let a = asked[key], a.until.map({ $0 > now }) ?? true else { return nil }
            latest = latest.map { max($0, a.since) } ?? a.since
            if let at = a.answered {
                head.ready.insert(place)
                head.first = head.first.map { min($0, at) } ?? at
            }
        }
        head.since = latest ?? now
        return head
    }

    /// How many are still on their way.
    var awaited: Int { asked.values.count { $0.until == nil } }

    /// The answer, for the one who asks now: the next to ask has the addon asked anew.
    func take(_ key: String) async -> JSON? {
        guard let a = asked.removeValue(forKey: key), a.until.map({ $0 > .now }) ?? true else { return nil }
        return try? await a.work.value
    }
}
