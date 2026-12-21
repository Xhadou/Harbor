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
                    guard let body = try? await http.getObject("\(addon.base)/stream/\(type)/\(id).json") else { return (i, []) }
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

    /// What the app can open itself: a link, not a torrent (stage 5) or a page elsewhere.
    public static func playable(_ s: AddonStream) -> Bool {
        guard let url = s.url, !url.isEmpty else { return false }
        return url.hasPrefix("http://") || url.hasPrefix("https://") || url.hasPrefix("file://")
    }

    /// Ranked best first. Only sources the app can play are kept.
    public static func rank(_ streams: [AddonStream], type: String, preferredLanguages: [String] = [], clock: StreamClock) -> [ScoredStream] {
        let playable = streams.filter(playable)
        if playable.isEmpty { return [] }
        let input = PipelineInput(score: ScoreOptions(
            activeDebrids: [], preferredLanguages: preferredLanguages.isEmpty ? nil : preferredLanguages,
            mediaKind: type == "movie" ? .movie : .series))
        return StreamPipeline.run(addons: playable, input: input, clock: clock).picker.all
    }
}
