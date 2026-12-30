import Foundation

/// Addons asked for a video before Play is pressed (prefetch-request.ts). What they said waits a minute and a half
/// for the search that asks the same; one still on its way is waited for rather than asked again.
public actor AnswersAhead {
    private struct Asked {
        var work: Task<JSON, any Error>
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
        asked[key] = Asked(work: work)
        Task {
            // An addon that found nothing, or failed, is asked again by whoever needs it.
            let any = (try? await work.value)?["streams"]?.array?.isEmpty == false
            finished(key, any: any, keeps ?? self.keeps)
        }
    }

    private func finished(_ key: String, any: Bool, _ keeps: Duration) {
        if any { asked[key]?.until = .now + keeps } else { asked[key] = nil }
    }

    /// How many are still on their way.
    var awaited: Int { asked.values.count { $0.until == nil } }

    /// The answer, for the one who asks now: the next to ask has the addon asked anew.
    func take(_ key: String) async -> JSON? {
        guard let a = asked.removeValue(forKey: key), a.until.map({ $0 > .now }) ?? true else { return nil }
        return try? await a.work.value
    }
}
