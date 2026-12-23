import HarborKit
import SwiftUI

extension AppModel {
    /// The services the profile has a key for.
    var pickDebrids: [PickDebrid] { extras.debrids.desk.services.map { PickDebrid(slug: $0.slug, name: $0.name, queues: $0.queues) } }

    /// What has failed to play since the app was opened, by source: marked in the list, and not picked again.
    var failedSources: FailedSources { .shared }

    /// What started by itself and turned out dead or a placeholder, for hours after and across launches.
    var deadSources: DeadSources { DeadSources(store) }
}

@MainActor @Observable
final class FailedSources {
    static let shared = FailedSources()
    private(set) var keys: Set<String> = []
    func add(_ s: AddonStream?) { if let key = s?.sourceKey { keys.insert(key) } }
    func remove(_ s: AddonStream) { if let key = s.sourceKey { keys.remove(key) } }
    func has(_ s: AddonStream) -> Bool { !keys.isEmpty && s.sourceKey.map(keys.contains) == true }
}

/// One search for a video's sources: the addons as they answer, what the profile's services add, and the list they make.
@MainActor @Observable
final class SourceDesk {
    private(set) var found = FoundSources()
    private(set) var failures: [AddonAnswer] = []
    private(set) var asked = 0
    private(set) var done = false
    /// Set by "Search wider" and "Show everything anyway"; the settings' own otherwise.
    private(set) var safety: StreamChoices.Safety?

    @ObservationIgnored private var streams: [Int: [AddonStream]] = [:]
    @ObservationIgnored private var services = SourceServices()
    @ObservationIgnored private var request: SourcesRequest?
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var usesMode = true

    /// Runs until every addon has answered. `partial`: whether the list is drawn on the way there.
    /// `balanced`: whatever the profile's safety filter is.
    func run(_ request: SourcesRequest, model: AppModel, partial: Bool, balanced: Bool = false) async {
        self.request = request; self.model = model
        streams = [:]; failures = []; done = false
        // Whoever saves a file picks it by eye, or wants a whole season's: nothing is held back.
        let saving = request.download || !request.season.isEmpty
        if balanced { safety = .balanced } else if saving { safety = .off }
        usesMode = !balanced && !saving
        let center = model.extras.debrids, desk = await center.current()
        services = SourceServices(slugs: desk.slugs)
        let wanted = DebridLibrary.Query(model.asked(request))
        async let libraries = desk.libraries()
        let choices = StreamChoices(settings: model.settings), plugins = model.pluginAddons
        let search = model.client.answers(model.addons + plugins, type: request.title.type, id: request.videoId, choices: choices, plugins: plugins.isEmpty ? nil : model.pluginAnswers(request), ahead: model.ahead)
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
        let held = await libraries
        services.library = desk.slugs.flatMap { DebridLibrary.streams(held.entries[$0] ?? [], for: wanted) }
        services.holdings = await desk.holdings(of: services.library + all, held)
        center.note(held.troubles, of: desk)
        guard !Task.isCancelled else { return }
        await rank()
        done = true
    }

    /// Checked less strictly, or not at all, from what was found already.
    func loosen(_ to: StreamChoices.Safety) async { safety = to; await rank() }

    /// The settings that narrow the list changed.
    func rankAgain() async { await rank() }

    private var all: [AddonStream] { streams.keys.sorted().flatMap { streams[$0]! } }

    private func rank() async {
        guard let model, let request else { return }
        var choices = StreamChoices(settings: model.settings)
        if let safety { choices.safety = safety }
        let all = all, asked = model.asked(request), services = services, torrents = TorrentRules(settings: model.settings)
        let mode = usesMode ? model.setting("streamMode")?.string : nil
        let now = Date(), clock = StreamClock(now: now, year: Calendar.current.component(.year, from: now), timeZone: .current)
        let choice = choices
        let next = await Task.detached(priority: .userInitiated) {
            RankedSources.found(all, for: asked, choices: choice, torrents: torrents, services: services, mode: mode, clock: clock)
        }.value
        if !Task.isCancelled { found = next }
    }
}

extension AppModel {
    /// Asks the addons for what Play would start while it is still being looked at, where the profile wants Play
    /// to be quick (stream-prefetch.tsx).
    func lookAhead(_ r: SourcesRequest) {
        guard flag("instantPlay") || flag("instantPlaybackPreparation"), playback == nil, !extras.party.joined,
              playsFirst != .local || extras.downloads.saved(title: r.title.id, video: r.videoId) == nil else { return }
        let plugins = flag("pluginsBackground") ? pluginAddons : [], all = addons + plugins, choices = StreamChoices(settings: settings)
        let theirs = plugins.isEmpty ? nil : pluginAnswers(r)
        Task { [client, ahead] in await client.askAhead(all, type: r.title.type, id: r.videoId, choices: choices, plugins: theirs, ahead) }
    }

    /// A video's sources, best first, once every addon has answered. `pages`: with those that only open in a
    /// browser. `balanced`: whatever the profile's safety filter is.
    public func sources(_ request: SourcesRequest, pages: Bool = false, balanced: Bool = false) async -> [ScoredStream] {
        let desk = SourceDesk()
        await desk.run(request, model: self, partial: false, balanced: balanced)
        return pages ? desk.found.all : desk.found.playable
    }
}
