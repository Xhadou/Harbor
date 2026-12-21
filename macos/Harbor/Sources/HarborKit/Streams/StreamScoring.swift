import Foundation

/// What the viewer's setup says should count for or against a source.
public struct ScoreOptions: Sendable {
    public var activeDebrids: [DebridSlug]
    public var preferredLanguages: [String]?
    public var bandwidthMbps: Double?
    public var releaseDate: String?
    public var mediaKind: MediaKind?
    public var runtimeMinutes: Double?
    public var inTheaters: Bool?
    public var preferSingleAudioTrack: Bool?
    public var preferAddonId: String?
    public var preferredReleaseGroup: String?
    public var respectAddonOrder: Bool?

    public init(
        activeDebrids: [DebridSlug], preferredLanguages: [String]? = nil, bandwidthMbps: Double? = nil,
        releaseDate: String? = nil, mediaKind: MediaKind? = nil, runtimeMinutes: Double? = nil, inTheaters: Bool? = nil,
        preferSingleAudioTrack: Bool? = nil, preferAddonId: String? = nil, preferredReleaseGroup: String? = nil,
        respectAddonOrder: Bool? = nil
    ) {
        self.activeDebrids = activeDebrids
        self.preferredLanguages = preferredLanguages
        self.bandwidthMbps = bandwidthMbps
        self.releaseDate = releaseDate
        self.mediaKind = mediaKind
        self.runtimeMinutes = runtimeMinutes
        self.inTheaters = inTheaters
        self.preferSingleAudioTrack = preferSingleAudioTrack
        self.preferAddonId = preferAddonId
        self.preferredReleaseGroup = preferredReleaseGroup
        self.respectAddonOrder = respectAddonOrder
    }
}

/// What the whole list looks like, so one source can be judged against the rest.
public struct CorpusStats: Sendable, Hashable {
    public var daysSinceRelease: Double?
    public var trustedTrackedFraction: Double
    public var theaterCaptureFraction: Double
    public var webishFraction: Double
    public var trustedTrackedCount: Int
}

public enum StreamScoring {
    static let trackingMinSeeders = 30.0

    private static let easynews = JSRegex("easynews", "i")
    private static let trustedAddon = JSRegex("mediafusion|comet|easynews|torrentio", "i")
    private static let strongAddon = JSRegex("mediafusion|comet", "i")
    private static let camMarker = JSRegex(
        #"\b(?:cam|hdcam|hd[\s._-]?cam|tsrip|telesync|hdts|hd[\s._-]?ts|telecine|hd[\s._-]?tc|hc[\s._-]?hdrip|hc[\s._-]?cam|new[\s._-]?cam|cleancam|hqcam)\b"#,
        "i")
    private static let lossyGroups: Set<String> = ["YTS", "YIFY", "YTSAG", "YTS-AG"]
    private static let dayMs = 86_400_000.0

    // MARK: Pieces

    private static func tracked(_ s: ParsedStream, _ opts: ScoreOptions) -> Bool {
        opts.activeDebrids.contains { s.cached[$0] == true } || s.stream.url != nil
            || (s.seeders.map { $0 >= trackingMinSeeders } ?? false)
    }

    public static func corpusStats(_ streams: [ParsedStream], _ opts: ScoreOptions, clock: StreamClock) -> CorpusStats {
        var days: Double?
        if let rd = opts.releaseDate, !rd.isEmpty, let t = clock.parse(rd) { days = (clock.nowMilliseconds - t) / dayMs }
        var count = 0, theater = 0, webish = 0
        for s in streams where tracked(s, opts) {
            count += 1
            if s.source.isTheaterCapture { theater += 1 }
            if s.source == .webDL || s.source == .webRip || s.source == .bluRay || s.source == .bdRip { webish += 1 }
        }
        let total = Double(count == 0 ? 1 : count)
        return CorpusStats(
            daysSinceRelease: days,
            trustedTrackedFraction: Double(count) / Double(max(streams.count, 1)),
            theaterCaptureFraction: Double(theater) / total,
            webishFraction: Double(webish) / total,
            trustedTrackedCount: count)
    }

    static func resolutionPoints(_ s: ParsedStream) -> ScoreReason {
        switch s.resolution {
        case .k4: ScoreReason(signal: "4K", delta: 25)
        case .p1080: ScoreReason(signal: "1080p", delta: 20)
        case .p720: ScoreReason(signal: "720p", delta: 8)
        case .p480: ScoreReason(signal: "480p", delta: 2)
        case .sd: ScoreReason(signal: "SD", delta: 0)
        }
    }

    public static func tier(of s: ParsedStream) -> Tier {
        if s.source.isTheaterCapture || s.source == .scr { return .rough }
        switch s.resolution {
        case .k4:
            if s.hdrFormat == .dv || s.hdrFormat == .dvHDR10 { return .k4DV }
            return s.hdrFormat != nil ? .k4HDR : .k4
        case .p1080: return s.hdrFormat != nil ? .p1080HDR : .p1080
        case .p720: return .p720
        default: return .sd
        }
    }

    static func audioPoints(_ s: ParsedStream) -> ScoreReason {
        switch s.audio.codec {
        case .atmos: ScoreReason(signal: "Atmos", delta: 3)
        case .trueHD: ScoreReason(signal: "TrueHD", delta: 2)
        case .dtsHDMA: ScoreReason(signal: "DTS-HD MA", delta: 2)
        case .ddPlus: ScoreReason(signal: "DD+", delta: 1)
        default: ScoreReason(signal: "audio", delta: 0)
        }
    }

    static func playabilityPenalty(_ s: ParsedStream) -> Double {
        var penalty = 0.0
        let c = s.audio.codec
        if c == .dts || c == .dtsHDMA { penalty -= 6 }
        if c == .trueHD { penalty -= 4 }
        if s.container == .mkv, c == .dts || c == .trueHD { penalty -= 3 }
        if s.container == .avi || s.container == .wmv { penalty -= 8 }
        if s.codec == .av1 { penalty -= 2 }
        return penalty
    }

    static func trustedAddonPoints(_ s: ParsedStream) -> ScoreReason {
        let h = JSHaystack(s.addonName)
        if strongAddon.test(h) { return ScoreReason(signal: "strong-addon", delta: 8) }
        if trustedAddon.test(h) { return ScoreReason(signal: "trusted-addon", delta: 4) }
        return ScoreReason(signal: "addon-neutral", delta: 0)
    }

    static func addonPriorityPoints(_ s: ParsedStream) -> ScoreReason {
        guard let p = s.addonPriority else { return ScoreReason(signal: "addon-priority-none", delta: 0) }
        return ScoreReason(signal: "addon-priority-\(JS.string(p))", delta: max(0, 12 - p * 4))
    }

    static func expectedMinSizeBytes(_ resolution: Resolution, _ runtimeMin: Double) -> Double? {
        if runtimeMin <= 0 { return nil }
        let rate: Double
        switch resolution {
        case .k4: rate = 60
        case .p1080: rate = 18
        case .p720: rate = 8
        case .p480: rate = 3
        case .sd: rate = 2
        }
        return rate * runtimeMin * 1024 * 1024
    }

    static func bitrateBudgetPenalty(_ s: ParsedStream, _ opts: ScoreOptions, cached: Bool) -> ScoreReason {
        guard let budget = opts.bandwidthMbps, budget > 0 else { return ScoreReason(signal: "bitrate-ok", delta: 0) }
        let headroom = budget * 0.8
        if JS.truthy(s.size), JS.truthy(opts.runtimeMinutes), opts.runtimeMinutes! > 0 {
            let required = (s.size! * 8) / (opts.runtimeMinutes! * 60) / 1_000_000
            if required > budget * 1.1 {
                let sev = required > budget * 1.5 ? -120.0 : -45.0
                return ScoreReason(
                    signal: "bitrate-exceeds-budget:\(JS.toFixed(required, 0))>\(JS.toFixed(budget, 0))Mbps",
                    delta: cached ? sev + 10 : sev)
            }
            if required > headroom {
                return ScoreReason(signal: "bitrate-tight:\(JS.toFixed(required, 0))/\(JS.toFixed(budget, 0))Mbps", delta: -12)
            }
        }
        if s.resolution == .k4, budget < 25 { return ScoreReason(signal: "low-bandwidth-4k", delta: cached ? -30 : -60) }
        if s.resolution == .p1080, budget < 8 { return ScoreReason(signal: "low-bandwidth-1080p", delta: cached ? -20 : -45) }
        return ScoreReason(signal: "bitrate-ok", delta: 0)
    }

    static func camInFilenamePenalty(_ s: ParsedStream) -> Double {
        if s.source.isTheaterCapture { return 0 }
        if s.resolution != .p1080, s.resolution != .k4 { return 0 }
        let parts = [s.name, s.title, s.behaviorHints?.filename, s.behaviorHints?.fileName, s.description].compactMap { $0 }
        if !camMarker.test(JSHaystack(parts.joined(separator: " \n "))) { return 0 }
        return s.resolution == .k4 ? -200 : -100
    }

    static func sizeMislabelPenalty(_ s: ParsedStream, _ expectedMin: Double?) -> Double {
        guard JS.truthy(s.size), s.size! > 0 else { return 0 }
        guard JS.truthy(expectedMin) else { return 0 }
        if s.source.isTheaterCapture { return 0 }
        if let g = s.releaseGroupNormalized, !g.isEmpty, lossyGroups.contains(JS.uppercased(g)) { return 0 }
        if s.size! >= expectedMin! { return 0 }
        let ratio = s.size! / expectedMin!
        if ratio < 0.25 { return -120 }
        if ratio < 0.5 { return -60 }
        if ratio < 0.75 { return -20 }
        return 0
    }

    static func impossiblySmallMoviePenalty(_ s: ParsedStream, _ opts: ScoreOptions, clock: StreamClock) -> ScoreReason {
        if opts.mediaKind == .series { return ScoreReason(signal: "tiny-skip-series", delta: 0) }
        guard JS.truthy(s.size) else { return ScoreReason(signal: "tiny-skip-no-size", delta: 0) }
        guard let rd = opts.releaseDate, !rd.isEmpty else { return ScoreReason(signal: "tiny-skip-no-date", delta: 0) }
        guard let t = clock.parse(rd) else { return ScoreReason(signal: "tiny-skip-bad-date", delta: 0) }
        let days = (clock.nowMilliseconds - t) / dayMs
        if days >= 90 { return ScoreReason(signal: "tiny-skip-mature", delta: 0) }
        if s.source.isTheaterCapture { return ScoreReason(signal: "tiny-skip-theater", delta: 0) }
        let sizeMB = s.size! / (1024 * 1024)
        if sizeMB < 250 { return ScoreReason(signal: "new-release-virus-\(JS.string(JS.round(sizeMB)))mb", delta: -250) }
        let runtimeFloor = JS.truthy(opts.runtimeMinutes) ? opts.runtimeMinutes! * 5 : 0
        let floor = max(500, runtimeFloor)
        if sizeMB < floor { return ScoreReason(signal: "new-release-no-label-\(JS.string(JS.round(sizeMB)))mb", delta: -200) }
        return ScoreReason(signal: "tiny-ok", delta: 0)
    }

    static func undersizedNewReleasePenalty(_ s: ParsedStream, _ opts: ScoreOptions, clock: StreamClock) -> ScoreReason {
        if opts.mediaKind == .series { return ScoreReason(signal: "undersized-skip-series", delta: 0) }
        guard let rd = opts.releaseDate, !rd.isEmpty, JS.truthy(s.size) else {
            return ScoreReason(signal: "undersized-skip-no-data", delta: 0)
        }
        guard let t = clock.parse(rd) else { return ScoreReason(signal: "undersized-skip-bad-date", delta: 0) }
        let days = (clock.nowMilliseconds - t) / dayMs
        if days >= 90 { return ScoreReason(signal: "undersized-skip-mature", delta: 0) }
        if s.source.isTheaterCapture { return ScoreReason(signal: "undersized-skip-theater", delta: 0) }
        let sizeGB = s.size! / 1_073_741_824
        if s.resolution == .k4, sizeGB < 6 { return ScoreReason(signal: "4k-undersized-\(JS.toFixed(sizeGB, 1))gb", delta: -250) }
        if s.resolution == .p1080, sizeGB < 1.5 {
            return ScoreReason(signal: "1080p-undersized-\(JS.toFixed(sizeGB, 1))gb", delta: -200)
        }
        if s.resolution == .p720, sizeGB < 0.6 { return ScoreReason(signal: "720p-undersized-\(JS.toFixed(sizeGB, 1))gb", delta: -80) }
        return ScoreReason(signal: "undersized-ok", delta: 0)
    }

    static func freshTheatricalAdjust(
        _ s: ParsedStream, _ opts: ScoreOptions, hasValidSize: Bool, corpus: CorpusStats?, clock: StreamClock
    ) -> ScoreReason {
        if opts.mediaKind == .series { return ScoreReason(signal: "fresh-skip-series", delta: 0) }
        guard let rd = opts.releaseDate, !rd.isEmpty else { return ScoreReason(signal: "fresh-skip-no-date", delta: 0) }
        guard let t = clock.parse(rd) else { return ScoreReason(signal: "fresh-skip-bad-date", delta: 0) }
        let days = (clock.nowMilliseconds - t) / dayMs
        if days >= 150 { return ScoreReason(signal: "fresh-skip-mature", delta: 0) }

        let isTheater = s.source.isTheaterCapture
        let isRemuxOrBluray = s.source == .bluRay || s.remux
        let claimsHighQuality = s.source == .webDL || s.source == .webRip || isRemuxOrBluray || s.resolution == .p1080
            || s.resolution == .k4
        let theaterDominated = corpus.map {
            $0.trustedTrackedCount >= 4 && $0.theaterCaptureFraction >= 0.4 && $0.theaterCaptureFraction > $0.webishFraction
        } ?? false

        if !theaterDominated, days >= 30 { return ScoreReason(signal: "fresh-skip-mature", delta: 0) }

        if isTheater {
            if theaterDominated {
                let offset: Double = s.source == .cam ? 95 : (s.source == .ts || s.source == .hdts) ? 75 : 65
                return ScoreReason(signal: "fresh-theater-cinema-window", delta: offset)
            }
            if days < 14 { return ScoreReason(signal: "fresh-theater-mild-boost", delta: 25) }
            return ScoreReason(signal: "fresh-theater-neutral", delta: 0)
        }
        if !claimsHighQuality { return ScoreReason(signal: "fresh-low-quality-noise", delta: 0) }
        if theaterDominated {
            if isRemuxOrBluray { return ScoreReason(signal: "fresh-fake-remux", delta: -200) }
            if days < 0 { return ScoreReason(signal: "fresh-fake-prerelease", delta: -160) }
            if days < 14 { return ScoreReason(signal: "fresh-fake-prebluray", delta: -90) }
            return ScoreReason(signal: "fresh-fake-soft", delta: -45)
        }
        if isRemuxOrBluray, days < 14 { return ScoreReason(signal: "fresh-prebluray-suspect", delta: -55) }
        if days < 0, !hasValidSize { return ScoreReason(signal: "fresh-prerelease-soft", delta: -35) }
        return ScoreReason(signal: "fresh-soft-flag", delta: -10)
    }

    // MARK: Scoring

    public static func score(_ s: ParsedStream, _ opts: ScoreOptions, corpus: CorpusStats? = nil, clock: StreamClock)
        -> ScoredStream
    {
        var reasons: [ScoreReason] = []
        reasons.reserveCapacity(12)
        var score = 0.0
        func add(_ signal: String, _ delta: Double) {
            score += delta
            reasons.append(ScoreReason(signal: signal, delta: delta))
        }

        let cached = opts.activeDebrids.contains { s.cached[$0] == true }
        let directPlayable = JS.truthy(s.stream.url)
        let isEasynews = easynews.test(JSHaystack(s.addonName)) || easynews.test(JSHaystack(s.parsedTitle))
        if cached || isEasynews {
            add(cached ? "cached" : "easynews-direct", 60)
        } else if directPlayable {
            add("direct url", 25)
        }

        let res = resolutionPoints(s)
        if res.delta != 0 { add(res.signal, res.delta) }

        if let hdr = s.hdrFormat { add(hdr.rawValue, hdr == .dvHDR10 || hdr == .dv ? 6 : 5) }

        if s.codec == .hevc { add("HEVC", 1) } else if s.codec == .av1 { add("AV1", 1) }

        let audio = audioPoints(s)
        if audio.delta != 0 { add(audio.signal, audio.delta) }

        if s.audio.channels >= 6 { add("\(s.audio.channels).0 channels", 2) }

        let hasURL = JS.truthy(s.stream.url), hasHash = JS.truthy(s.stream.infoHash)
        if !cached, let seeders = s.seeders {
            let seedDelta = min((seeders / 10).rounded(.down), 10)
            if seedDelta > 0 {
                add("seeders=\(JS.string(seeders))", seedDelta)
            } else if !hasURL, hasHash, seeders == 0 {
                add("zero-seeders-stale-meta", -20)
            }
        }
        if hasHash, s.seeders == 0, !cached { add("zero-seeders-soft", -8) }

        if let rd = opts.releaseDate, !rd.isEmpty {
            let units = Array(rd.utf16)
            if let expectedYear = JS.parseInt(units[0..<min(4, units.count)]), expectedYear.isFinite, let year = s.year {
                let diff = abs(Double(year) - expectedYear)
                if diff != 0 {
                    let releaseMs = clock.parse(rd)
                    let daysFromRelease = releaseMs.map { abs(clock.nowMilliseconds - $0) / dayMs } ?? .infinity
                    let isRecent = daysFromRelease < 365
                    let tail = "\(year)vs\(JS.string(expectedYear))\(isRecent ? "-recent" : "")"
                    if diff == 1 {
                        add("year-off-by-1:\(tail)", isRecent ? -75 : -18)
                    } else {
                        add("year-mismatch:\(tail)", isRecent ? -150 : -70)
                    }
                }
            }
        }

        if StreamParser.isTrustedGroup(s.releaseGroupNormalized) { add("group:\(s.releaseGroupNormalized!)", 2) }

        if let pref = opts.preferredReleaseGroup, !pref.isEmpty, let g = s.releaseGroupNormalized, !g.isEmpty, g == pref {
            add("prev-episode-group:\(g)", 8)
        }

        if s.remux { add("REMUX", 3) }

        switch s.source {
        case .cam: add("CAM penalty", -80)
        case .ts, .hdts: add("Telesync penalty", -60)
        case .tc: add("Telecine penalty", -50)
        case .scr: add("Screener penalty", -40)
        default: break
        }

        if s.proper || s.repackIteration > 0 {
            let r = min(2, s.repackIteration != 0 ? s.repackIteration : 1)
            add(s.proper ? "PROPER" : "REPACK\(JS.string(s.repackIteration))", r)
        }

        let multi = s.audioLanguages.contains("Multi")
        if let preferred = opts.preferredLanguages, !preferred.isEmpty {
            if s.audioLanguages.isEmpty {
                add("language-unknown", -3)
            } else {
                let wanted = preferred.map { JS.lowercased($0) }
                let match = s.audioLanguages.contains { l in
                    let ll = JS.lowercased(l)
                    return wanted.contains { ll == $0 || JS.startsWith(ll, $0) }
                }
                if match {
                    add("preferred-language", 12)
                } else if multi {
                    if opts.preferSingleAudioTrack == true { add("html5-multi-audio-penalty", -18) } else { add("multi-language", 4) }
                } else {
                    add("language-mismatch", -14)
                }
            }
        } else if opts.preferSingleAudioTrack == true, multi {
            add("html5-multi-audio-penalty", -12)
        }

        if s.scamScore > 0 { add("scam-penalty", -Double(s.scamScore)) }

        if hasURL, !cached { add("prelinked-url", 4) }

        if let pref = opts.preferAddonId, !pref.isEmpty, s.addonId == pref { add("origin-addon", 250) }

        let trusted = trustedAddonPoints(s)
        if trusted.delta > 0 { add(trusted.signal, trusted.delta) }
        let priority = addonPriorityPoints(s)
        if priority.delta > 0 { add(priority.signal, priority.delta) }

        let playability = playabilityPenalty(s)
        if playability < 0 { add("webview2-unfriendly", playability) }

        let bitrate = bitrateBudgetPenalty(s, opts, cached: cached)
        if bitrate.delta < 0 { add(bitrate.signal, bitrate.delta) }

        let expectedMin = JS.truthy(opts.runtimeMinutes) ? expectedMinSizeBytes(s.resolution, opts.runtimeMinutes!) : nil
        let hasValidSize = JS.truthy(s.size) && JS.truthy(expectedMin) && s.size! >= expectedMin!

        let sizePenalty = sizeMislabelPenalty(s, expectedMin)
        if sizePenalty < 0 { add("size-mismatch", sizePenalty) }

        let desync = camInFilenamePenalty(s)
        if desync < 0 { add("title-says-hires-filename-says-cam", desync) }

        let undersized = undersizedNewReleasePenalty(s, opts, clock: clock)
        if undersized.delta < 0 { add(undersized.signal, undersized.delta) }

        let tiny = impossiblySmallMoviePenalty(s, opts, clock: clock)
        if tiny.delta < 0 { add(tiny.signal, tiny.delta) }

        let recency = freshTheatricalAdjust(s, opts, hasValidSize: hasValidSize, corpus: corpus, clock: clock)
        if recency.delta != 0 { add(recency.signal, recency.delta) }

        return ScoredStream(parsed: s, score: score, reasons: reasons, tier: tier(of: s))
    }

    // MARK: Ranking

    /// A stable sort by a JavaScript-style comparator: negative puts `a` first, zero keeps their order.
    static func stableSorted<T>(_ items: [T], _ compare: (T, T) -> Double) -> [T] {
        var order = Array(items.indices)
        order.sort { i, j in
            let c = compare(items[i], items[j])
            return c < 0 || ((c == 0 || c.isNaN) && i < j)
        }
        return order.map { items[$0] }
    }

    public static func rankAndPick(
        _ scored: [ScoredStream], activeDebrids: [DebridSlug], preferAAC: Bool = false, respectAddonOrder: Bool = false
    ) -> RankedPicker {
        let maxSafe = 9_007_199_254_740_991.0
        func pri(_ s: ScoredStream) -> Double { s.addonPriority ?? maxSafe }
        func ret(_ s: ScoredStream) -> Double { s.addonReturnIdx ?? maxSafe }
        func orNext(_ x: Double, _ y: () -> Double) -> Double { x != 0 && !x.isNaN ? x : y() }
        // Whether a stream is cached is read from its text, so it is worked out once per stream.
        let items = scored.map { ($0, StreamCached.isCached($0.parsed, activeDebrids)) }
        let ranked = stableSorted(items) { a, b in
            respectAddonOrder
                ? orNext(pri(a.0) - pri(b.0)) { orNext(ret(a.0) - ret(b.0)) { b.0.score - a.0.score } }
                : b.0.score - a.0.score
        }
        let all = ranked.map(\.0)
        let cachedFirst = stableSorted(ranked) { a, b in (b.1 ? 1 : 0) - (a.1 ? 1 : 0) }
        var byTier: [Tier: ScoredStream] = [:]
        for (s, _) in cachedFirst where byTier[s.tier] == nil { byTier[s.tier] = s }

        let firstCached = ranked.first { $0.1 }
        var primary = firstCached?.0
        if preferAAC, primary != nil, let aac = ranked.first(where: { $0.1 && $0.0.audio.codec == .aac }) {
            primary = aac.0
        }
        return RankedPicker(primary: primary, byTier: byTier, all: all)
    }
}
