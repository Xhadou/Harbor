import AppKit
import HarborKit
import Observation
import SwiftUI

/// Whether an event is shown as the event it is, or as two sides against each other (hub-event-page.tsx, match-detail-view.tsx).
enum EventKind {
    case match, event

    init(_ g: SportsGame, around: [SportsGame]) {
        let group = SportsData.current.group(ofTag: g.league)
        let arena = group == "esports" && ["opendota", "esports-arena"].contains(g.source)
        self = arena || around.isEmpty && g.source != "thesportsdb-hub" && g.source != "opendota" && !["motorsport", "golf"].contains(group) && g.hasTwoSides ? .match : .event
    }
}

/// What one event's page knows, and asks again while it is on.
@MainActor
@Observable
final class EventDesk {
    @ObservationIgnored let sports: SportsModel
    @ObservationIgnored let league: SportsLeague?
    let around: [SportsGame]
    let kind: EventKind
    private(set) var game: SportsGame
    private(set) var detail: MatchDetail?
    /// The first answer is still awaited.
    private(set) var asking = false
    private(set) var failed = false
    private(set) var table: SportsStandings?
    private(set) var before: HeadToHead?
    private(set) var odds: [MarketOdds]?
    private(set) var oddsAt: Int?
    private(set) var askingOdds = false
    private(set) var info: CompetitionInfo?
    private(set) var published: PublishedEvent?
    private(set) var fights: [String: FightInfo] = [:]
    private(set) var art = SportsArt.Art()
    /// An esports match as its own source has it, and what it tells of its maps and players.
    private(set) var match: Esports.Match?
    private(set) var squads: EsportsDetail?

    init(_ sports: SportsModel, _ game: SportsGame, around: [SportsGame]) {
        self.sports = sports; self.around = around; self.game = game
        kind = EventKind(game, around: around)
        league = sports.data.league(tag: game.league)
        if kind == .event, let league, league.isDb || ["motorsport", "golf"].contains(league.group) { info = CompetitionInfo(game, league) }
    }

    var group: String { sports.data.group(ofTag: game.league) }
    var isArena: Bool { kind == .match && group == "esports" }
    var isIndividual: Bool { SportsPeople.individual.contains(group) }
    /// What the page calls it.
    var title: String { kind == .event ? (game.context?.name).flatMap { $0.isEmpty ? nil : $0 } ?? SportsWords.title(game) : "\(game.home.name) \(tr("vs")) \(game.away.name)" }

    private var animation: Animation { Motion.pick(Motion.open, reduce: sports.app.reduceMotion) }

    /// Until the page goes: again every half minute while it is live.
    func run() async {
        async let picture: Void = findArt()
        async let extra: Void = once()
        await ask(first: true)
        _ = await (picture, extra)
        while !Task.isCancelled {
            let soon = game.state == .pre && game.startMs - nowMs() < 900_000
            guard (try? await Task.sleep(for: .seconds(game.state == .live || soon ? 30 : 300))) != nil else { return }
            guard NSApp.occlusionState.contains(.visible), game.state != .post || failed else { continue }
            await ask()
        }
    }

    private func findArt() async {
        let a = await sports.art.art(game)
        withAnimation(animation) { art = a }
    }

    func ask(first: Bool = false) async {
        if first || failed { withAnimation(Motion.quick) { asking = true } }
        // The day's board may know more by now.
        if let now = sports.shown.all.first(where: { $0.id == game.id }), detail == nil { game = now }
        var ok = true
        if isArena {
            let m = await sports.own.esports.match(game)
            guard !Task.isCancelled else { return }
            if let m { withAnimation(animation) { match = m; take(m.game) } }
            let d = if let m { await sports.own.esports.detail(m) } else { EsportsDetail?.none }
            guard !Task.isCancelled else { return }
            if let d { withAnimation(animation) { squads = d } }
        } else if kind == .match, league?.isDb != true, game.source != "official-boxing", game.source != "official-one" {
            let d = await sports.feed.detail(game)
            guard !Task.isCancelled else { return }
            ok = d != nil
            if let d { withAnimation(animation) { detail = d; take(d.game) } }
        } else if game.source == "thesportsdb-hub", let league {
            do {
                let e = try await sports.guides.event(game, league, force: !first)
                guard !Task.isCancelled else { return }
                if let e { withAnimation(animation) { published = e; take(e.game) } }
            } catch { ok = false }
        } else if kind == .event, let league, !["combat", "boxing", "esports"].contains(group) {
            let i = await sports.guides.competition(game, league, force: !first)
            guard !Task.isCancelled else { return }
            ok = i != nil
            if let i { withAnimation(animation) { info = i } }
        }
        withAnimation(Motion.quick) { failed = !ok; asking = false }
    }

    /// A summary leaves out what the schedule told.
    private func take(_ g: SportsGame) {
        var g = g
        g.savedAt = nil
        g.context = g.context ?? game.context
        g.source = g.source ?? game.source
        g.broadcasts = g.broadcasts ?? game.broadcasts
        g.artwork = g.artwork ?? game.artwork; g.poster = g.poster ?? game.poster; g.field = g.field ?? game.field
        g.dateOnly = g.dateOnly ?? game.dateOnly
        if g.startMs == 0 { g.startMs = game.startMs }
        for side in [\SportsGame.home, \.away] {
            if g[keyPath: side].logo.isEmpty { g[keyPath: side].logo = game[keyPath: side].logo }
            if g[keyPath: side].name.isEmpty { g[keyPath: side].name = game[keyPath: side].name }
            if g[keyPath: side].abbr.isEmpty { g[keyPath: side].abbr = game[keyPath: side].abbr }
            g[keyPath: side].record = g[keyPath: side].record ?? game[keyPath: side].record
            g[keyPath: side].athleteId = g[keyPath: side].athleteId ?? game[keyPath: side].athleteId
            g[keyPath: side].athleteSource = g[keyPath: side].athleteSource ?? game[keyPath: side].athleteSource
            g[keyPath: side].athleteImage = g[keyPath: side].athleteImage ?? game[keyPath: side].athleteImage
        }
        game = g
    }

    private func once() async {
        if kind == .match, !isIndividual, game.source == nil || game.source == "espn" {
            async let t = sports.feed.standings(game.league), h = sports.feed.headToHead(game.league, game.home.id, game.away.id)
            let (table, before) = await (t, h)
            guard !Task.isCancelled else { return }
            withAnimation(animation) { self.table = table; self.before = before.flatMap { $0.played > 0 ? $0 : nil } }
        }
        if kind == .event, group == "combat", !around.isEmpty {
            let f = await sports.feed.fights(around)
            guard !Task.isCancelled else { return }
            withAnimation(animation) { fights = f }
        }
    }

    // MARK: What a market makes of it

    var offersOdds: Bool { sports.app.setting("sportsShowOdds")?.bool == true && game.hasTwoSides && game.state != .post }

    func askOdds() {
        withAnimation(Motion.quick) { askingOdds = true }
        Task {
            let o = await sports.feed.odds(game)
            withAnimation(animation) { odds = o; oddsAt = nowMs(); askingOdds = false }
        }
    }
    func hideOdds() { withAnimation(animation) { odds = nil; oddsAt = nil } }

    // MARK: Whom a name leads to

    func athlete(_ p: MatchPlayer) -> SportsAthlete? {
        p.id.isEmpty && p.name.isEmpty ? nil : SportsAthlete(athleteId: p.id, name: p.name, source: p.source ?? (league?.isDb == true ? "thesportsdb" : "espn"), image: p.image)
    }
    func athlete(_ s: SportsSide) -> SportsAthlete? {
        guard ["combat", "tennis", "boxing"].contains(group), !s.name.isEmpty, s.members == nil else { return nil }
        return SportsAthlete(athleteId: s.athleteId ?? (group == "boxing" ? "" : s.id), name: s.name, source: s.athleteSource ?? "espn", image: s.athleteImage ?? (s.logo.isEmpty ? nil : s.logo))
    }
    func open(_ p: MatchPlayer) { if let a = athlete(p) { sports.open(a, league: game.league) } }
}

/// The viewer's channels as Sports sees them: every playlist's, read once and kept while they stay as they are.
@MainActor
final class SportsTuner {
    private unowned let app: AppModel
    private var held: (key: String, channels: SportsChannels)?

    init(_ app: AppModel) { self.app = app }

    /// Playlists that can be played from.
    var sources: [PlaylistSource] { app.extras.live?.channelSources ?? [] }

    func channels() async -> SportsChannels {
        guard let live = app.extras.live else { return SportsChannels() }
        if !live.known { await live.readSources() }
        var lists: [LivePlaylist] = []
        for s in live.channelSources {
            if let p = live.playlist, p.id == s.id { lists.append(p); continue }
            if let p = await live.library.kept(s), await live.library.isFresh(p) { lists.append(p); continue }
            if let (p, _) = try? await live.library.fetch(s, container: live.container) { lists.append(p) } else if let p = await live.library.kept(s) { lists.append(p) }
        }
        let key = lists.map { "\($0.id):\($0.fetchedAt):\($0.channels.count)" }.joined(separator: "|")
        if let held, held.key == key { return held.channels }
        let made = await Self.prepared(lists.flatMap(\.channels))
        held = (key, made)
        return made
    }
    @concurrent private nonisolated static func prepared(_ all: [LiveChannel]) async -> SportsChannels { SportsChannels(all) }

    /// The guide is the one Live TV has already; none is fetched for an event.
    func matches(_ g: SportsGame, _ channels: SportsChannels, attached: Set<String>) async -> [ChannelMatch] {
        await Self.matched(g, channels, attached, app.extras.live?.guide)
    }
    @concurrent private nonisolated static func matched(_ g: SportsGame, _ c: SportsChannels, _ attached: Set<String>, _ guide: GuideMatch?) async -> [ChannelMatch] {
        guard let guide else { return c.matches(g, attached: attached) }
        let byId = Dictionary(c.channels.map { ($0.channel.id, $0.channel) }) { a, _ in a }
        let from = g.startMs - 6 * 3_600_000, to = g.startMs + 3_600_000
        return c.matches(g, attached: attached) { id in
            guard let ch = byId[id] else { return [] }
            return guide.slots(ch).filter { $0.endMs > from && $0.startMs < to }.map { guide.guide.programme($0) }
        }
    }
}
