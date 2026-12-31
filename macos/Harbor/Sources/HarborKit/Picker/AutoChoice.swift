import Foundation

/// What may start by itself and in which order: one rule for Play, the next episode, a party's guests and what is
/// fetched ahead (play-picker/use-auto-candidates.ts, use-auto-fire.ts).
public struct AutoChoice: Sendable {
    public var name = ""
    /// Everything the title is known by; an anime's sources may call it any of them.
    public var titles: [String] = []
    /// Nil for a film, and for an anime listing, which counts its episodes its own way.
    public var season: Int?
    public var episode: Int?
    public var isAnime = false
    /// The safety filter is off: names aren't held against a source either.
    public var unchecked = false
    public var languages: [String] = []
    /// A child's profile: 1080p before 4K.
    public var prefers1080 = false
    /// A season keeps to its source: one that holds all of it is welcome.
    public var prefersPacks = false
    /// What this very video was played from.
    public var played: PlayedSource?
    /// What the show is watched from, and whether that is the season's own, which goes before `played`.
    public var series: PlayedSource?
    public var locked = false
    /// Nothing but those two may start: the profile picks everything else by hand.
    public var knownOnly = false
    /// The addons in the profile's order, by id, and whether one is among them that finds more than Torrentio.
    public private(set) var addons: [String] = []
    public private(set) var strong = false
    public var torrents = TorrentRules(enabled: false)
    /// Torrents may start by themselves.
    public var peers = false
    /// Mobile data is to be spared: 720p at most, or the smallest there is.
    public var smaller = false
    /// What a party's host has on.
    public var host: RoomSource?
    public var dead = DeadSources.List()
    /// Failed since the app was opened.
    public var failed: Set<String> = []

    public init() {}

    public mutating func take(_ list: [Addon]) {
        addons = list.map(\.id)
        strong = list.contains { Self.finders.test($0.name) }
    }

    // MARK: Facts of a source

    private static let finders = JSRegex("mediafusion|comet", "i"), torrentio = JSRegex("torrentio", "i")
    private static let hub = JSRegex("watchhub", "i"), own = JSRegex(#"\(your media\)"#, "i"), instant = JSRegex(#"\binstant\b"#)
    private static let fetches = JSRegex(#"\bdownload(ing)?\b|\bqueued?\b|\bnot[\s_-]?cached\b"#, "i")
    private static let fetchSigns: Set<Unicode.Scalar> = ["⏳", "⌛", "⬇", "⏬", "🔽"]
    private static let pack = 12 * 1024 * 1024 * 1024.0

    private static func words(_ s: AddonStream) -> String { "\(s.name ?? "") \(s.title ?? "") \(s.description ?? "")" }

    static func isTorrentio(_ s: AddonStream) -> Bool { torrentio.test(s.addonName) }
    static func isHub(_ s: AddonStream) -> Bool { hub.test(s.addonId) || hub.test(s.addonName) }

    /// It starts at once, from a service or by its own link.
    static func isReady(_ p: ParsedStream) -> Bool {
        SourceTable.isCachedAnywhere(p) || p.inLibrary.values.contains(true) || SourceTable.isReadyLink(p.stream)
    }

    static func needsFetching(_ s: AddonStream) -> Bool {
        let words = words(s)
        return words.unicodeScalars.contains(where: fetchSigns.contains) || fetches.test(words)
    }

    static func isInstant(_ s: AddonStream) -> Bool { let words = JS.lowercased(words(s)); return words.contains("⚡") || instant.test(words) }

    static func speaks(_ p: ParsedStream, _ languages: [String]) -> Bool {
        if languages.isEmpty || p.audioLanguages.isEmpty || p.audioLanguages.contains("Multi") { return true }
        return p.audioLanguages.contains { l in languages.contains { JS.startsWith(JS.lowercased(l), JS.lowercased($0)) } }
    }

    private func covers(_ p: ParsedStream, _ season: Int, _ episode: Int) -> Bool {
        guard p.season == season, let from = p.episode else { return false }
        return episode >= from && episode <= p.episodeEnd ?? from
    }

    /// The file says another episode.
    func isOther(_ p: ParsedStream) -> Bool {
        guard let episode, let theirs = p.episode else { return false }
        if let season, p.season != nil { return !covers(p, season, episode) }
        return theirs != episode
    }

    func isExact(_ p: ParsedStream) -> Bool {
        guard let episode else { return false }
        if let season, p.season != nil { return covers(p, season, episode) }
        return p.episode == episode
    }

    private func isPack(_ p: ParsedStream) -> Bool {
        guard episode != nil else { return false }
        return p.seasonPack || (!isExact(p) && p.size.map { $0 > Self.pack } ?? false)
    }

    func isNamed(_ p: ParsedStream) -> Bool {
        if unchecked || p.seasonPack || p.stream.fileIdx != nil || p.parsedTitle.isEmpty { return true }
        if isAnime { return titles.isEmpty || titles.contains { StreamTrust.titleTokensPresent($0, p.parsedTitle) } }
        return name.isEmpty || StreamTrust.titleTokensPresent(name, p.parsedTitle)
    }

    private func hasFailed(_ s: AddonStream) -> Bool { dead.has(s) || (!failed.isEmpty && s.sourceKey.map(failed.contains) == true) }

    /// Whether it can start without a question.
    public func starts(_ p: ParsedStream) -> Bool { Self.isReady(p) || JS.truthy(p.stream.url) || (peers && torrents.allows(p)) }

    // MARK: The order

    private struct Row {
        var s: ScoredStream
        var keys: [Double]
    }

    private func sorted(_ all: [ScoredStream]) -> [ScoredStream] {
        let places = Dictionary(addons.enumerated().map { ($1, $0) }) { _, last in last }
        let rows = all.map { s -> Row in
            let p = s.parsed, at = p.stream
            var k: [Double] = []
            func no(_ good: Bool) { k.append(good ? 0 : 1) }
            if let host { k.append(-host.match(p)) }
            no(!Self.isHub(at))
            k.append(Self.isReady(p) ? (isExact(p) ? 0 : 1) : 2)
            no(isNamed(p))
            no(Self.own.test(at.title ?? ""))
            no(isPack(p) == prefersPacks)
            no(!Self.needsFetching(at))
            if prefers1080 { k.append(Double([Resolution.p1080, .p720, .p480, .k4, .sd].firstIndex(of: p.resolution) ?? 5)) }
            if strong { no(!Self.isTorrentio(at)) }
            no(Self.speaks(p, languages))
            k.append(Double(places[at.addonId] ?? 9999))
            no(Self.isInstant(at))
            return Row(s: s, keys: k)
        }
        return rows.enumerated().sorted { a, b in
            for (x, y) in zip(a.element.keys, b.element.keys) where x != y { return x < y }
            return a.offset < b.offset
        }.map(\.element.s)
    }

    /// Best first. `all`: the list as the settings leave it; `raw`: before they narrowed it, where what was played
    /// last is looked for.
    public func candidates(_ all: [ScoredStream], raw: [ScoredStream]? = nil) -> [ScoredStream] {
        func fits(_ s: ScoredStream) -> Bool {
            let at = s.parsed.stream
            return !at.opensPage && !hasFailed(at) && !Self.isHub(at) && !isOther(s.parsed)
        }
        func quick(_ s: ScoredStream) -> Bool { Self.isReady(s.parsed) || JS.truthy(s.parsed.stream.url) }
        let order = sorted(all)
        var out: [ScoredStream] = [], seen = Set<String>()
        func push(_ s: ScoredStream?) {
            guard let s, fits(s), quick(s) || torrents.allows(s.parsed) else { return }
            let at = s.parsed.stream
            if seen.insert(at.url ?? at.infoHash ?? "\(at.addonId):\(at.title ?? "")").inserted { out.append(s) }
        }
        if host == nil {
            let known = (raw ?? all).filter(fits), ready = known.filter(quick)
            let last = played?.remembered(in: known).flatMap { quick($0) ? $0 : nil }
            if !locked { push(last) }
            if let series {
                push(locked ? series.nearest(ready, series.isSource) : series.nearest(ready, series.isRelease))
                if !locked { push(series.nearest(ready, series.isLikeIt)) }
                // Its quality counts for more than its group.
                if let r = series.resolution {
                    let same = all.filter { $0.parsed.resolution.rawValue == r }
                    let next = same.first { series.addonId == nil || series.isOffered(by: $0.parsed.stream) } ?? same.first
                    push(next.flatMap { quick($0) ? $0 : nil })
                }
            }
            if locked { push(last) }
        }
        if !knownOnly || host != nil { order.forEach(push) }
        if out.isEmpty, let host {
            if torrents.enabled, let theirs = host.stream {
                let p = StreamParser.parse(theirs)
                return [ScoredStream(parsed: p, score: 0, reasons: [], tier: StreamScoring.tier(of: p))]
            }
            return order.first(where: fits).map { [$0] } ?? []
        }
        return smaller && host == nil ? spared(out) : out
    }

    /// The small ones first, and of the others the smallest. Before one that may not even be the film, or has to be
    /// fetched first, a larger one still goes.
    private func spared(_ all: [ScoredStream]) -> [ScoredStream] {
        func keys(_ s: ScoredStream) -> [Double] {
            let p = s.parsed, sure = (Self.isReady(p) || JS.truthy(p.stream.url)) && !Self.needsFetching(p.stream) && isNamed(p) && Self.speaks(p, languages), size = Self.reach(p)
            return [sure ? 0 : 1, Double(size), size == 0 ? 0 : p.size ?? .infinity]
        }
        // Where the viewer picks by hand, one that isn't small is theirs to pick.
        let rows = (knownOnly ? all.filter { isSmall($0.parsed) } : all).map { (s: $0, keys: keys($0)) }
        return rows.enumerated().sorted { a, b in
            for (x, y) in zip(a.element.keys, b.element.keys) where x != y { return x < y }
            return a.offset < b.offset
        }.map(\.element.s)
    }

    /// 0: 720p at most. 1: it doesn't say, so most likely no more than that. 2: more.
    private static func reach(_ p: ParsedStream) -> Int { switch p.resolution { case .p720, .p480: 0; case .sd: 1; default: 2 } }

    /// Nothing smaller has to be waited for.
    func isSmall(_ p: ParsedStream) -> Bool { !smaller || host != nil || Self.reach(p) == 0 }

    // MARK: What was played last

    /// What it is waited for: the video's own source, unless the season keeps to one.
    public var last: PlayedSource? { locked ? series : played ?? series }

    func isLast(_ s: ScoredStream?) -> Bool {
        guard let last, let p = s?.parsed else { return false }
        return isLastRelease(p) && (last.addonId == nil || last.isOffered(by: p.stream))
    }

    /// The same, whichever addon has it.
    private func isLastRelease(_ p: ParsedStream) -> Bool {
        guard let last else { return false }
        return locked ? last.isSource(p) : last.isRelease(p) || (played != nil && last.isFile(p))
    }

    /// It starts at once and is what was watched, so there is nothing to wait for.
    func isAsLast(_ s: ScoredStream?) -> Bool { s.map { Self.isReady($0.parsed) && isLastRelease($0.parsed) } == true }
}

// MARK: - When it is time

/// How long the addons are waited for before the best of what came starts (use-auto-fire.ts).
public struct AutoSettle: Sendable {
    /// The whole search gives up after this, and the list is the viewer's.
    public static let most = 45.0
    public static let least = 1.5
    /// Addons asked ahead this long before Play aren't just taking their usual time where one is still silent:
    /// the waits then count from the asking.
    public static let late = 5.0
    static let forEpisode = 4.0, cap = 10.0, grace = 0.35, share = 0.8
    /// How long the addon of last time is waited for while another source could start; longer where a season is to
    /// keep to its source.
    static let lastGrace = 5.0, lockedGrace = 10.0
    /// How long what the services hold is waited for, likewise.
    static let servicesGrace = 2.5

    public init() {}

    public struct Now: Sendable {
        /// Seconds since the search began, and since the first sources came.
        public var sinceStart: Double, sinceFirst: Double?
        /// The addons by id.
        public var asked: [String], answered: [String]
        /// Carries on where the video was left: its source of then needn't wait for others.
        public var resumes: Bool
        public init(sinceStart: Double, sinceFirst: Double?, asked: [String], answered: [String], resumes: Bool = false) {
            self.sinceStart = sinceStart; self.sinceFirst = sinceFirst; self.asked = asked; self.answered = answered; self.resumes = resumes
        }
    }

    /// Whether the source of last time can still come, from an addon that hasn't answered.
    public func lacksLast(_ now: Now, _ choice: AutoChoice, _ order: [ScoredStream]) -> Bool {
        guard let addon = choice.last?.addonId, now.asked.contains(where: { PlayedSource.identity($0) == addon }) else { return false }
        return !now.answered.contains { PlayedSource.identity($0) == addon } && !choice.isLast(order.first)
    }

    /// Whether it is waited for: an addon may take a minute, so not without end where something else can start.
    public func awaitsLast(_ now: Now, _ choice: AutoChoice, _ order: [ScoredStream]) -> Bool {
        lacksLast(now, choice, order) && !choice.isAsLast(order.first) && restForLast(now, choice, order) != 0
    }

    /// The seconds left of that; nil while nothing else can start.
    private func restForLast(_ now: Now, _ choice: AutoChoice, _ order: [ScoredStream]) -> Double? {
        guard let first = now.sinceFirst, let top = order.first, choice.starts(top.parsed) else { return nil }
        return max(0, (choice.locked ? Self.lockedGrace : Self.lastGrace) - first)
    }

    /// Every addon has answered: how long what the services hold may still take. Nil: it is needed.
    public func restForServices(_ choice: AutoChoice, _ order: [ScoredStream]) -> Double? {
        guard let top = order.first, AutoChoice.isReady(top.parsed), choice.isNamed(top.parsed), qualifies(top.parsed, choice) else { return nil }
        return choice.isLast(top) ? 0 : Self.servicesGrace
    }

    /// Whether to start now, else the moment (seconds from now) to ask again if no addon answers before.
    public func ready(_ now: Now, _ choice: AutoChoice, _ order: [ScoredStream]) -> (go: Bool, again: Double?) {
        if now.answered.count >= now.asked.count { return (true, nil) }
        guard let first = now.sinceFirst, let top = order.first, choice.starts(top.parsed) else { return (false, nil) }
        if !choice.isSmall(top.parsed), now.sinceStart < Self.cap { return (false, Self.cap - now.sinceStart) }
        if awaitsLast(now, choice, order) { return (false, restForLast(now, choice, order)) }
        let p = top.parsed, isLast = choice.isLast(top)
        if now.resumes, choice.played != nil, isLast { return (true, nil) }
        let speaks = AutoChoice.speaks(p, choice.languages), safe = choice.isNamed(p) && qualifies(p, choice)
        let least = choice.episode != nil && !order.contains { AutoChoice.isReady($0.parsed) && qualifies($0.parsed, choice) } ? Self.forEpisode : Self.least
        if choice.last == nil || isLast, safe, speaks, AutoChoice.isReady(p), AutoChoice.isInstant(p.stream), !choice.strong || !AutoChoice.isTorrentio(p.stream),
           first >= Self.grace { return (true, nil) }
        if safe, speaks, first >= least { return (true, nil) }
        if speaks, Double(now.answered.count) >= Double(now.asked.count) * Self.share, first >= Self.least { return (true, nil) }
        if now.sinceStart >= Self.cap { return (true, nil) }
        return (false, [Self.grace - first, least - first, Self.least - first, Self.cap - now.sinceStart].filter { $0 > 0 }.min())
    }

    /// The very episode, as its file says or its name reads.
    private func qualifies(_ p: ParsedStream, _ c: AutoChoice) -> Bool {
        guard let episode = c.episode else { return true }
        if c.isExact(p) { return true }
        if p.episode != nil { return false }
        let file = p.stream.behaviorHints?.filename ?? p.stream.behaviorHints?.fileName
        let name = file?.trimmed.nilIfEmpty ?? (p.stream.title ?? "").split(separator: "\n").map { String($0).trimmed }.first { !$0.isEmpty } ?? ""
        return EpisodeFile.variantMatch(name, season: c.season, episode: episode)
    }
}

extension AutoChoice {
    private static let names = ["english": "en", "portuguese": "pt", "spanish": "es", "french": "fr", "german": "de", "italian": "it", "japanese": "ja", "korean": "ko",
                                "chinese": "zh", "russian": "ru", "hindi": "hi", "arabic": "ar", "dutch": "nl", "polish": "pl", "turkish": "tr", "swedish": "sv",
                                "norwegian": "no", "danish": "da", "finnish": "fi", "czech": "cs", "hungarian": "hu", "romanian": "ro", "hebrew": "he", "thai": "th",
                                "vietnamese": "vi", "ukrainian": "uk"]

    static func code(_ name: String) -> String {
        let l = JS.lowercased(JS.trim(name))
        return l == "jp" ? "ja" : names[l] ?? String(l.prefix(2))
    }

    /// The languages a source is best in: the profile's own and its audio languages; Japanese for anime only, and
    /// "Original" is the title's own language where that is known.
    public static func languages(_ settings: JSON.Object?, anime: Bool, original: String?) -> [String] {
        let all = (settings?.strings("preferredLanguages") ?? []) + (settings?.strings("preferredAudioLangs") ?? []) + (anime ? ["Japanese"] : [])
        var seen = Set<String>()
        let mine = all.filter { l in let c = code(l); return (anime || c != "ja") && seen.insert(c).inserted }
        guard mine.contains(originalLanguage) else { return mine }
        let key = langKey(original)
        let own = key != "und" ? langName(key, in: Locale(identifier: "en")) : anime ? "Japanese" : nil
        var had = Set<String>()
        return mine.compactMap { $0 == originalLanguage ? own : $0 }.filter { had.insert(langKey($0)).inserted }
    }
}
