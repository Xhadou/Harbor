import Foundation

// Sources as the Mac's picker lists them: every addon that serves the title asked at once, each
// answer read as the TypeScript reads it (AddonStream), then ranked by StreamPipeline.

extension AddonClient {
    /// The addons' sources for `id`, unranked, in the addons' order; each carries the addon it came
    /// from and its place in that addon's answer. An addon that fails gives none.
    public func addonStreams(_ addons: [Addon], type: String, id: String) async -> [AddonStream] {
        let serving = addons.filter { $0.serves("stream", type: type, id: id) }
        return await withTaskGroup(of: (Int, [AddonStream]).self) { group in
            for (i, addon) in serving.enumerated() {
                group.addTask {
                    guard let body = try? await http.getObject(addonURL(addon.base, "stream/\(type)/\(id).json")) else { return (i, []) }
                    return (i, RankedSources.read(.object(body), addon: addon))
                }
            }
            var answers = [[AddonStream]](repeating: [], count: serving.count)
            for await (i, list) in group { answers[i] = list }
            return answers.flatMap { $0 }
        }
    }
}

public enum RankedSources {
    /// One addon's `{streams: [...]}`, each stream labelled with the addon and its place in the answer.
    public static func read(_ body: JSON, addon: Addon, priority: Double? = nil) -> [AddonStream] {
        (body["streams"]?.array ?? []).enumerated().compactMap { i, raw in
            guard raw.object != nil else { return nil }
            var s = AddonStream(json: raw)
            s.addonId = addon.id.isEmpty ? addon.base : addon.id
            s.addonName = addon.name
            s.addonUrl = addon.base
            s.addonReturnIdx = Double(i)
            s.addonPriority = priority
            return s
        }
    }

    /// What the app can open itself: a link, a YouTube video, and a torrent where they are switched
    /// on. Not a page elsewhere.
    public static func playable(_ s: AddonStream, torrents: Bool = false) -> Bool {
        guard let key = s.sourceKey else { return false }
        return key.hasPrefix("torrent:") ? torrents : true
    }

    /// Ranked best first. Only sources the app can play are kept.
    public static func rank(_ streams: [AddonStream], type: String, preferredLanguages: [String] = [],
                            torrents: TorrentRules = TorrentRules(enabled: false), clock: StreamClock) -> [ScoredStream] {
        let playable = streams.filter { playable($0, torrents: torrents.enabled) }
        if playable.isEmpty { return [] }
        let input = PipelineInput(score: ScoreOptions(
            activeDebrids: [], preferredLanguages: preferredLanguages.isEmpty ? nil : preferredLanguages,
            mediaKind: type == "movie" ? .movie : .series))
        return StreamPipeline.run(addons: playable, input: input, clock: clock).picker.all.filter {
            TorrentSource($0.parsed.stream) == nil || torrents.allows($0.parsed)
        }
    }
}

extension AddonStream {
    /// What names this source from one time to the next: its link, or the torrent's file, whose
    /// address on this Mac differs every time. Nil for what the app cannot open.
    public var sourceKey: String? {
        if let url, !url.isEmpty { return ["http://", "https://", "file://"].contains(where: url.hasPrefix) ? url : nil }
        if let t = TorrentSource(self) { return "torrent:\(t.infoHash)/\(t.fileIdx.map(String.init) ?? "")" }
        if let ytId, !ytId.isEmpty { return "youtube:\(ytId)" }
        return nil
    }
}
