import Foundation

/// How a trailer is chosen and played (src/lib/trailer.ts, tmdb-trailers.ts, hero.tsx).
public enum TrailerRules {
    /// Trailers are mostly 16:9 files with a 2.39:1 picture and black bars inside. Enlarged by 1.35, as in the
    /// released app, such a picture covers its place at any shape. mpv's own scale: powers of two.
    public static let barsZoom = String(format: "%.3f", log2(1.35))

    /// Skipped at the start on Home, where the ratings card would be all that is seen at first.
    public static let leadIn = 7.0

    /// A clip too short to spare the lead-in starts at its beginning.
    public static func start(duration: Double) -> Double { duration < leadIn * 4 ? 0 : leadIn }

    /// "auto" is 720p: a Mac doesn't say how fast its connection is.
    public static func quality(_ setting: String?) -> String {
        guard let setting, ["360p", "720p", "1080p", "best"].contains(setting) else { return "720p" }
        return setting
    }

    /// Ids from several places in order, each once.
    public static func merge(_ lists: [String]...) -> [String] {
        var seen = Set<String>()
        return lists.joined().map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// TMDB's videos that can stand for the trailer; its bloopers and making-ofs can't.
    public static func ids(_ clips: [Clip]) -> [String] {
        merge(clips.filter { ["Trailer", "Teaser", "Clip", "Featurette"].contains($0.kind) }.map(\.ytId))
    }

    /// When a resolved address stops being used: half an hour on, or shortly before its own `expire`.
    public static func expiry(_ urls: [String], now: Date) -> Date {
        let limit = now.addingTimeInterval(30 * 60)
        let own = urls.compactMap { URLComponents(string: $0)?.queryItems?.first { $0.name == "expire" }?.value.flatMap(Double.init) }.filter { $0 > 0 }.min()
        guard let own else { return limit }
        return max(now.addingTimeInterval(30), min(limit, Date(timeIntervalSince1970: own - 30)))
    }

    /// Louder the more of the hero is in view, silent when only a strip of it is.
    public static func volume(visible: Double) -> Double { max(0, min(1, (visible - 0.2) / 0.7)) }

    /// `loadfile` options for one trailer. Values are given with their length, so an address can
    /// hold commas.
    public static func options(start: Double, audio: String?, headers: [String: String], loop: Bool) -> String {
        func quoted(_ s: String) -> String { "%\(s.utf8.count)%\(s)" }
        var o = ["start=\(start)", "loop-file=\(loop ? "inf" : "no")"]
        if let audio { o.append("audio-file=" + quoted(audio)) }
        if !headers.isEmpty {
            let fields = headers.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)".replacingOccurrences(of: ",", with: "\\,") }
            o.append("http-header-fields=" + quoted(fields.joined(separator: ",")))
        }
        return o.joined(separator: ",")
    }
}

/// Whether Home's trailers are silent, remembered on this Mac. Until someone presses the speaker it
/// follows the setting, and follows it again when the setting is changed (hero-mute.ts).
public struct HeroSound {
    private static let key = "hero.muted", known = "hero.known-audio"
    let store: Store

    public init(_ store: Store) { self.store = store }

    public var muted: Bool { store.string(Self.key) != "0" }
    public func set(muted: Bool) { store.set(muted ? "1" : "0", for: Self.key) }

    public func follow(setting on: Bool) {
        let value = on ? "1" : "0"
        guard store.string(Self.known) != value else { return }
        store.set(value, for: Self.known)
        set(muted: !on)
    }
}
