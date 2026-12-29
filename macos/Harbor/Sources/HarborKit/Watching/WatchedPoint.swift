import Foundation
import Synchronization

/// The Mac's names for when something counts as watched, in percent; null in either is "not chosen".
public let animeWatched = "animeWatchedThreshold"
public let titlesWatched = "nonAnimeWatchedThreshold"

/// The choices offered, in percent.
public let watchedPoints = Array(stride(from: 50, through: 100, by: 5))

/// A synced value as the Mac reads it: a real number held within 50 to 99, anything else not chosen. Many
/// players never report the last second, so 100 counts from 99 (watched-threshold.ts).
public func watchedPercent(_ v: JSON?) -> Double? {
    guard case .number(let n)? = v, let d = Double(n), d.isFinite else { return nil }
    return min(max(d, 50), 99)
}

/// The share of its length past which a title counts as watched, as the profile chose it. Null
/// where nobody has: each place then keeps the mark it always had (70% ticks, 90% finishes).
public struct WatchedPoints: Hashable, Sendable {
    public var titles: Double?
    public var anime: Double?

    public init(titles: Double? = nil, anime: Double? = nil) { self.titles = titles; self.anime = anime }

    public var chosen: Bool { titles != nil || anime != nil }
    public func of(anime isAnime: Bool) -> Double? { isAnime ? anime : titles }

    public init(settings: JSON.Object?) {
        self.init(
            titles: watchedPercent(settings?[titlesWatched]).map { $0 / 100 },
            anime: watchedPercent(settings?[animeWatched]).map { $0 / 100 }
        )
    }
}

/// Whether playback that got this far is watched: past the chosen point, else past 70% as always.
public func countsAsWatched(offsetMs: Int, durationMs: Int, point: Double?) -> Bool {
    if durationMs <= 0 { return false }
    let ratio = Double(offsetMs) / Double(durationMs)
    return point.map { ratio >= $0 } ?? (ratio > cwWatchedRatio)
}

/// Whether a place left before the point was chosen is already past it. Never without a chosen point.
public func pastPoint(_ state: LibState?, point: Double?) -> Bool {
    guard let point, let state else { return false }
    return countsAsWatched(offsetMs: state.timeOffset, durationMs: state.duration, point: point)
}

/// An id only an anime catalog gives (the Mac's test in watched-threshold.ts).
public func animeId(_ id: String) -> Bool {
    ["kitsu:", "mal:", "anilist:", "anidb:"].contains { id.startsWith($0) }
}

/// The titles found to be anime under an IMDb or TMDB id, which doesn't say so itself. Learned as
/// their pages open and kept, so a card, a page and the player all ask for the same point.
public final class AnimeTitles: Sendable {
    private struct Known { var order: [String]; var members: Set<String> }
    private let store: any Store
    private let known: Mutex<Known?>

    private static let key = "animeTitles"
    private static let max = 400

    public init(_ store: any Store) {
        self.store = store
        known = Mutex(nil)
    }

    private func load() -> Known {
        var order: [String] = []
        var members = Set<String>()
        for id in (store.string(Self.key) ?? "").split(on: "\n") where !id.isEmpty && members.insert(id).inserted { order.append(id) }
        return Known(order: order, members: members)
    }

    public func contains(_ id: String) -> Bool {
        animeId(id) || known.withLock { k in
            if k == nil { k = load() }
            return k!.members.contains(Self.stem(id))
        }
    }

    /// True when any of them was news.
    @discardableResult
    public func learn(_ titles: [String]) -> Bool {
        known.withLock { k in
            if k == nil { k = load() }
            let fresh = titles.filter { !animeId($0) }.map(Self.stem).filter { !k!.members.contains($0) }
            if fresh.isEmpty { return false }
            for id in fresh where k!.members.insert(id).inserted { k!.order.append(id) }
            while k!.order.count > Self.max { k!.members.remove(k!.order.removeFirst()) }
            store.set(k!.order.joined(separator: "\n"), for: Self.key)
            return true
        }
    }

    /// A video id's title: "tt1:2:3" is an episode of "tt1", "tmdb:5:1:1" one of "tmdb:5".
    private static func stem(_ id: String) -> String {
        let parts = id.split(on: ":")
        return (parts[0] == "tmdb" ? Array(parts.prefix(2)) : Array(parts.prefix(1))).joined(separator: ":")
    }
}
