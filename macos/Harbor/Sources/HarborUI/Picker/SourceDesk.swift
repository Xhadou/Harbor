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
    func clear() { keys = [] }
    func has(_ s: AddonStream) -> Bool { !keys.isEmpty && s.sourceKey.map(keys.contains) == true }
}

/// One search for a video's sources: the addons as they answer, what the profile's services add, and the list they make.
@MainActor @Observable
final class SourceDesk {
    private(set) var found = FoundSources()
    private(set) var failures: [AddonAnswer] = []
    var asked: Int { askedIds.count }
    private var askedIds: [String] = []
    /// Those that haven't said anything yet.
    private(set) var pending: [String] = []
    /// The addon the source of last time comes from, while nothing starts because of it.
    private(set) var awaited: String?
    /// What may start by itself, best first, once it is time to.
    private(set) var order: [ScoredStream] = []
    /// `order` is in place of the source of last time, whose addon hasn't answered.
    private(set) var standsIn = false
    /// It took too long to start anything by itself: the list is the viewer's, and goes on growing.
    private(set) var gaveUp = false
    private(set) var done = false
    /// Set by "Search wider" and "Show everything anyway"; the settings' own otherwise.
    private(set) var safety: StreamChoices.Safety?

    @ObservationIgnored private var streams: [Int: [AddonStream]] = [:]
    @ObservationIgnored private var services = SourceServices()
    @ObservationIgnored private var request: SourcesRequest?
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var usesMode = true
    @ObservationIgnored private var brief: SourceBrief?
    /// What the services hold in their own lists, once they said so.
    @ObservationIgnored private var held: DebridDesk.Libraries?
    @ObservationIgnored private var look: (() -> Void)?

    /// Nothing starts by itself any more: the list as it is by now, and what still comes.
    func leaveToViewer() {
        guard !gaveUp else { return }
        withAnimation(Motion.quick) { gaveUp = true; awaited = nil }
        // Every addon has answered and only the services are waited for: what there is shows at once.
        if let look { look() } else if !done { Task { await rank() } }
    }

    /// Runs until every addon has answered. `partial`: whether the list is drawn on the way there.
    /// `balanced`: whatever the profile's safety filter is. `again`: every addon is asked anew.
    /// `auto`: something is to start by itself, so it ends as soon as the best can (`order`). `host`: a party's host's source.
    func run(_ request: SourcesRequest, model: AppModel, partial: Bool, balanced: Bool = false, again: Bool = false, auto: AutoPick? = nil,
             host: @escaping @MainActor () -> RoomSource? = { nil }) async {
        self.request = request; self.model = model
        streams = [:]; failures = []; order = []; askedIds = []; pending = []; awaited = nil; held = nil; standsIn = false
        done = false; gaveUp = false
        // Whoever saves a file picks it by eye, or wants a whole season's: nothing is held back.
        let saving = request.download || !request.season.isEmpty
        if balanced { safety = .balanced } else if saving { safety = .off }
        usesMode = !balanced && !saving
        let began = ContinuousClock.now, center = model.extras.debrids, mind = model.mind
        async let prepared = model.brief(request)
        let desk = await center.current(), brief = await prepared
        guard !Task.isCancelled else { return }
        self.brief = brief
        services = SourceServices(slugs: desk.slugs)

        let choices = StreamChoices(settings: model.settings), plugins = model.pluginAddons, all = model.addons + plugins
        let video = "\(request.title.id)|\(request.videoId)", terms = SourceShelf.Terms(brief.question, addons: all, services: desk.slugs, choices: choices)
        let own = model.asked(brief).facts?.embedded ?? []
        if again { mind.shelf.drop(video) } else if own.isEmpty, let kept = mind.shelf.get(video, terms) {
            streams = kept.streams; services = kept.services; failures = kept.failures; askedIds = kept.asked
            await finish(auto, host)
            return
        }

        let wanted = DebridLibrary.Query(model.asked(request)), libraries = Task { let l = await desk.libraries(); held = l; return l }
        defer { libraries.cancel() }
        if own.isEmpty {
            // Looked at before `answers`, which takes what was asked ahead.
            let head = auto == nil ? nil : await model.client.askedAhead(all, brief.question, model.ahead)
            let search = model.client.answers(all, brief.question, choices: choices, plugins: plugins.isEmpty ? nil : model.pluginAnswers(request), ahead: model.ahead)
            askedIds = search.asked
            withAnimation(Motion.quick) { pending = search.asked }
            if await listen(search.answers, desk: desk, began: began, head: head, partial: partial, auto: auto, host: host) { return }
        } else { streams[0] = own }
        guard !Task.isCancelled else { return }
        let mine = Task {
            let held = await libraries.value, library = desk.slugs.flatMap { DebridLibrary.streams(held.entries[$0] ?? [], for: wanted) }
            return (held, library, await desk.holdings(of: library + self.all, held))
        }
        defer { mine.cancel() }
        if let auto, !gaveUp, !desk.slugs.isEmpty {
            let (choice, list) = await candidates(await ranked(), auto, host())
            if let rest = AutoSettle().restForServices(choice, list), model.starting(list, host: host()) != nil, await mine.value(within: rest) == nil {
                if !Task.isCancelled, !gaveUp { order = list }
                return
            }
        }
        let (held, library, holdings) = await mine.value
        guard !Task.isCancelled else { return }
        services.library = library
        services.holdings = holdings
        center.note(held.troubles, of: desk)
        if own.isEmpty { mind.shelf.put(.init(streams: streams, services: services, failures: failures, asked: askedIds), for: video, terms) }
        await finish(auto, host)
    }

    private func finish(_ auto: AutoPick?, _ host: @MainActor () -> RoomSource?) async {
        await rank()
        guard !Task.isCancelled else { return }
        awaited = nil
        if let auto, !gaveUp { order = await candidates(found, auto, host()).list }
        guard !Task.isCancelled else { return }
        done = true
    }

    /// Weighed beside the main thread: thousands of sources are, with every addon that answers.
    private func candidates(_ found: FoundSources, _ auto: AutoPick, _ host: RoomSource?) async -> (choice: AutoChoice, list: [ScoredStream]) {
        guard let model, let request, let brief else { return (AutoChoice(), []) }
        let choice = model.choice(request, auto, model.asked(brief).facts, names: brief.names, host: host)
        return (choice, await Task.detached(priority: .userInitiated) {
            choice.candidates(found.playable, raw: found.unfiltered.filter { !$0.parsed.stream.opensPage })
        }.value)
    }

    private enum Event { case answer(AddonAnswer), look }

    /// The answers as they come. True: the best of them may start already, and is first in `order`.
    private func listen(_ answers: AsyncStream<AddonAnswer>, desk: DebridDesk, began: ContinuousClock.Instant, head: AnswersAhead.Head?, partial: Bool, auto: AutoPick?, host: @MainActor () -> RoomSource?) async -> Bool {
        let (events, out) = AsyncStream<Event>.makeStream()
        let feed = Task { for await a in answers { out.yield(.answer(a)) }; out.finish() }
        var drawn = ContinuousClock.now - .seconds(1), late: Task<Void, Never>?, checked: Task<Void, Never>?
        var auto = auto, answered: [String] = [], first: ContinuousClock.Instant?, looked = 0, slow = false, wake: Task<Void, Never>?, patience = began
        // What the waits count from, and the answers that were here already, which have to be in first.
        var start = began, head = head, missing = head?.ready ?? []
        func look(in seconds: Double) {
            wake?.cancel()
            wake = Task { try? await Task.sleep(for: .seconds(seconds)); if !Task.isCancelled { out.yield(.look) } }
        }
        let limit = auto.map { _ in Task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(AutoSettle.most)); out.yield(.look) } } }
        self.look = { out.yield(.look) }
        defer { feed.cancel(); late?.cancel(); checked?.cancel(); wake?.cancel(); limit?.cancel(); self.look = nil }
        // Whether one of them is waited for is known before any has answered.
        if auto?.last == true || auto?.season == true { out.yield(.look) }

        for await event in events {
            if case .answer(let answer) = event {
                answered.append(answer.id)
                missing.remove(answer.place)
                if let i = pending.firstIndex(of: answer.id) { withAnimation(Motion.quick) { _ = pending.remove(at: i) } }
                if answer.failure == nil { streams[answer.place] = answer.streams } else { withAnimation(Motion.quick) { failures.append(answer) } }
                if answer.streams.isEmpty, !(gaveUp && auto != nil) { if auto == nil || first == nil { continue } } else if first == nil { first = .now }
            }
            if gaveUp, auto != nil {
                auto = nil
                await rank(); drawn = .now
                continue
            }
            if let wish = auto {
                // The last answer: everything is weighed together then.
                guard answered.count < askedIds.count else {
                    if awaited != nil { withAnimation(Motion.quick) { awaited = nil } }
                    continue
                }
                if let had = head, missing.isEmpty {
                    head = nil
                    if had.since.duration(to: .now).seconds >= AutoSettle.late {
                        start = had.since
                        if first != nil, let at = had.first { first = max(at, had.since) }
                    }
                }
                let since = first.map { $0.duration(to: .now).seconds }
                if let since, !services.slugs.isEmpty {
                    let torrents = all.count { TorrentSource($0) != nil }
                    if since < AutoSettle.least { look(in: AutoSettle.least - since) } else if torrents != looked {
                        looked = torrents
                        checked?.cancel()
                        let ask = Task { [all, held] in await desk.holdings(of: all, held ?? .init()) }
                        // A service that takes long says it later, and holds nothing up but once.
                        if let now = await ask.value(within: slow ? 0 : 2) { services.holdings = now } else {
                            slow = true
                            checked = Task { let h = await ask.value; if !Task.isCancelled { services.holdings = h; out.yield(.look) } }
                        }
                        if Task.isCancelled { return false }
                    }
                }
                let now = await ranked(), (choice, list) = await candidates(now, wish, host()), settle = AutoSettle()
                if Task.isCancelled { return false }
                if gaveUp { out.yield(.look); continue }
                let at = AutoSettle.Now(sinceStart: start.duration(to: .now).seconds, sinceFirst: first.map { $0.duration(to: .now).seconds }, asked: askedIds, answered: answered, resumes: wish.last)
                let (go, again) = settle.ready(at, choice, list)
                if go, model?.starting(list, host: host()) != nil {
                    order = list
                    standsIn = settle.lacksLast(at, choice, list)
                    return true
                }
                let waits = settle.awaitsLast(at, choice, list)
                if waits { patience = .now }
                let name = waits ? choice.last?.addonId.flatMap { id in model?.addon(like: id)?.name } : nil
                if name != awaited { withAnimation(Motion.quick) { awaited = name } }
                if patience.duration(to: .now) >= .seconds(AutoSettle.most) {
                    auto = nil
                    let read = await Self.read(now)
                    if Task.isCancelled { return false }
                    found = read
                    withAnimation(Motion.quick) { gaveUp = true }
                } else if let again { look(in: again) }
            } else if partial || gaveUp {
                if drawn.duration(to: .now) > .milliseconds(250) {
                    late?.cancel()
                    await rank(); drawn = .now
                } else {
                    late?.cancel()
                    late = Task { try? await Task.sleep(for: .milliseconds(250)); if !Task.isCancelled { await self.rank() } }
                }
            }
        }
        return false
    }

    /// Checked less strictly, or not at all, from what was found already.
    func loosen(_ to: StreamChoices.Safety) async { safety = to; await rank() }

    /// The settings that narrow the list changed.
    func rankAgain() async { await rank() }

    private var all: [AddonStream] { streams.keys.sorted().flatMap { streams[$0]! } }

    /// Its rows' texts are read beside the main thread, like the ranking: thousands of them take several frames.
    private static func read(_ found: FoundSources) async -> FoundSources {
        await Task.detached(priority: .userInitiated) { found.read() }.value
    }

    private func rank() async {
        let next = await Self.read(ranked())
        if !Task.isCancelled { found = next }
    }

    private func ranked() async -> FoundSources {
        guard let model, let request else { return found }
        var choices = StreamChoices(settings: model.settings)
        if let safety { choices.safety = safety }
        let all = all, asked = brief.map(model.asked) ?? model.asked(request), services = services, torrents = TorrentRules(settings: model.settings)
        let mode = usesMode ? model.setting("streamMode")?.string : nil
        let now = Date(), clock = StreamClock(now: now, year: Calendar.current.component(.year, from: now), timeZone: .current)
        let choice = choices
        return await Task.detached(priority: .userInitiated) {
            RankedSources.found(all, for: asked, choices: choice, torrents: torrents, services: services, mode: mode, clock: clock)
        }.value
    }
}

private extension Task where Failure == Never {
    /// Nil once it takes longer than that; it goes on all the same.
    func value(within seconds: Double) async -> Success? {
        let (first, out) = AsyncStream<Success?>.makeStream()
        let work = Task<Void, Never> { out.yield(await value); out.finish() }
        let limit = Task<Void, Never> { try? await Task<Never, Never>.sleep(for: .seconds(seconds)); out.yield(nil); out.finish() }
        defer { work.cancel(); limit.cancel() }
        for await v in first { return v }
        return nil
    }
}

private extension Duration {
    var seconds: Double { Double(components.seconds) + Double(components.attoseconds) / 1e18 }
}

extension AppModel {
    /// The addon as installed, by its own id or by one it goes by.
    func addon(like id: String) -> Addon? {
        let all = addons + pluginAddons
        return all.first { $0.id == id } ?? all.first { PlayedSource.identity($0.id) == PlayedSource.identity(id) }
    }

    /// Asks the addons for what Play would start while it is still being looked at, where the profile wants Play
    /// to be quick (stream-prefetch.tsx).
    func lookAhead(_ r: SourcesRequest) {
        guard flag("instantPlay") || flag("instantPlaybackPreparation"), playback == nil, !extras.party.joined,
              playsFirst != .local || extras.downloads.saved(title: r.title.id, video: r.videoId) == nil else { return }
        let plugins = flag("pluginsBackground") ? pluginAddons : [], all = addons + plugins, choices = StreamChoices(settings: settings)
        let theirs = plugins.isEmpty ? nil : pluginAnswers(r)
        Task { [client, ahead] in
            let b = await brief(r)
            guard asked(b).facts?.embedded.isEmpty != false else { return }
            await client.askAhead(all, b.question, choices: choices, plugins: theirs, ahead)
        }
    }

    /// The same for a video that will play for certain.
    func askNow(_ r: SourcesRequest) async {
        let plugins = pluginAddons, b = await brief(r)
        guard asked(b).facts?.embedded.isEmpty != false else { return }
        await client.askAhead(addons + plugins, b.question, choices: StreamChoices(settings: settings), plugins: plugins.isEmpty ? nil : pluginAnswers(r), ahead)
    }

    /// A video's sources, best first, once every addon has answered. `pages`: with those that only open in a
    /// browser. `balanced`: whatever the profile's safety filter is.
    public func sources(_ request: SourcesRequest, pages: Bool = false, balanced: Bool = false, again: Bool = false) async -> [ScoredStream] {
        let desk = SourceDesk()
        await desk.run(request, model: self, partial: false, balanced: balanced, again: again)
        return pages ? desk.found.all : desk.found.playable
    }
}
