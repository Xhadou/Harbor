import Foundation

// Where every film and episode was left, each for itself (resume.ts): a show left in three episodes has
// three places. What this Mac noted, what the profile's vault carries and what Stremio holds are read
// into one book, the newest word on each winning.

/// "tt1|s2e3" for an episode, the title's id for a film (resume.ts entryKey).
public func placeKey(_ id: String, _ at: SeasonEpisode?) -> String { at.map { "\(id)|s\($0.season)e\($0.episode)" } ?? id }

public struct KeptPlaces: Hashable, Sendable {
    public struct Place: Hashable, Sendable {
        /// 0: whatever was kept before `t` is forgotten.
        public var ms: Int
        public var t: Int
        /// How long the video is; 0 where nobody said.
        public var duration: Int
        /// The part watched, where only that is known (a tracker's place).
        public var share: Double?

        public init(ms: Int, t: Int, duration: Int = 0, share: Double? = nil) { self.ms = ms; self.t = t; self.duration = duration; self.share = share }

        /// How far that is, 0...1, in a video of `runtimeMin` where the place itself doesn't say.
        public func part(runtimeMin: Int?) -> Double {
            if let share { return min(max(share, 0), 1) }
            let whole = duration > 0 ? duration : (runtimeMin ?? 0) * 60_000
            return whole > 0 ? min(Double(ms) / Double(whole), 1) : 0
        }
    }

    public private(set) var all: [String: Place]

    public init(_ all: [String: Place] = [:]) { self.all = all }

    /// The newer word wins; at the same moment the one that knows more.
    public mutating func note(_ key: String, _ p: Place) {
        if let had = all[key], had.t > p.t || had.t == p.t && (had.duration > 0 || p.duration == 0) { return }
        all[key] = p
    }

    public mutating func note(_ other: KeptPlaces) { for (k, p) in other.all { note(k, p) } }

    /// The newest place under any of the title's ids; nil once forgotten.
    public func place(_ ids: [String], _ at: SeasonEpisode?) -> Place? {
        var best: Place?
        for id in ids { if let p = all[placeKey(id, at)], best == nil || p.t > best!.t { best = p } }
        return best.flatMap { $0.ms > 0 || ($0.share ?? 0) > 0 ? $0 : nil }
    }

    /// The episode last played, with its time (resume.ts lastPlayedEpisode); specials don't count.
    public func last(_ ids: [String]) -> (at: SeasonEpisode, place: Place)? {
        var best: (SeasonEpisode, Place)?
        for (key, p) in all where p.ms > 0 && p.t > best?.1.t ?? -1 {
            guard let bar = key.lastIndex(of: "|"), ids.contains(String(key[..<bar])), let at = Self.episode(key[key.index(after: bar)...]), at.season >= 1 else { continue }
            best = (at, p)
        }
        return best
    }

    private static func episode(_ s: Substring) -> SeasonEpisode? {
        guard s.first == "s", let e = s.lastIndex(of: "e"), let a = Int(s[s.index(after: s.startIndex)..<e]), let b = Int(s[s.index(after: e)...]) else { return nil }
        return SeasonEpisode(season: a, episode: b)
    }

    /// Forgets a film's or an episode's place under each id; with `whole`, a title's every place.
    public mutating func forget(_ ids: [String], _ at: SeasonEpisode?, whole: Bool = false, t: Int) {
        var keys = Set(ids.map { placeKey($0, at) })
        if whole { for k in all.keys where ids.contains(where: { k == $0 || k.hasPrefix($0 + "|") }) { keys.insert(k) } }
        for k in keys where all[k] != nil { note(k, Place(ms: 0, t: t)) }
    }

    /// No more than `most`, the oldest gone first.
    public func newest(_ most: Int) -> KeptPlaces {
        guard all.count > most else { return self }
        return KeptPlaces(Dictionary(uniqueKeysWithValues: all.sorted { ($1.value.t, $0.key) < ($0.value.t, $1.key) }.prefix(most).map { ($0.key, $0.value) }))
    }

    // MARK: Where places come from

    /// The vault's `resume` store, with what was taken out of it.
    public init(watching: JSON?) {
        self.init()
        for (key, e) in storeItems(watching, "resume") {
            guard let v = e["v"]?.object, let t = v["t"]?.millis ?? e["t"]?.millis else { continue }
            note(key, Place(ms: v["ms"]?.millis ?? 0, t: t, share: v["pct"]?.looseDouble))
        }
        for (key, t) in watching?["resume"]?["gone"]?.object ?? JSON.Object() { if let t = t.millis { note(key, Place(ms: 0, t: t)) } }
        // The card's own entry says how long the video is.
        for (_, e) in storeItems(watching, "cw") {
            guard let v = e["v"]?.object, let id = v["id"]?.text, let ms = v["positionMs"]?.millis, let t = v["t"]?.millis ?? e["t"]?.millis, let whole = v["durationMs"]?.millis, whole > 0 else { continue }
            let at = v["season"]?.looseInt.flatMap { s in v["episode"]?.looseInt.map { SeasonEpisode(season: s, episode: $0) } }
            if v["type"]?.text != "movie", at == nil { continue }
            let key = placeKey(id, at)
            if let p = all[key], p.t == t, p.ms == ms { all[key]!.duration = whole }
        }
    }

    /// Stremio's one place for each title (home.tsx puts them beside the local ones).
    public init(library: [LibItem]) {
        self.init()
        for i in library {
            guard let s = i.state, !i.removed || i.temp else { continue }
            let film = i.type == "movie"
            let at = film ? nil : s.season.flatMap { a in s.episode.map { SeasonEpisode(season: a, episode: $0) } } ?? seasonEpisode(i.id, s.videoId)
            if !film, at == nil { continue }
            let t = s.lastWatched.map(isoMs).flatMap { $0 > 0 ? $0 : nil } ?? i.mtimeMs
            guard t > 0 else { continue }
            // Without a place it was played to its end, or nobody has been there.
            if s.timeOffset > 0 { note(placeKey(i.id, at), Place(ms: s.timeOffset, t: t, duration: s.duration)) } else if s.flaggedWatched > 0 { note(placeKey(i.id, at), Place(ms: 0, t: t)) }
        }
    }

    // MARK: Kept as text

    public init(text: String?) {
        self.init()
        for (k, v) in text.flatMap({ try? JSON(parsing: $0) })?.object ?? JSON.Object() {
            guard let a = v.array, a.count >= 2, let ms = a[0].millis, let t = a[1].millis else { continue }
            all[k] = Place(ms: ms, t: t, duration: a.count > 2 ? a[2].millis ?? 0 : 0)
        }
    }

    public var text: String {
        var o = JSON.Object()
        for (k, p) in all { o[k] = p.duration > 0 ? [JSON(p.ms), JSON(p.t), JSON(p.duration)] : [JSON(p.ms), JSON(p.t)] }
        return JSON.object(o).serialized
    }
}

/// What plays right now, noted every few seconds: should the app or the Mac go down, the next launch has it.
public struct PlaceNow: Hashable, Sendable {
    public var id: String
    public var type: String
    public var name: String
    public var poster: String?
    public var videoId: String
    public var offsetMs: Int
    public var durationMs: Int
    public var t: Int

    public init(id: String, type: String, name: String, poster: String?, videoId: String, offsetMs: Int, durationMs: Int, t: Int) {
        self.id = id; self.type = type; self.name = name; self.poster = poster; self.videoId = videoId
        self.offsetMs = offsetMs; self.durationMs = durationMs; self.t = t
    }

    public var key: String { placeKey(id, type == "movie" ? nil : seasonEpisode(id, videoId)) }

    public init?(text: String?) {
        guard let o = text.flatMap({ try? JSON(parsing: $0) })?.object, let id = o["id"]?.text, let type = o["type"]?.text, let video = o["videoId"]?.text,
              let ms = o["ms"]?.looseInt, let whole = o["duration"]?.looseInt, let t = o["t"]?.looseInt else { return nil }
        self.init(id: id, type: type, name: o["name"]?.text ?? "", poster: o["poster"]?.text, videoId: video, offsetMs: ms, durationMs: whole, t: t)
    }

    public var text: String {
        var o: JSON.Object = ["id": .string(id), "type": .string(type), "name": .string(name), "videoId": .string(videoId), "ms": JSON(offsetMs), "duration": JSON(durationMs), "t": JSON(t)]
        if let poster { o["poster"] = .string(poster) }
        return JSON.object(o).serialized
    }
}

/// This Mac's own book, one a profile. The place of what plays is a small note beside it, so a note every
/// four seconds writes next to nothing.
public struct PlaceBook: Sendable {
    /// How often what plays is noted, and how much it has to have moved (use-resume-autosave.ts).
    public static let everyMs = 4_000, leastMs = 1_500, from = 5_000, shortest = 150_000
    private static let most = 1500

    private let store: any Store
    private let profile: String

    public init(_ store: any Store, profile: String) { self.store = store; self.profile = profile }

    private var bookKey: String { "book.\(profile)" }
    private var nowKey: String { "now.\(profile)" }

    public var places: KeptPlaces { KeptPlaces(text: store.string(bookKey)) }
    public func keep(_ places: KeptPlaces) { store.set(places.newest(Self.most).text, for: bookKey) }

    public var now: PlaceNow? { PlaceNow(text: store.string(nowKey)) }
    public func note(_ p: PlaceNow?) { if let p { store.set(p.text, for: nowKey) } else { store.remove(nowKey) } }

    public func clear() { store.remove(bookKey); store.remove(nowKey) }
}
