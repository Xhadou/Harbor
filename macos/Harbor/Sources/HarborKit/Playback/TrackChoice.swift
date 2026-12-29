import Foundation

/// What is known of one audio or subtitle track when one is picked.
public struct TrackFacts: Hashable, Sendable {
    public var number: Int
    public var lang: String?
    public var title: String?
    public var codec: String?
    public var channels: Int?
    public var external = false
    public var isDefault = false
    public var forced = false

    public init(number: Int, lang: String? = nil, title: String? = nil, codec: String? = nil, channels: Int? = nil, external: Bool = false, isDefault: Bool = false, forced: Bool = false) {
        self.number = number; self.lang = lang; self.title = title; self.codec = codec; self.channels = channels
        self.external = external; self.isDefault = isDefault; self.forced = forced
    }
}

/// Which track a film starts with (track-preferences.ts, track-selection.ts).
public enum TrackChoice {
    private static let front = JSRegex(#"[:|]|\s+-\s+"#), brackets = JSRegex(#"\s*\([^()]*\)$"#), forcedWord = JSRegex(#"\bforced\b"#, "i")

    /// The language it says, or the one its title begins with ("French (Canada) - AC3 5.1").
    public static func lang(_ t: TrackFacts) -> String {
        let said = SubLang.normalize(t.lang)
        if !said.isEmpty, said != "und" { return said }
        let start = JS.trim(front.split(t.title ?? "")[0])
        for name in [start, JS.trim(brackets.replacingAll(in: start, with: ""))] where SubLang.isKnown(name) { return SubLang.normalize(name) }
        return ""
    }

    /// Only the foreign lines of it, by its mark or by its name.
    public static func isForced(_ t: TrackFacts) -> Bool { t.forced || forcedWord.test(t.title ?? "") }

    /// The best language first; of two in the same one, the one the file marks as its default.
    private static func best(_ tracks: [TrackFacts], _ langs: [String], lang: (TrackFacts) -> String) -> TrackFacts? {
        guard !langs.isEmpty else { return nil }
        var out: (track: TrackFacts, score: Int)?
        for t in tracks {
            let l = SubLang.score(lang(t), langs)
            guard l >= 0 else { continue }
            let score = l * 10 + (t.isDefault ? 1 : 0)
            if out.map({ score > $0.score }) ?? true { out = (t, score) }
        }
        return out?.track
    }

    public static func audio(_ tracks: [TrackFacts], langs: [String]) -> TrackFacts? { best(tracks.filter { !$0.forced }, langs, lang: lang) }

    /// One of the film's own, or one that lies beside it.
    public static func subtitle(_ tracks: [TrackFacts], langs: [String]) -> TrackFacts? { best(tracks.filter { !isForced($0) }, langs) { $0.lang ?? "" } }

    /// For a film heard in a language that is understood: only what is said in another.
    public static func forced(_ tracks: [TrackFacts], langs: [String]) -> TrackFacts? { best(tracks.filter(isForced), langs) { $0.lang ?? "" } }

    /// The film's own subtitle `kept` was: by number and language, by name, or by language alone.
    public static func again(_ tracks: [TrackFacts], number: Int?, lang: String?, title: String?) -> TrackFacts? {
        let own = tracks.filter { !$0.external && SubLang.normalize($0.lang) == SubLang.normalize(lang) }
        return own.first { $0.number == number } ?? own.first { title == nil || $0.title == title } ?? own.first
    }

    /// Whether one found online is to stand in for the subtitle that shows: for a language wanted more, or for
    /// one surely made for this release. `sure` is how well the found one fits (SubtitleOrder.Fit).
    public static func replaces(_ found: String, sure: Int, aligned: Bool, now: TrackFacts?, langs: [String], ownFirst: Bool) -> Bool {
        guard let now else { return true }
        let a = SubLang.score(found, langs), b = SubLang.score(now.lang ?? "", langs)
        if a != b { return a > b }
        // The film's own is taken to fit.
        return !now.external && !ownFirst && (aligned || sure > 3)
    }
}

/// The sound a film was heard in: with two tracks of a language, the very one (audio-choice.ts).
public struct KeptAudio: Hashable, Sendable {
    public var number: Int
    public var lang, title, codec: String?
    public var channels: Int?

    public init(_ t: TrackFacts) { number = t.number; lang = t.lang; title = t.title; codec = t.codec; channels = t.channels }

    private static func plain(_ s: String?) -> String { JS.lowercased(JS.trim(s ?? "")) }

    /// Nil where none is it, or where several could be and none has its number.
    public func find(in tracks: [TrackFacts]) -> TrackFacts? {
        let same = tracks.filter { t in
            Self.plain(t.lang) == Self.plain(lang) && Self.plain(t.title) == Self.plain(title) && Self.plain(t.codec) == Self.plain(codec)
                && (t.channels == nil || channels == nil || t.channels == channels)
        }
        return same.count == 1 ? same[0] : same.first { $0.number == number }
    }

    init?(_ o: JSON.Object?) {
        guard let o, let n = o.int("n") else { return nil }
        number = n; lang = o.string("l"); title = o.string("t"); codec = o.string("c"); channels = o.int("ch")
    }

    var json: JSON { .object(JSON.Object([("n", JSON(number)), ("l", JSON(lang)), ("t", JSON(title)), ("c", JSON(codec)), ("ch", JSON(channels))].filter { $0.1 != .null })) }
}

/// What the viewer set for one film or episode, for when that same file is opened again (playback-history.ts).
public struct FilmTracks: Hashable, Sendable {
    public var audio: KeptAudio?
    /// Seconds the sound is moved.
    public var audioDelay: Double?
    /// The frame rate a subtitle was made for, and which subtitle that is.
    public var rate: Double?
    public var rateOf: String?

    public init(audio: KeptAudio? = nil, audioDelay: Double? = nil, rate: Double? = nil, rateOf: String? = nil) {
        self.audio = audio; self.audioDelay = audioDelay; self.rate = rate; self.rateOf = rateOf
    }

    var isEmpty: Bool { audio == nil && audioDelay == nil && rate == nil }
}

/// `FilmTracks` by profile, film and file. A file goes by its release: a link can hold a sign-in, and is hashed.
public struct FilmTrackMemory: Sendable {
    static let limit = 300
    private let store: any Store
    private let now: @Sendable () -> Int

    public init(_ store: any Store, now: @escaping @Sendable () -> Int = { nowMs() }) { self.store = store; self.now = now }

    private func key(_ profile: String) -> String { "filmtracks.\(profile)" }
    private func all(_ profile: String) -> JSON.Object { store.string(key(profile)).flatMap { try? JSON(parsing: $0) }?.object ?? .init() }

    public func get(profile: String, film: String, file: String) -> FilmTracks? {
        guard let o = all(profile)[film]?.object, o.string("f") == file else { return nil }
        let out = FilmTracks(audio: KeptAudio(o.object("a")), audioDelay: o["d"]?.double.flatMap { abs($0) <= 60 ? $0 : nil },
                             rate: o["r"]?.double.flatMap { (1...240).contains($0) ? $0 : nil }, rateOf: o.string("s"))
        return out.isEmpty ? nil : out
    }

    public func change(profile: String, film: String, file: String, _ change: (inout FilmTracks) -> Void) {
        var next = get(profile: profile, film: film, file: file) ?? FilmTracks()
        change(&next)
        var o = all(profile)
        o[film] = next.isEmpty ? nil : .object(JSON.Object([
            ("f", .string(file)), ("a", next.audio?.json ?? .null), ("d", next.audioDelay.map { JSON($0) } ?? .null), ("r", next.rate.map { JSON($0) } ?? .null),
            ("s", JSON(next.rateOf)), ("at", JSON(now())),
        ].filter { $0.1 != .null }))
        if o.count > Self.limit {
            for (k, _) in o.map({ ($0.key, $0.value.object?.int("at") ?? 0) }).sorted(by: { $0.1 > $1.1 }).dropFirst(Self.limit) { o[k] = nil }
        }
        store.set(JSON.object(o).serialized, for: key(profile))
    }
}
