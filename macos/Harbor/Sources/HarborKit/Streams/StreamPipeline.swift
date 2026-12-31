import Foundation

/// What a debrid service said about the sources: which it holds, and which are in the viewer's library.
public struct DebridHoldings: Sendable {
    public var slug: DebridSlug
    /// Lowercase info hashes the service has cached.
    public var cachedHashes: Set<String>
    /// Lowercase info hashes in the viewer's own library there.
    public var libraryHashes: Set<String>

    public init(slug: DebridSlug, cachedHashes: Set<String> = [], libraryHashes: Set<String> = []) {
        self.slug = slug
        self.cachedHashes = cachedHashes
        self.libraryHashes = libraryHashes
    }
}

public struct PipelineInput: Sendable {
    public var trust: TrustOptions?
    public var score: ScoreOptions
    public var debrids: [DebridHoldings]
    public var isAnime: Bool
    public var animeAbsoluteEpisode: Double?
    public var animeEpisodeAliases: [Double]?
    public var animeEpisodeCoordinates: [(Double, Double)]?
    public var animeSplitPart: Int?
    /// Whether the viewer ranked their addons, so that order outweighs the score.
    public var priorityActive: Bool
    /// The browser build prefers AAC for what it plays itself; the app does not.
    public var preferAAC: Bool

    public init(
        trust: TrustOptions? = nil, score: ScoreOptions, debrids: [DebridHoldings] = [], isAnime: Bool = false,
        animeAbsoluteEpisode: Double? = nil, animeEpisodeAliases: [Double]? = nil,
        animeEpisodeCoordinates: [(Double, Double)]? = nil, animeSplitPart: Int? = nil, priorityActive: Bool = false,
        preferAAC: Bool = false
    ) {
        self.trust = trust
        self.score = score
        self.debrids = debrids
        self.isAnime = isAnime
        self.animeAbsoluteEpisode = animeAbsoluteEpisode
        self.animeEpisodeAliases = animeEpisodeAliases
        self.animeEpisodeCoordinates = animeEpisodeCoordinates
        self.animeSplitPart = animeSplitPart
        self.priorityActive = priorityActive
        self.preferAAC = preferAAC
    }
}

public struct PipelineResult: Sendable {
    public var picker: RankedPicker
    public var rejected: [Rejection]
}

/// Sources as fetched in, ranked out: parse, drop what cannot be right, score, order, pick.
public enum StreamPipeline {
    private static let gib = 1_073_741_824.0

    /// Two results with the same playback are one; the first stands, and later ones only add their `sources`.
    /// A result with no playback identity is never a duplicate. The same link from two installed addons is
    /// kept twice, so that each addon's tab shows it.
    public static func mergeAndDedupe(library: [AddonStream], addons: [AddonStream]) -> [AddonStream] {
        var order: [AddonStream] = []
        var index: [String: Int] = [:]
        for s in library + addons {
            var key: String?
            switch StreamIdentity.key(s) {
            case .key(let identity):
                key = StreamIdentity.stringifyArray([s.addonUrl.map(JSON.string) ?? .null, .string(s.addonId), .string(identity)])
            case .unique: key = nil
            }
            if let key, let i = index[key] {
                if let more = s.sources, !more.isEmpty {
                    var seen = Set<String>()
                    order[i].sources = ((order[i].sources ?? []) + more).filter { seen.insert($0).inserted }
                }
            } else {
                var copy = s
                copy.contributors = [AddonStream.Contributor(id: s.addonId, name: s.addonName)]
                if let key { index[key] = order.count }
                order.append(copy)
            }
        }
        return order
    }

    /// What was read of a source, for the next look at the same list: it is ranked again with every answer that comes.
    private static let known = Locked<[AddonStream: ParsedStream]>([:])
    private static let mostKnown = 4_000

    /// Reading is most of the work, and one source has nothing to do with the next: every core takes some.
    static func read(_ all: [AddonStream]) -> [ParsedStream] {
        let had = known.withLock { k in all.map { k[$0] } }
        let new = all.indices.filter { had[$0] == nil }
        let fresh = new.sideBySide { StreamParser.parse(all[$0]) }
        if !new.isEmpty {
            known.withLock { k in
                if k.count + new.count > mostKnown { k = [:] }
                for (i, p) in zip(new, fresh) { k[all[i]] = p }
            }
        }
        var next = fresh.makeIterator()
        return all.indices.map { i in
            var p = had[i] ?? next.next()!
            p.ordinal = i
            return p
        }
    }

    private static func applyDebridFlags(_ parsed: inout [ParsedStream], _ debrids: [DebridHoldings]) {
        if debrids.isEmpty { return }
        for i in parsed.indices {
            guard JS.truthy(parsed[i].stream.infoHash) else { continue }
            let h = JS.lowercased(parsed[i].stream.infoHash!)
            for d in debrids {
                let cached = d.cachedHashes.contains(h)
                let inLibrary = d.libraryHashes.contains(h)
                if !cached, !inLibrary { continue }
                parsed[i].cached[d.slug] = true
                if inLibrary { parsed[i].inLibrary[d.slug] = true }
                parsed[i].cacheVerified[d.slug] = true
            }
        }
    }

    private static func animeEpisodeFilter(_ parsed: [ParsedStream], _ input: PipelineInput) -> (kept: [ParsedStream], extra: [Rejection]) {
        guard input.trust?.disabled != true, input.isAnime, let expected = input.animeAbsoluteEpisode else { return (parsed, []) }
        var valid: Set<Double> = [expected]
        for a in input.animeEpisodeAliases ?? [] where a.isFinite && a >= 1 { valid.insert(a) }
        let (keep, drop) = AnimeCore.partitionByExactEpisode(
            parsed, valid: valid, coordinates: input.animeEpisodeCoordinates, splitPart: input.animeSplitPart,
            entryTitles: input.trust?.expectedTitles)
        return (
            keep,
            drop.map {
                Rejection(stream: $0, reason: "anime-episode-mismatch:\($0.episode.map { String($0) } ?? "null")-vs-\(JS.string(expected))")
            }
        )
    }

    // MARK: Early leaks

    private static func hasRescuableReason(_ r: String) -> Bool { JS.startsWith(r, "fresh-cinema-fake") || JS.startsWith(r, "new-release-stub") }

    /// A fresh cinema release that several different uploaders carry at the same size is real, not a fake.
    private static func corroboratedLeaks(_ rejected: [Rejection], _ trust: TrustOptions, clock: StreamClock) -> [ParsedStream] {
        guard let rd = trust.releaseDate, !rd.isEmpty, let t = clock.parse(rd) else { return [] }
        let days = (clock.nowMilliseconds - t) / 86_400_000
        if !(days > -90 && days < 60) { return [] }
        var order: [String] = []
        var clusters: [String: [ParsedStream]] = [:]
        for r in rejected where hasRescuableReason(r.reason) {
            let s = r.stream
            guard s.resolution == .p1080 || s.resolution == .k4, let size = s.size, size >= (s.resolution == .k4 ? 2.5 * gib : gib) else {
                continue
            }
            let bucket = JS.round(size / gib * 4) / 4
            let key = "\(s.resolution.rawValue)|\(JS.string(bucket))"
            if clusters[key] == nil { order.append(key) }
            clusters[key, default: []].append(s)
        }
        var rescued: [ParsedStream] = []
        for key in order {
            let streams = clusters[key]!
            let groups = Set(streams.compactMap(\.releaseGroupNormalized).filter { !$0.isEmpty })
            if streams.count >= 3 || groups.count >= 2 { rescued += streams }
        }
        return rescued
    }

    private static func finalizeWithRescue(
        _ picker: RankedPicker, _ rejected: [Rejection], _ trust: TrustOptions, _ score: ScoreOptions, preferAAC: Bool, clock: StreamClock
    ) -> (picker: RankedPicker, rejected: [Rejection]) {
        let rescued = corroboratedLeaks(rejected, trust, clock: clock)
        if rescued.isEmpty { return (picker, rejected) }
        let keep = picker.all.map(\.parsed) + rescued
        let corpus = StreamScoring.corpusStats(keep, score, clock: clock)
        let scored = keep.map { StreamScoring.score($0, score, corpus: corpus, clock: clock) }
        let newPicker = StreamScoring.rankAndPick(
            scored, activeDebrids: score.activeDebrids, preferAAC: preferAAC, respectAddonOrder: score.respectAddonOrder == true)
        let ids = Set(rescued.map(\.ordinal))
        return (newPicker, rejected.filter { !ids.contains($0.stream.ordinal) })
    }

    // MARK: Run

    /// Everything the pipeline does once the addons have answered. `library` are sources from the viewer's
    /// own debrid libraries; they come first and win a tie with an addon's copy.
    public static func run(library: [AddonStream] = [], addons: [AddonStream], input: PipelineInput, clock: StreamClock) -> PipelineResult {
        let merged = mergeAndDedupe(library: library, addons: addons)
        var pre = read(merged)
        if input.isAnime { AnimeFilenames.enhance(&pre) }
        var (parsed, animeRejected) = animeEpisodeFilter(pre, input)
        applyDebridFlags(&parsed, input.debrids)

        let trust = input.trust ?? TrustOptions()
        let (keep, rejected) = StreamTrust.apply(parsed, trust, clock: clock)
        let corpus = StreamScoring.corpusStats(keep, input.score, clock: clock)
        let scored = keep.map { StreamScoring.score($0, input.score, corpus: corpus, clock: clock) }
        let picker = StreamScoring.rankAndPick(
            scored, activeDebrids: input.score.activeDebrids, preferAAC: input.preferAAC,
            respectAddonOrder: input.score.respectAddonOrder == true)
        let fin = finalizeWithRescue(picker, rejected, trust, input.score, preferAAC: input.preferAAC, clock: clock)
        return PipelineResult(
            picker: StreamPriority.apply(fin.picker, active: input.priorityActive, activeDebrids: input.score.activeDebrids),
            rejected: fin.rejected + animeRejected)
    }
}
