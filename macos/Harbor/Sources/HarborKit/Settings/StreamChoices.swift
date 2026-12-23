import Foundation

/// What a profile's settings say about its sources: how strictly they are checked, which come
/// first, and how long an addon may take (episode-pipeline-input.ts, play-picker.tsx).
public struct StreamChoices: Sendable {
    public enum Safety: String, Sendable { case strict, balanced, off }

    public var safety = Safety.strict
    public var languages: [String] = []
    public var onlyMyLanguages = false
    public var addonOrder = true
    public var addonTimeout = 30.0
    /// The addons put in order, by key.
    public var priority: [String] = []
    public var filter: CustomStreamFilter?
    /// Megabits a second the line can carry; sources that need more rank lower.
    public var bandwidth: Double?

    public init() {}

    public init(settings: JSON.Object?) {
        guard let s = settings else { return }
        safety = s.string("streamFilterLevel").flatMap(Safety.init) ?? .strict
        languages = s.strings("preferredLanguages") ?? []
        onlyMyLanguages = s.bool("requirePreferredLanguage") ?? false
        addonOrder = (s.string("streamSort") ?? "addon") == "addon"
        addonTimeout = min(max(s["addonTimeoutSec"]?.looseDouble ?? 30, 8), 120)
        priority = StreamPriorityList.read(s).map(\.key)
        filter = CustomStreamFilters.active(s)
        bandwidth = s["bandwidthMbps"]?.looseDouble.flatMap { $0 > 0 ? $0 : nil }
    }

    /// What was asked for, for the checks: the title, its year, and the episode of a show.
    public struct Asked: Sendable {
        public var type: String
        public var id: String
        public var name: String
        public var year: Int?
        public var genres: [String]
        public var season: Int?
        public var episode: Int?

        public init(type: String, id: String, name: String, year: Int? = nil, genres: [String] = [], season: Int? = nil, episode: Int? = nil) {
            self.type = type; self.id = id; self.name = name; self.year = year; self.genres = genres; self.season = season; self.episode = episode
        }
    }

    func trust(_ asked: Asked) -> TrustOptions {
        // An anime listing numbers its episodes its own way, so a file's season and episode can't be held against it.
        let own = !asked.id.hasPrefix("tt") && !asked.id.hasPrefix("tmdb:")
        return TrustOptions(
            kind: asked.type == "movie" ? .movie : .series, expectedTitle: asked.name, expectedYear: asked.year,
            expectedSeason: own ? nil : asked.season, expectedEpisode: own ? nil : asked.episode,
            allowSeasonPacks: safety != .strict, strict: safety == .strict, disabled: safety == .off,
            isAnime: isAnime(id: asked.id, genres: asked.genres))
    }

    /// The part of the list the settings let through; all of it when nothing would be left.
    func narrowed(_ list: [ScoredStream]) -> [ScoredStream] {
        var out = list
        if onlyMyLanguages, !languages.isEmpty {
            let mine = out.filter { Self.speaks($0.parsed.audioLanguages, languages) }
            if !mine.isEmpty { out = mine }
        }
        if let filter {
            let matching = out.filter { CustomStreamFilters.matches($0.parsed, filter) }
            if !matching.isEmpty { out = matching }
        }
        return out
    }

    /// A source that names no language, or several, counts as a match.
    static func speaks(_ audio: [String], _ languages: [String]) -> Bool {
        if audio.isEmpty || audio.contains("Multi") { return true }
        return audio.contains { a in languages.contains { a.lowercased().hasPrefix($0.lowercased()) } }
    }
}

extension RankedSources {
    /// `streams` as the profile's settings rank and narrow them, best first. With a debrid service
    /// every torrent is kept, as the service can fetch it. `pages`: with what opens in a browser only.
    public static func rank(_ streams: [AddonStream], for asked: StreamChoices.Asked, choices: StreamChoices,
                            torrents: TorrentRules = TorrentRules(enabled: false), services: SourceServices = SourceServices(), pages: Bool = false,
                            clock: StreamClock) -> [ScoredStream] {
        let fetched = !services.slugs.isEmpty
        let playable = streams.filter { playable($0, torrents: torrents.enabled || fetched) || (pages && $0.isPage) }
        if playable.isEmpty && services.library.isEmpty { return [] }
        let input = PipelineInput(
            trust: choices.trust(asked),
            score: ScoreOptions(activeDebrids: services.slugs, preferredLanguages: choices.languages.isEmpty ? nil : choices.languages, bandwidthMbps: choices.bandwidth,
                                mediaKind: asked.type == "movie" ? .movie : .series, respectAddonOrder: choices.addonOrder),
            debrids: services.holdings, priorityActive: !choices.priority.isEmpty)
        let all = StreamPipeline.run(library: services.library, addons: playable, input: input, clock: clock).picker.all
        return choices.narrowed(all.filter { fetched || TorrentSource($0.parsed.stream) == nil || torrents.allows($0.parsed) })
    }
}

extension AddonClient {
    /// The addons' sources for `id`, each carrying its addon's place in the profile's order. An
    /// addon that hasn't answered in time gives none.
    public func addonStreams(_ addons: [Addon], type: String, id: String, choices: StreamChoices) async -> [AddonStream] {
        let ranker = AddonRanking.resolveRanks(addons.map(\.ranked), prefs: choices.priority)
        let asked = addons.enumerated().filter { $0.element.serves("stream", type: type, id: id) }
        let limit = Duration.milliseconds(Int(choices.addonTimeout * 1000))
        return await withTaskGroup(of: (Int, [AddonStream]).self) { group in
            for (i, addon) in asked {
                let place = ranker.map { Double($0.rank(index: i, addon: addon.ranked)) } ?? (choices.addonOrder ? Double(i) : nil)
                group.addTask {
                    let body = await within(limit) { try? await http.getObject("\(addon.base)/stream/\(type)/\(id).json") }
                    return (i, body.map { RankedSources.read(.object($0), addon: addon, priority: place) } ?? [])
                }
            }
            var answers: [Int: [AddonStream]] = [:]
            for await (i, list) in group { answers[i] = list }
            return asked.flatMap { answers[$0.offset] ?? [] }
        }
    }
}

/// `work`'s result, or nil when it takes longer than `limit`; the work is then cancelled.
private func within<T: Sendable>(_ limit: Duration, _ work: @escaping @Sendable () async -> T?) async -> T? {
    await withTaskGroup(of: T?.self) { group in
        group.addTask { await work() }
        group.addTask { try? await Task.sleep(for: limit); return nil }
        let first = await group.next() ?? nil
        group.cancelAll()
        return first
    }
}
