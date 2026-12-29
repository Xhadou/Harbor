import Foundation

// Which audio and subtitles a playback starts with, by the Mac's rules (track-preferences.ts):
// what was chosen for the show comes first, then the profile's own languages from its Mac.

/// ISO 639-2 bibliographic codes, which only their terminology twins are known by.
private let bibliographic: [String: String] = [
    "fre": "fra", "ger": "deu", "chi": "zho", "dut": "nld", "gre": "ell", "per": "fas", "rum": "ron",
    "cze": "ces", "slo": "slk", "alb": "sqi", "arm": "hye", "baq": "eus", "bur": "mya", "geo": "kat",
    "ice": "isl", "mac": "mkd", "mao": "mri", "may": "msa", "wel": "cym", "tib": "bod",
]

/// The ISO 639-1 codes, in order (`Locale.getISOLanguages()`).
private let isoLanguages: [String] = """
    aa ab ae af ak am an ar as av ay az ba be bg bh bi bm bn bo br bs ca ce ch co cr cs cu cv cy da de dv dz ee el en eo es \
    et eu fa ff fi fj fo fr fy ga gd gl gn gu gv ha he hi ho hr ht hu hy hz ia id ie ig ii ik io is it iu ja jv ka kg ki kj \
    kk kl km kn ko kr ks ku kv kw ky la lb lg li ln lo lt lu lv mg mh mi mk ml mn mr ms mt my na nb nd ne ng nl nn no nr nv \
    ny oc oj om or os pa pi pl ps pt qu rm rn ro ru rw sa sc sd se sg si sk sl sm sn so sq sr ss st su sv sw ta te tg th ti \
    tk tl tn to tr ts tt tw ty ug uk ur uz ve vi vo wa wo xh yi yo za zh zu
    """.split(separator: " ").map(String.init)

private let threeToTwo: [String: String] = {
    var map: [String: String] = [:]
    for l in isoLanguages { if let three = Locale.LanguageCode(l).identifier(.alpha3) { map[three] = l } }
    return map
}()

private let englishNames: [(code: String, name: String)] = {
    let english = Locale(identifier: "en")
    return isoLanguages.compactMap { l in english.localizedString(forLanguageCode: l).map { (l, $0) } }
}()

/// One key per language, whatever the source wrote: "eng", "en", "en-US" and "English" agree.
public func langKey(_ code: String?) -> String {
    let c = (code?.trimmed.lowercased() ?? "").replacingOccurrences(of: "_", with: "-")
    if c.isEmpty || c == "und" || c == "unknown" { return "und" }
    if c == "pob" || c == "pt-br" || c == "ptbr" || c.contains("brazil") { return "pt-BR" }
    if c == "zht" || c == "zh-tw" || c == "zh-hant" || c == "chinese (traditional)" { return "zh-TW" }
    let base = c.substringBefore("-")
    if base.length == 2 { return base }
    if base.length == 3 { return threeToTwo[bibliographic[base] ?? base] ?? base }
    // A name ("English"): find the language it names.
    return englishNames.first { $0.name.equalsIgnoringCase(c) }?.code ?? c
}

/// The language's name in `locale`'s language.
public func langName(_ key: String, in locale: Locale = .current) -> String {
    switch key {
    case "und": return "Unknown language"
    case "pt-BR": return "Portuguese (Brazil)"
    case "zh-TW": return "Chinese (Traditional)"
    default:
        let tag = key.substringBefore("-")
        let isCode = (2...8).contains(tag.length) && tag.utf8.allSatisfy { isLetterByte($0) }
        if isCode, let name = locale.localizedString(forLanguageCode: tag.lowercased()), !name.isBlank, !name.equalsIgnoringCase(key) {
            return String(name.prefix(1)).uppercased() + name.dropFirst()
        }
        return key.uppercased()
    }
}

private func isLetterByte(_ b: UInt8) -> Bool { (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) }

/// The languages that come first: the device's own, then English.
public func preferredLangs(deviceLanguage: String = Locale.current.language.languageCode?.identifier ?? "") -> [String] {
    var out = [langKey(deviceLanguage)]
    if out[0] != "en" { out.append("en") }
    return out
}

/// A profile's audio and subtitle languages, as its Mac set them (Settings › Player), as language keys.
public struct TrackDefaults: Hashable, Sendable {
    public var subLangs: [String]
    public var audioLangs: [String]
    public var subsOff: Bool
    /// Read from the profile's Mac, rather than the device's language.
    public var fromMac: Bool

    public init(subLangs: [String], audioLangs: [String], subsOff: Bool, fromMac: Bool = false) {
        self.subLangs = subLangs; self.audioLangs = audioLangs; self.subsOff = subsOff; self.fromMac = fromMac
    }

    /// No Mac settings to go by: the device's own language, then English.
    public static func fallback(deviceLanguage: String = Locale.current.language.languageCode?.identifier ?? "") -> TrackDefaults {
        let langs = preferredLangs(deviceLanguage: deviceLanguage)
        return TrackDefaults(subLangs: langs, audioLangs: langs, subsOff: false)
    }

    /// From the profile's synced `settings` document; what it leaves out falls back as the Mac's does.
    public static func from(_ settings: JSON.Object?, deviceLanguage: String = Locale.current.language.languageCode?.identifier ?? "") -> TrackDefaults {
        guard let settings else { return fallback(deviceLanguage: deviceLanguage) }
        func list(_ field: String) -> [String] {
            (settings[field]?.array ?? []).compactMap { $0.text?.trimmed.nilIfEmpty }
        }
        let general = list("preferredLanguages")
        let subs = [list("preferredSubLangs"), general, ["English"]].first { !$0.isEmpty }!
        let audio = [list("preferredAudioLangs"), general, ["English"]].first { !$0.isEmpty }!
        let off = settings["subtitlesOffByDefault"]?.looseBool ?? false
        // "Original" stays as written: it means the title's own language, known only at playback.
        return TrackDefaults(subLangs: subs.map(macLangKey), audioLangs: audio.map(macLangKey), subsOff: off, fromMac: true)
    }
}

/// The Mac's audio setting for "the title's own language" (audio-language.ts).
public let originalLanguage = "Original"

private func macLangKey(_ name: String) -> String { name == originalLanguage ? originalLanguage : langKey(name) }

/// What was last chosen for one title: language keys, or `offKey` for subtitles off, the speed, and how far
/// its subtitles were moved.
public struct ShowTracks: Hashable, Sendable {
    public var text: String?
    public var audio: String?
    public var speed: Double?
    /// Seconds the viewer moved the subtitles, and whether those came from outside the film.
    public var delay: Double?
    public var delayOutside: Bool?

    public init(text: String? = nil, audio: String? = nil, speed: Double? = nil, delay: Double? = nil, delayOutside: Bool? = nil) {
        self.text = text; self.audio = audio; self.speed = speed; self.delay = delay; self.delayOutside = delayOutside
    }

    /// Where a subtitle starts out. What suited a downloaded one says nothing of the film's own, or the
    /// other way round (subtitle-delay-scope.ts).
    public func delay(outside: Bool) -> Double {
        guard let delay, delay.isFinite, abs(delay) <= 120, outside == (delayOutside ?? true) else { return 0 }
        return delay
    }
}

public let offKey = "off"

/// The languages to look for, best first, and whether subtitles start off.
public struct TrackPlan: Hashable, Sendable {
    public var audio: [String]
    public var text: [String]
    public var textOff: Bool
}

/// As trackPreferences() and subsOffFor() on the Mac. Japanese is dropped for a title that isn't
/// anime (unless nothing else is left), and "Original" becomes the title's language: Japanese for
/// anime, otherwise left out when the language isn't known.
public func trackPlan(_ d: TrackDefaults, show: ShowTracks?, anime: Bool, original: String? = nil) -> TrackPlan {
    func keepJa(_ langs: [String]) -> [String] {
        if anime { return langs }
        let rest = langs.filter { $0 != "ja" }
        return rest.isEmpty ? langs : rest
    }
    let originalKey = original.map(langKey).flatMap { $0 != "und" ? $0 : nil } ?? (anime ? "ja" : nil)
    var seen = Set<String>()
    let audioBase = keepJa(d.audioLangs.compactMap { $0 == originalLanguage ? originalKey : $0 }.filter { seen.insert($0).inserted })
    let textBase = keepJa(d.subLangs.filter { $0 != originalLanguage })
    func first(_ pick: String?, _ rest: [String]) -> [String] {
        guard let pick, pick != offKey else { return rest }
        return [pick] + rest.filter { $0 != pick }
    }
    let off = show?.text.map { $0 == offKey } ?? d.subsOff
    return TrackPlan(audio: first(show?.audio, audioBase), text: first(show?.text, textBase), textOff: off)
}

/// Anime by its id or its genres, as the Mac tells (track-preferences.ts).
public func isAnime(id: String, genres: [String]) -> Bool {
    id.startsWith("kitsu:") || id.startsWith("mal:") || genres.contains { $0.equalsIgnoringCase("anime") }
}

/// The choices made per show on this device, for each profile, kept across launches: the Mac keeps
/// its own the same way, on the machine (player-prefs.ts).
public struct TrackMemory: Sendable {
    private let store: any Store
    private let now: @Sendable () -> Int

    private static let maxShows = 200

    public init(_ store: any Store, now: @escaping @Sendable () -> Int = { Int(Date().timeIntervalSince1970 * 1000) }) {
        self.store = store; self.now = now
    }

    private func key(_ profile: String) -> String { "tracks.\(profile)" }

    private func read(_ profile: String) -> JSON.Object {
        (try? JSON(parsing: store.string(key(profile)) ?? "{}"))?.object ?? JSON.Object()
    }

    public func get(profile: String, show: String) -> ShowTracks? {
        guard let o = read(profile)[show]?.object else { return nil }
        return ShowTracks(text: o["t"]?.text, audio: o["a"]?.text, speed: o["r"]?.double.flatMap { (0.1...4).contains($0) ? $0 : nil },
                          delay: o["d"]?.double, delayOutside: o["x"]?.bool)
    }

    public func put(profile: String, show: String, change: (ShowTracks) -> ShowTracks) {
        let all = read(profile)
        let next = change(get(profile: profile, show: show) ?? ShowTracks())
        var entry = JSON.Object()
        if let t = next.text { entry["t"] = .string(t) }
        if let a = next.audio { entry["a"] = .string(a) }
        if let r = next.speed { entry["r"] = JSON(r) }
        if let d = next.delay, d != 0 { entry["d"] = JSON(d); entry["x"] = JSON(next.delayOutside ?? true) }
        entry["at"] = JSON(now())
        // The most recent 200 shows, as the Mac keeps.
        let newest = all.setting([(show, .object(entry))]).enumerated().sorted { a, b in
            let (x, y) = (a.element.value.object?["at"]?.looseInt ?? 0, b.element.value.object?["at"]?.looseInt ?? 0)
            return (y, a.offset) < (x, b.offset)
        }.prefix(Self.maxShows)
        var kept = JSON.Object()
        for e in newest { kept[e.element.key] = e.element.value }
        store.set(JSON.object(kept).serialized, for: key(profile))
    }
}
