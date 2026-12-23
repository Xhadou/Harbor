import Foundation

/// What one addon said to the search for sources.
public struct AddonAnswer: Sendable {
    public enum Failure: Sendable, Hashable { case timedOut, refused, unreachable }
    public var place: Int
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
    /// A filter of the settings matched nothing, so everything is shown.
    public var fellBack = false

    public init() {}

    /// The ones that start by themselves: a page elsewhere never does.
    public var playable: [ScoredStream] { all.filter { !$0.parsed.stream.opensPage } }
}

extension AddonClient {
    /// The addons one after another as they answer; it ends when all have, or have had their time.
    /// `plugins` answers for those of `addons` that are plugins on this Mac; `ahead` may have asked some already.
    public func answers(_ addons: [Addon], type: String, id: String, choices: StreamChoices, plugins: (@Sendable (Addon) async throws -> JSON)? = nil, ahead: AnswersAhead? = nil) -> (asked: Int, answers: AsyncStream<AddonAnswer>) {
        let ranker = AddonRanking.resolveRanks(addons.map(\.ranked), prefs: choices.priority)
        let asked = addons.enumerated().filter { $0.element.serves("stream", type: type, id: id) }
        let stream = AsyncStream<AddonAnswer> { out in
            let work = Task {
                await withTaskGroup(of: Void.self) { group in
                    for (i, addon) in asked {
                        let place = ranker.map { Double($0.rank(index: i, addon: addon.ranked)) } ?? (choices.addonOrder ? Double(i) : nil)
                        group.addTask {
                            var a = AddonAnswer(place: i, name: addon.name, streams: [])
                            do {
                                let body: JSON = if let early = await ahead?.take(address(addon, type, id)) { early } else { try await body(addon, type, id, choices, plugins) }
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
        return (asked.count, stream)
    }

    /// Asks the addons for a video that may be played next, and leaves what they say with `ahead`.
    public func askAhead(_ addons: [Addon], type: String, id: String, choices: StreamChoices, plugins: (@Sendable (Addon) async throws -> JSON)? = nil, _ ahead: AnswersAhead) async {
        for addon in addons where addon.serves("stream", type: type, id: id) {
            await ahead.begin(address(addon, type, id)) { try await body(addon, type, id, choices, plugins) }
        }
    }

    private func address(_ addon: Addon, _ type: String, _ id: String) -> String { "\(addon.base)/stream/\(type)/\(id).json" }

    private func body(_ addon: Addon, _ type: String, _ id: String, _ choices: StreamChoices, _ plugins: (@Sendable (Addon) async throws -> JSON)?) async throws -> JSON {
        let limit = Duration.milliseconds(Int(choices.addonTimeout * 1000))
        if addon.isPlugin, let plugins { return try await inTime(limit + .seconds(1)) { try await plugins(addon) } }
        return .object(try await inTime(limit) { try await http.getObject(address(addon, type, id)) })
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
        let shown = streams.filter { $0.opensPage || playable($0, torrents: torrents.enabled || fetched) }
        if shown.isEmpty && services.library.isEmpty { return out }
        var choices = choices
        if unchecked { choices.safety = .off }
        let input = PipelineInput(
            trust: choices.trust(asked),
            score: ScoreOptions(activeDebrids: services.slugs, preferredLanguages: choices.languages.isEmpty ? nil : choices.languages, bandwidthMbps: choices.bandwidth,
                                mediaKind: asked.type == "movie" ? .movie : .series, respectAddonOrder: choices.addonOrder),
            debrids: services.holdings, priorityActive: !choices.priority.isEmpty)
        let result = StreamPipeline.run(library: services.library, addons: shown, input: input, clock: clock)
        out.dropped = result.rejected.map(\.reason)
        let usable = result.picker.all.filter { !$0.parsed.playsFromPeers || fetched || torrents.allows($0.parsed) }
        let listed = StreamModes.filter(usable, mode: mode)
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
