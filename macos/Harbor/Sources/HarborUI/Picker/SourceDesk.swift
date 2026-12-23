import HarborKit
import SwiftUI

extension AppModel {
    var torbox: TorBoxDebrid? { browse?.tbKey.flatMap { $0.isEmpty ? nil : TorBoxDebrid(key: $0, http: outside) } }

    /// The services the profile has a key for and this app plays from.
    var pickDebrids: [PickDebrid] { torbox == nil ? [] : [PickDebrid(slug: .tb, name: "TorBox", queues: true)] }

    /// What has failed to play since the app was opened, by source: marked in the list, and not picked again.
    var failedSources: FailedSources { .shared }
}

@MainActor @Observable
final class FailedSources {
    static let shared = FailedSources()
    private(set) var keys: Set<String> = []
    func add(_ s: AddonStream?) { if let key = s?.sourceKey { keys.insert(key) } }
    func remove(_ s: AddonStream) { if let key = s.sourceKey { keys.remove(key) } }
    func has(_ s: AddonStream) -> Bool { !keys.isEmpty && s.sourceKey.map(keys.contains) == true }
}

/// One search for a video's sources: the addons as they answer, what TorBox holds of them, and the list they make.
@MainActor @Observable
final class SourceDesk {
    private(set) var found = FoundSources()
    private(set) var failures: [AddonAnswer] = []
    private(set) var asked = 0
    private(set) var done = false
    /// Why TorBox could not be asked.
    private(set) var debridFault: TorBoxDebrid.Failure?
    /// Set by "Search wider" and "Show everything anyway"; the settings' own otherwise.
    private(set) var safety: StreamChoices.Safety?

    @ObservationIgnored private var streams: [Int: [AddonStream]] = [:]
    @ObservationIgnored private var held = DebridHoldings(slug: .tb)
    @ObservationIgnored private var checked: Set<String> = []
    @ObservationIgnored private var request: SourcesRequest?
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var early: Task<Void, Never>?
    @ObservationIgnored private var browsing = false

    deinit { early?.cancel() }

    /// Runs until every addon has answered. `partial`: whether the list is drawn on the way there.
    func run(_ request: SourcesRequest, model: AppModel, partial: Bool) async {
        self.request = request; self.model = model; browsing = partial && !request.download
        streams = [:]; failures = []; checked = []; debridFault = nil; done = false
        held = DebridHoldings(slug: .tb)
        // Saving to this Mac goes by link or from peers only.
        let first = request.download ? nil : model.torbox
        async let library: Void = readLibrary(first)
        let choices = StreamChoices(settings: model.settings)
        let plugins = model.pluginAddons
        let search = model.client.answers(model.addons + plugins, type: request.title.type, id: request.videoId, choices: choices, plugins: plugins.isEmpty ? nil : model.pluginAnswers(request))
        asked = search.asked
        var drawn = ContinuousClock.now - .seconds(1), late: Task<Void, Never>?
        for await answer in search.answers {
            if answer.failure == nil { streams[answer.place] = answer.streams } else { withAnimation(Motion.quick) { failures.append(answer) } }
            guard partial, answer.failure == nil, !answer.streams.isEmpty else { continue }
            late?.cancel()
            if drawn.duration(to: .now) > .milliseconds(250) {
                await rank(); drawn = .now
            } else {
                late = Task { try? await Task.sleep(for: .milliseconds(250)); if !Task.isCancelled { await self.rank() } }
            }
        }
        late?.cancel()
        guard !Task.isCancelled else { return }
        await library
        // The first search after the start can be ahead of the profile's keys.
        let torbox = request.download ? nil : model.torbox
        if first == nil { await readLibrary(torbox) }
        await check(torbox)
        guard !Task.isCancelled else { return }
        await rank()
        done = true
    }

    /// Checked less strictly, or not at all, from what was found already.
    func loosen(_ to: StreamChoices.Safety) async { safety = to; await rank() }

    /// The settings that narrow the list changed.
    func rankAgain() async { await rank() }

    private func readLibrary(_ torbox: TorBoxDebrid?) async {
        guard let torbox else { return }
        do { held.libraryHashes = try await torbox.library() } catch let e as TorBoxDebrid.Failure { debridFault = e } catch {}
    }

    private func check(_ torbox: TorBoxDebrid?) async {
        guard let torbox else { return }
        let new = Set(streams.values.joined().compactMap { TorrentSource($0)?.infoHash }).subtracting(checked)
        if new.isEmpty { return }
        checked.formUnion(new)
        held.cachedHashes.formUnion(await torbox.cached(Array(new)))
    }

    private func rank() async {
        guard let model, let request else { return }
        var choices = StreamChoices(settings: model.settings)
        if let safety { choices.safety = safety }
        let all = streams.keys.sorted().flatMap { streams[$0]! }, asked = model.asked(request)
        let torrents = TorrentRules(settings: model.settings), debrids = request.download || model.torbox == nil ? [] : [held]
        let mode = model.setting("streamMode")?.string
        let now = Date(), clock = StreamClock(now: now, year: Calendar.current.component(.year, from: now), timeZone: .current)
        let choice = choices
        let next = await Task.detached(priority: .userInitiated) {
            RankedSources.found(all, for: asked, choices: choice, torrents: torrents, debrids: debrids, mode: mode, clock: clock)
        }.value
        if !Task.isCancelled { found = next; prepare() }
    }

    /// "Instant playback preparation": the first links, while the list is looked at.
    private func prepare() {
        guard browsing, let model, let request, model.flag("instantPlaybackPreparation"), let torbox = model.torbox, let account = model.browse?.tbKey else { return }
        let asked = model.asked(request)
        let first = PreparedLinks.first(found.all, episode: request.title.isMovie ? nil : EpisodeHint(season: asked.season, episode: asked.episode))
        early?.cancel()
        early = first.isEmpty ? nil : Task { await PreparedLinks.shared.prepare(first, account: account) { try await torbox.link($0.torrent, episode: $0.episode) } }
    }
}

extension AppModel {
    /// A video's sources that start by themselves, best first, once every addon has answered.
    public func sources(_ request: SourcesRequest) async -> [ScoredStream] {
        let desk = SourceDesk()
        await desk.run(request, model: self, partial: false)
        return starters(desk.found.playable)
    }

    /// Those that need nothing fetched first: a torrent TorBox lacks plays only where peers are allowed.
    func starters(_ list: [ScoredStream]) -> [ScoredStream] {
        let torrents = TorrentRules(settings: settings)
        return list.filter { !$0.parsed.playsFromPeers || torrents.allows($0.parsed) }
    }
}
