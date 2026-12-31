import Foundation

/// What one addon said to the search for sources.
public struct AddonAnswer: Sendable, Equatable {
    public enum Failure: Sendable, Hashable { case timedOut, refused, unreachable }
    public var place: Int
    /// The addon's own id, and its name.
    public var id: String
    public var name: String
    public var streams: [AddonStream]
    public var failure: Failure?
}

/// The sources found so far as the settings rank them, with what was left out and why.
public struct FoundSources: Sendable {
    /// Best first, pages elsewhere among them.
    public var all: [ScoredStream] = []
    public var primary: ScoredStream?
    /// How many came in, and why the checks let some go.
    public var raw = 0
    public var dropped: [String] = []
    public var flagged: [FlaggedSource] = []
    /// A filter of the settings matched nothing, so everything is shown.
    public var fellBack = false
    /// Before the filters of the settings narrowed it: where the source of last time is looked for.
    public var unfiltered: [ScoredStream] = []

    public var tally = SourceTally()

    /// The texts of `all`, read ahead for the rows (`read`).
    public private(set) var readings: [Int: SourceReading] = [:]

    public init() {}

    /// Everything its rows show is read now, where nothing is drawn meanwhile.
    public func read() -> FoundSources {
        var out = self
        out.readings = SourceReading.all(all)
        return out
    }

    /// The ones that start by themselves: a page elsewhere never does.
    public var playable: [ScoredStream] { all.filter { !$0.parsed.stream.opensPage && !PickTrouble.isNzb($0.parsed.stream) } }
}

extension AddonClient {
    /// The addons one after another as they answer; it ends when all have, or have had their time. `asked`: their ids.
    /// `plugins` answers for those of `addons` that are plugins on this Mac; `ahead` may have asked some already.
    public func answers(_ addons: [Addon], _ question: SourceQuestion, choices: StreamChoices, plugins: (@Sendable (Addon) async throws -> JSON)? = nil, ahead: AnswersAhead? = nil) -> (asked: [String], answers: AsyncStream<AddonAnswer>) {
        let ranker = AddonRanking.resolveRanks(addons.map(\.ranked), prefs: choices.priority)
        let asked = addons.enumerated().compactMap { i, addon in question.plan(addon).map { (i, addon, $0) } }
        let stream = AsyncStream<AddonAnswer> { out in
            let work = Task {
                await withTaskGroup(of: Void.self) { group in
                    for (i, addon, plan) in asked {
                        let place = ranker.map { Double($0.rank(index: i, addon: addon.ranked)) } ?? (choices.addonOrder ? Double(i) : nil)
                        group.addTask {
                            var a = AddonAnswer(place: i, id: addon.id, name: addon.name, streams: [])
                            do {
                                let body: JSON = if let early = await ahead?.take(address(addon, plan)) { early } else { try await body(addon, plan, choices, plugins) }
                                try Task.checkCancellation()
                                a.streams = RankedSources.read(body, addon: addon, priority: place)
                            } catch is CancellationError { return } catch let e as AddonAnswer.Failure { a.failure = e } catch is HTTPStatus { a.failure = .refused } catch is Unreachable { a.failure = .unreachable } catch { a.failure = .refused }
                            out.yield(a)
                        }
                    }
                }
                out.finish()
            }
            out.onTermination = { _ in work.cancel() }
        }
        return (asked.map(\.1.id), stream)
    }

    /// How long the addons `answers` would ask have had already; nil unless `ahead` has asked every one.
    public func askedAhead(_ addons: [Addon], _ question: SourceQuestion, _ ahead: AnswersAhead) async -> AnswersAhead.Head? {
        var keys: [Int: String] = [:]
        for (i, addon) in addons.enumerated() { if let plan = question.plan(addon) { keys[i] = address(addon, plan) } }
        return await ahead.head(keys)
    }

    /// Asks the addons for a video that may be played next, and leaves what they say with `ahead`.
    public func askAhead(_ addons: [Addon], _ question: SourceQuestion, choices: StreamChoices, plugins: (@Sendable (Addon) async throws -> JSON)? = nil, _ ahead: AnswersAhead, keeps: Duration? = nil) async {
        for addon in addons {
            guard let plan = question.plan(addon) else { continue }
            await ahead.begin(address(addon, plan), keeps: keeps) { try await body(addon, plan, choices, plugins) }
        }
    }

    private func address(_ addon: Addon, _ plan: SourceQuestion.Plan) -> String {
        ([addon.base] + plan.asks.flatMap { [$0.id] + $0.types } + plan.others).joined(separator: "|")
    }

    private func body(_ addon: Addon, _ plan: SourceQuestion.Plan, _ choices: StreamChoices, _ plugins: (@Sendable (Addon) async throws -> JSON)?) async throws -> JSON {
        if addon.isPlugin, let plugins { return try await inTime(.seconds(choices.addonTimeout + 1)) { try await plugins(addon) } }
        let wait = AddonRanking.wait(addon.ranked, setting: choices.addonTimeout)
        @Sendable func ask(_ type: String, _ id: String) async throws -> [JSON] {
            try await inTime(.seconds(wait)) { try await http.getObject(addonURL(addon.base, "stream/\(type)/\(id).json"), patience: wait).array("streams") ?? [] }
        }
        @Sendable func whole(_ a: SourceQuestion.Ask) async throws -> [JSON] {
            let first = try await ask(a.types[0], a.id)
            if !first.isEmpty || a.types.count < 2 { return first }
            return try await withThrowingTaskGroup(of: (Int, [JSON]).self) { group in
                for (i, type) in a.types.enumerated().dropFirst() { group.addTask { (i, (try? await ask(type, a.id)) ?? []) } }
                var got: [Int: [JSON]] = [:]
                for try await (i, list) in group { got[i] = list }
                return got.sorted { $0.key < $1.key }.first { !$0.value.isEmpty }?.value ?? []
            }
        }
        var found: [JSON] = [], failure: (any Error)?
        await withTaskGroup(of: (Int, Result<[JSON], any Error>).self) { group in
            for (i, a) in plan.asks.enumerated() { group.addTask { do { return (i, .success(try await whole(a))) } catch { return (i, .failure(error)) } } }
            var got = [[JSON]](repeating: [], count: plan.asks.count)
            for await (i, r) in group { do { got[i] = try r.get() } catch { failure = error } }
            found = got.flatMap(\.self)
        }
        // An addon may list a show under one of its other numbers only.
        if found.isEmpty, failure == nil {
            for id in plan.others {
                do { found = try await ask(plan.asks[0].types[0], id) } catch { failure = error }
                if !found.isEmpty || Task.isCancelled { break }
            }
        }
        if found.isEmpty, let failure { throw failure }
        return .object(["streams": .array(found)])
    }
}

extension AddonAnswer.Failure: Error {}

private func inTime<T: Sendable>(_ limit: Duration, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await work() }
        group.addTask { try await Task.sleep(for: limit); throw AddonAnswer.Failure.timedOut }
        defer { group.cancelAll() }
        return try await group.next()!
    }
}

extension RankedSources {
    /// `streams` as the settings rank them, with everything a page to pick from asks. `services`: those the
    /// profile has a key for, with what they hold; a torrent one of them holds or could fetch is shown as well.
    public static func found(_ streams: [AddonStream], for asked: StreamChoices.Asked, choices: StreamChoices, torrents: TorrentRules = TorrentRules(enabled: false),
                             services: SourceServices = SourceServices(), mode: String? = nil, unchecked: Bool = false, clock: StreamClock) -> FoundSources {
        var out = FoundSources()
        let fetched = !services.slugs.isEmpty
        out.raw = streams.count + services.library.count
        let shown = streams.filter { $0.opensPage || PickTrouble.isNzb($0) || playable($0, torrents: torrents.enabled || fetched) }
        if shown.isEmpty && services.library.isEmpty { return out }
        var choices = choices
        if unchecked { choices.safety = .off }
        let facts = asked.facts
        let input = PipelineInput(
            trust: choices.trust(asked),
            score: ScoreOptions(activeDebrids: services.slugs, preferredLanguages: choices.languages.isEmpty ? nil : choices.languages, bandwidthMbps: choices.bandwidth,
                                releaseDate: facts?.released, mediaKind: asked.type == "movie" ? .movie : .series, runtimeMinutes: facts?.runtime,
                                preferAddonId: facts?.originId, preferredReleaseGroup: facts?.group, respectAddonOrder: choices.addonOrder),
            debrids: services.holdings, isAnime: facts?.isAnime ?? false, animeAbsoluteEpisode: facts?.absolute, animeEpisodeAliases: facts?.aliases,
            animeEpisodeCoordinates: facts?.coordinates, animeSplitPart: facts?.splitPart, priorityActive: !choices.priority.isEmpty)
        let result = StreamPipeline.run(library: services.library, addons: shown, input: input, clock: clock)
        out.dropped = result.rejected.map(\.reason)
        out.flagged = result.rejected.map { .init(source: ScoredStream(parsed: $0.stream, score: 0, reasons: [], tier: .rough), reason: $0.reason) }
            .filter { !$0.source.parsed.stream.opensPage && (!$0.source.parsed.playsFromPeers || fetched || torrents.allows($0.source.parsed)) }
        let usable = result.picker.all.filter { !$0.parsed.playsFromPeers || fetched || torrents.allows($0.parsed) }
        let listed = StreamModes.filter(usable, mode: mode)
        out.unfiltered = listed
        out.tally = SourceTally(raw: services.library + streams, kept: result.picker.all)
        out.all = choices.narrowed(listed)
        out.fellBack = choices.filter.map { f in !listed.isEmpty && !listed.contains { CustomStreamFilters.matches($0.parsed, f) } } ?? false
        out.primary = result.picker.primary.flatMap { out.all.contains($0) ? $0 : nil } ?? out.all.first { SourceTable.isCachedAnywhere($0.parsed) } ?? out.all.first
        return out
    }
}

extension ParsedStream {
    /// Whether a service of the profile holds the torrent, so that it plays from there and not from peers.
    public var heldByDebrid: Bool { TorrentSource(stream) != nil && (cached.values.contains(true) || inLibrary.values.contains(true)) }
    /// A torrent no service holds: it comes from other viewers' computers.
    public var playsFromPeers: Bool { TorrentSource(stream) != nil && !heldByDebrid }
}

extension ScoredStream: StreamModeCandidate {
    public var addonStream: AddonStream { parsed.stream }
    public var cachedFlags: [DebridSlug: Bool]? { parsed.cached }
}
