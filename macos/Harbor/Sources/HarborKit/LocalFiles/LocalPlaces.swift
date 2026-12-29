import Foundation

/// How far a profile got in the files no title is known for. Only this Mac knows them, so they stay
/// out of the vault and Stremio (local-cw.ts).
public struct LocalPlaces: Codable, Hashable, Sendable {
    public struct Place: Codable, Hashable, Sendable {
        public var offsetMs: Int
        public var durationMs: Int
        public var at: Int
        public init(offsetMs: Int, durationMs: Int, at: Int) { self.offsetMs = offsetMs; self.durationMs = durationMs; self.at = at }
    }

    /// By the file's own id.
    public private(set) var places: [String: Place] = [:]
    static let most = 60

    public init() {}

    static func key(_ profile: String) -> String { "library.local.places.\(profile)" }

    public init(_ store: any Store, profile: String) {
        self = store.string(Self.key(profile)).flatMap { try? JSONDecoder().decode(Self.self, from: Data($0.utf8)) } ?? Self()
    }

    public func keep(_ store: any Store, profile: String) {
        if let d = try? JSONEncoder().encode(self) { store.set(String(decoding: d, as: UTF8.self), for: Self.key(profile)) }
    }

    public static func forget(_ store: any Store, profile: String) { store.remove(key(profile)) }

    public mutating func put(_ id: String, _ p: Place) {
        places[id] = p
        if places.count > Self.most, let oldest = places.min(by: { $0.value.at < $1.value.at }) { places[oldest.key] = nil }
    }
}

extension LocalLibrary {
    /// What to carry on with among the files: the last played of each title, or the episode after it
    /// when that one is done (use-local-cw.ts).
    public struct Carry: Hashable, Sendable {
        public var file: LocalFile
        public var offsetMs: Int
        public var durationMs: Int
    }

    /// A title in progress: what it is, how far, and when.
    public struct Watched: Sendable {
        public var file: LocalFile
        public var place: LocalPlaces.Place
        public init(file: LocalFile, place: LocalPlaces.Place) { self.file = file; self.place = place }
    }

    public func carryOn(_ watched: [Watched], point: Double?, most: Int = 20) -> [Carry] {
        var seen: Set<String> = [], out: [Carry] = []
        for w in watched.sorted(by: { $0.place.at > $1.place.at }) where out.count < most && !seen.contains(w.file.titleKey) {
            if positionFinished(timeOffset: w.place.offsetMs, duration: w.place.durationMs, point: point) {
                seen.insert(w.file.titleKey)
                if let next = after(w.file) { out.append(Carry(file: next, offsetMs: 0, durationMs: 0)) }
            } else if w.place.offsetMs > 0 {
                seen.insert(w.file.titleKey)
                out.append(Carry(file: w.file, offsetMs: w.place.offsetMs, durationMs: w.place.durationMs))
            }
        }
        return out
    }
}
