import Foundation

/// What Discord is told, by the profile's choices (discord/presence.ts). The words are for whoever
/// looks at the profile there, so they stay in English as the released app has them.
public struct DiscordRules: Equatable, Sendable {
    public var enabled: Bool, hideTitle: Bool, whenPaused: Bool, whenBrowsing: Bool, poster: Bool, time: Bool

    public init(settings: JSON.Object?) {
        let on = { (key: String, usual: Bool) in settings?[key]?.bool ?? usual }
        enabled = on("discordRichPresence", false)
        hideTitle = on("discordHideTitle", false)
        whenPaused = on("discordShowWhenPaused", true)
        whenBrowsing = on("discordShowWhenBrowsing", true)
        poster = on("discordShowPoster", true)
        time = on("discordShowTimestamp", true)
    }

    public struct Playing: Equatable, Sendable {
        public var title: String, episode: String?, year: String?, poster: String?, still: String?
        public var paused: Bool, at: Double, duration: Double
        public init(title: String, episode: String? = nil, year: String? = nil, poster: String? = nil, still: String? = nil, paused: Bool, at: Double, duration: Double) {
            self.title = title; self.episode = episode; self.year = year; self.poster = poster; self.still = still
            self.paused = paused; self.at = at; self.duration = duration
        }
    }

    public struct Browsing: Equatable, Sendable {
        public var details: String, state: String?, picture: String?, pictureText: String?
        public init(_ details: String, state: String? = nil, picture: String? = nil, pictureText: String? = nil) {
            self.details = details; self.state = state; self.picture = picture; self.pictureText = pictureText
        }

        public static let home = Browsing("Browsing Harbor")

        public init(title: String, year: String?, movie: Bool, poster: String?) {
            let year = year.map { String($0.prefix(4)) }.flatMap { $0.isEmpty ? nil : $0 }
            self.init("Browsing \(title)", state: [year, movie ? "Movie" : "Series"].compactMap { $0 }.joined(separator: " · "),
                      picture: poster, pictureText: year.map { "\(title) (\($0))" } ?? title)
        }

        public init(_ a: Award) {
            let film = switch a.type {
            case "oscar": "Oscars"
            case "emmy": "Emmys"
            case "golden_globe": "Golden Globes"
            case "bafta": "BAFTAs"
            case "sag": "SAG Awards"
            case "critics_choice": "Critics' Choice Awards"
            case "cannes": "Cannes Awards"
            case "venice": "Venice Awards"
            case "berlin": "Berlin Awards"
            default: "Awards"
            }
            let name = a.isAnime ? a.name : film
            self.init("Browsing \(name)", state: "Awards", pictureText: name)
        }

        /// `kind` is "movie" or "tv".
        public init(_ f: TitleFilter, kind: String) {
            let all = kind == "movie" ? "movies" : "shows"
            switch f {
            case .year(let y): self.init("Browsing \(y) \(all)")
            case .runtime(let m): self.init("Browsing \(all) around \(m) min")
            case .country(_, let n): self.init("Browsing \(all) from \(n)", pictureText: n)
            case .genre(_, let n), .studio(_, let n), .network(_, let n), .language(_, let n): self.init("Browsing \(n) \(all)", pictureText: n)
            }
        }

        /// `photo` is one of TMDB's addresses, of any size.
        public init(person name: String, photo: String?) {
            let file = photo.flatMap { p in p.hasPrefix("https://image.tmdb.org/t/p/") ? p.split(separator: "/").last.map { "https://image.tmdb.org/t/p/w300/\($0)" } : nil }
            self.init(name.isEmpty ? "Looking someone up" : name, state: "Cast & crew", picture: file, pictureText: name.isEmpty ? nil : name)
        }
    }

    public struct Shown: Equatable, Sendable {
        public var details: String
        public var state: String? = nil, poster: String? = nil, posterText: String? = nil, badge: String? = nil
        /// Seconds since 1970; Discord counts between the two.
        public var start: Int? = nil, end: Int? = nil
        public var paused = false

        /// Whether Discord has to be told: the words changed, or the place in the film moved by itself.
        public func differs(from old: Shown?) -> Bool {
            guard let old else { return true }
            var a = self, b = old
            (a.start, a.end, b.start, b.end) = (nil, nil, nil, nil)
            guard a == b, (start == nil) == (old.start == nil) else { return true }
            guard let start, let was = old.start else { return false }
            return abs(start - was) > 4
        }
    }

    /// Nil: nothing to show. `party`: how many are in the watch party the viewer is in.
    public func shown(playing: Playing?, browsing: Browsing?, party: Int?, now: Int) -> Shown? {
        let own = alone(playing: playing, browsing: browsing, now: now)
        guard let party else { return own }
        var out = own ?? Shown(details: "")
        var about: String?
        if let own, !hideTitle, !own.details.hasPrefix(Browsing.home.details) {
            about = playing != nil && own.state != nil ? "\(own.details) · \(own.state!)" : own.details
        }
        out.details = "Watch Party · \(party <= 1 ? "1 👤" : "\(party) 👥")"
        out.state = about ?? "In the lobby"
        return out
    }

    private func alone(playing: Playing?, browsing: Browsing?, now: Int) -> Shown? {
        if let p = playing, !p.paused || whenPaused {
            if hideTitle { return Shown(details: "Watching something", state: p.paused ? "Paused" : nil, paused: p.paused) }
            var s = Shown(details: p.title, state: p.paused ? "Paused" : p.episode ?? p.year, poster: poster ? p.poster : nil,
                          posterText: p.year.map { "\(p.title) (\($0))" } ?? p.title, badge: poster ? p.still : nil, paused: p.paused)
            if time, !p.paused, p.duration > 0, p.at < p.duration {
                s.start = now - Int(p.at)
                s.end = now + Int(p.duration - p.at)
            }
            return s
        }
        guard let b = browsing, whenBrowsing else { return nil }
        if hideTitle { return Shown(details: Browsing.home.details) }
        return Shown(details: b.details, state: b.state, poster: poster ? b.picture : nil, posterText: b.pictureText ?? b.details)
    }
}
