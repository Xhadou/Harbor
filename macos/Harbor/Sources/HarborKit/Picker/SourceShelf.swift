import Foundation

/// The sources found for the last videos: opened again within half an hour they are there at once (picker-cache.ts).
public struct SourceShelf: Sendable {
    /// What a search ended with, before the settings rank it.
    public struct Kept: Sendable {
        public var streams: [Int: [AddonStream]]
        public var services: SourceServices
        public var failures: [AddonAnswer]
        public var asked: [String]

        public init(streams: [Int: [AddonStream]], services: SourceServices, failures: [AddonAnswer], asked: [String]) {
            self.streams = streams; self.services = services; self.failures = failures; self.asked = asked
        }

        var isEmpty: Bool { services.library.isEmpty && streams.allSatisfy(\.value.isEmpty) }
    }

    /// Everything that would make the same search come out otherwise.
    public struct Terms: Hashable, Sendable {
        var question: SourceQuestion
        var addons: [String], ranks: [String], services: [DebridSlug]
        var addonOrder: Bool

        public init(_ question: SourceQuestion, addons: [Addon], services: [DebridSlug], choices: StreamChoices) {
            self.question = question; self.services = services
            self.addons = addons.map { "\($0.id)|\($0.base)" }; ranks = choices.priority; addonOrder = choices.addonOrder
        }
    }

    static let most = 80, keeps = 30 * 60 * 1000
    private var all: [String: (kept: Kept, terms: Terms, at: Int)] = [:]
    private let now: @Sendable () -> Int

    public init(now: @escaping @Sendable () -> Int = nowMs) { self.now = now }

    public mutating func put(_ kept: Kept, for video: String, _ terms: Terms) {
        guard !kept.isEmpty else { return }
        let now = now()
        all = all.filter { now - $0.value.at <= Self.keeps }
        all[video] = (kept, terms, now)
        if all.count > Self.most, let oldest = all.min(by: { $0.value.at < $1.value.at }) { all[oldest.key] = nil }
    }

    public func get(_ video: String, _ terms: Terms) -> Kept? {
        guard let had = all[video], had.terms == terms, now() - had.at <= Self.keeps else { return nil }
        return had.kept
    }

    public mutating func drop(_ video: String) { all[video] = nil }
    public mutating func clear() { all = [:] }
    public var count: Int { let now = now(); return all.count { now - $0.value.at <= Self.keeps } }
}
