import AppKit
import HarborKit
import Observation
import SwiftUI

/// A page of Sports laid over the place.
public enum SportsScreen: Hashable, Sendable {
    /// `around`: the other bouts or races of the same event, as the schedule had them.
    case event(SportsGame, around: [SportsGame])
    case league(SportsLeague)
    case team(SportsTeam)
    case athlete(SportsAthlete, league: String)
    case cup(Esports.Cup)
}

/// Sports as one profile has it (views/sports.tsx): what it follows, the schedules, and what the
/// first page makes of them. What goes over all games happens off the main thread.
@MainActor
@Observable
final class SportsModel {
    enum Tab: String, CaseIterable { case home, live, schedule, explore, hot }

    @ObservationIgnored unowned let app: AppModel
    @ObservationIgnored let profile: Profile
    @ObservationIgnored let data = SportsData.current
    @ObservationIgnored let days = SportsDays()
    @ObservationIgnored let feed: SportsFeed
    @ObservationIgnored let schedule: SportsSchedule
    @ObservationIgnored let teams: SportsTeams
    @ObservationIgnored let art: SportsArt
    @ObservationIgnored let stores: SportsStores
    @ObservationIgnored let guides: SportsGuides
    @ObservationIgnored let clubs: TeamProfiles
    @ObservationIgnored let own: OwnSources
    @ObservationIgnored let people: AthleteProfiles
    @ObservationIgnored let addons: SportsAddonSearch
    @ObservationIgnored let tennis: TennisCups
    @ObservationIgnored let tube: SportsTube
    @ObservationIgnored let wiki: CupWiki
    @ObservationIgnored private(set) lazy var tuner = SportsTuner(app)

    private(set) var favourites: SportsFavourites
    private(set) var sources: SportsSources
    private(set) var reminders: [SportsReminder]
    /// The viewer's own key for API-Sports.
    private(set) var account: SportsAccount?

    // MARK: Where the page is

    private(set) var tab = Tab.home
    /// A sport's key, or "all".
    private(set) var group = "all"
    /// A sport looked at from Explore without being followed.
    private(set) var browsing = false
    private(set) var league = ""
    private(set) var day: String
    private(set) var today: String
    /// The setup is open.
    var personalizing = false
    /// A calendar is open over the page; the page takes the keys back once it has closed.
    var choosesDay = false

    private(set) var board = SportsSnapshot()
    private(set) var upcoming = SportsSnapshot()
    private(set) var hot = SportsSnapshot()
    private(set) var shown = Shown()
    /// The esports titles' own schedules, and the row of them on the first page.
    private(set) var esports: [Esports.Feed] = []
    private(set) var askingEsports = false
    private(set) var rail: [SportsGame] = []
    private(set) var cups: [Esports.Cup] = []
    /// CS2's ranking and the records of Dota 2's teams, asked for where teams are looked at.
    private(set) var rankings: Esports.Rankings?
    private(set) var rated: [Esports.RatedTeam] = []
    private(set) var askingTeams: Set<Esports.Title> = []
    private(set) var teamsFailed: Set<Esports.Title> = []
    @ObservationIgnored private var esportsRun: Task<Void, Never>?
    private(set) var now = nowMs()

    /// What the page draws.
    struct Shown: Sendable, Equatable {
        var heroes: [SportsGame] = []
        var live: [SportsGame] = []
        var liveNow: [SportsGame] = []
        var following: [SportsGame] = []
        var coming: [SportsGame] = []
        var fights: [SportsGame] = []
        var hot: [SportsPicks.Hot] = []
        var pitch: SportsGame?
        var all: [SportsGame] = []
        var schedule = Schedule()
        /// Days of the strip on which something is live.
        var liveDays: Set<String> = []
        var nothing = true
    }
    /// The day's games by sport and league, live ones first.
    struct Schedule: Sendable, Equatable {
        struct League: Sendable, Equatable, Identifiable { var id: String; var evenings: [[SportsGame]]; var live: Int }
        var games: [SportsGame] = []
        var groups: [(key: String, count: Int)] = []
        var total = 0
        static func == (a: Schedule, b: Schedule) -> Bool { a.games == b.games }
    }

    @ObservationIgnored private var asking: [String: (task: Task<Void, Never>, every: Task<Void, Never>)] = [:]
    @ObservationIgnored private var viewers = 0
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var ticking: Task<Void, Never>?

    init(app: AppModel, profile: Profile) {
        self.app = app; self.profile = profile
        let folder = AppPaths.caches.appending(path: "sports")
        let feed = SportsFeed(SportsHTTP(app.outside), days: days)
        self.feed = feed
        schedule = SportsSchedule(feed, folder: folder)
        teams = SportsTeams(feed, folder: folder)
        art = SportsArt(feed, folder: folder)
        stores = SportsStores(app.store, profile: profile.syncId)
        guides = SportsGuides(feed); own = OwnSources(feed); clubs = TeamProfiles(feed, own: own); people = AthleteProfiles(feed, own: own)
        addons = SportsAddonSearch(feed.http); tennis = TennisCups(feed); tube = SportsTube(feed); wiki = CupWiki(app.outside, folder: folder.appending(path: "cups"))
        favourites = stores.favourites()
        sources = SportsSources(app.secrets)
        reminders = stores.reminders()
        today = days.today; day = days.today
        aheadLeague = app.store.string(Self.aheadKey).flatMap { data.league($0) == nil ? nil : $0 }
        Task { await readKey() }
    }

    func readKey() async {
        let key = await app.trackers.sportsKey(profile.syncId)
        account = key.isEmpty ? nil : SportsAccount(key: key)
        await schedule.use(account)
    }

    // MARK: Which leagues

    private var saved: [String] { (app.setting("sportsLeagues")?.array ?? []).compactMap(\.string) }
    var selected: [String] { SportsPicks.leagues(data.leagues, saved: saved, personalized: favourites.personalized, defaults: data.defaults) }
    var isNew: Bool { !favourites.personalized && saved.isEmpty }
    var scope: SportsPicks.Scope { SportsPicks.scope(data.leagues, selected: selected, group: group, browsing: browsing, league: league) }
    /// The sports in the row of filters.
    var sports: [SportsGroup] { let s = scope; return data.groups.filter { s.groups.contains($0.key) || (browsing && $0.key == s.group) } }

    func show(_ t: Tab) {
        guard t != tab else { return }
        tab = t
        if t == .home || t == .live { group = "all"; league = ""; browsing = false }
        ask()
    }
    func pick(sport: String) {
        browsing = browsing && sport == group && !scope.groups.contains(sport)
        group = sport; league = ""
        ask()
    }
    /// From Explore: its schedule, followed or not.
    func browse(_ sport: String) { browsing = true; group = sport; league = ""; tab = .home; ask() }
    func pick(league key: String) { league = key; ask() }
    func pick(day d: String) { guard d != day else { return }; day = d; ask() }

    // MARK: Asking

    func appear() {
        viewers += 1
        guard viewers == 1 else { return }
        reminders = stores.reminders()
        ask()
        ticking = Task { [weak self] in
            while (try? await Task.sleep(for: .seconds(30))) != nil {
                guard let self else { return }
                now = nowMs()
                let d = days.today
                if d != today { if day == today { day = d }; today = d; ask() }
            }
        }
    }

    func disappear() {
        viewers -= 1
        guard viewers == 0 else { return }
        ticking?.cancel()
        for a in asking.values { a.task.cancel(); a.every.cancel() }
        asking = [:]
        esportsRun?.cancel(); esportsRun = nil
    }

    func refresh() { ask(again: true) }

    private var boardKeys: [String] {
        if tab == .live { let range = days.liveRange(today); return data.liveLeagues.map { "\($0)@\(range)@live" } }
        guard tab == .home || tab == .schedule else { return [] }
        return boards(scope, day)
    }
    private func boards(_ s: SportsPicks.Scope, _ day: String) -> [String] {
        guard s.group != "esports" else { return [] }
        let football = s.keys.filter { data.league($0)?.group == "soccer" }
        // One board answers for football; a cup or league from the other source has its own.
        let own = s.league.isEmpty && !football.isEmpty ? ["SOCCER_ALL"] + s.keys.filter { k in data.league(k).map { $0.group != "soccer" || $0.isDb } ?? false } : s.keys
        return own.map { "\($0)@\(day)@day" }
    }
    private var upcomingKeys: [String] {
        guard tab == .home || tab == .schedule else { return [] }
        let s = scope
        return s.group == "esports" ? [] : (browsing ? Array(s.keys.prefix(16)) : s.keys).map { "\($0)@\(today)@upcoming" }
    }
    private var hotKeys: [String] {
        guard tab == .hot else { return [] }
        var seen = Set<String>()
        return (data.hotLeagues + favourites.teams.map(\.leagueKey)).filter { data.league($0) != nil && seen.insert($0).inserted }.prefix(24).map { "\($0)@\(today)@upcoming" }
    }

    func ask(again: Bool = false) {
        guard viewers > 0 else { return }
        run("board", boardKeys, every: 60, again) { [weak self] in self?.board = $0 }
        run("upcoming", upcomingKeys, every: 900, again) { [weak self] in self?.upcoming = $0 }
        run("hot", hotKeys, every: 900, again) { [weak self] in self?.hot = $0 }
        askEsports(again)
    }

    private var esportsLeagues: [String] { selected.filter { data.league($0)?.group == "esports" } }
    /// The titles followed, or every one of them where esports is only looked at.
    var esportsTitles: [Esports.Title] { group == "esports" && (browsing || esportsLeagues.isEmpty) ? Esports.Title.allCases : Esports.titles(esportsLeagues) }

    private func askEsports(_ again: Bool) {
        esportsRun?.cancel(); esportsRun = nil
        // A followed team is shown whether or not its title is.
        let own = group == "all" ? favourites.teams.compactMap(\.title) : []
        let titles = Esports.Title.allCases.filter((esportsTitles + own).contains)
        guard !titles.isEmpty, tab == .live || (["all", "esports"].contains(group) && (tab == .home || tab == .schedule)) else { return }
        let source = self.own.esports, leagues = group == "esports" && browsing ? nil : esportsLeagues
        esportsRun = Task { [weak self] in
            var force = again
            while !Task.isCancelled {
                self?.askingEsports = true
                let fresh = force
                await withTaskGroup(of: Esports.Feed.self) { g in
                    for t in titles { g.addTask { await source.feed(t, force: fresh) } }
                    // Each title is shown as it comes: one that is slow holds up no other.
                    for await f in g { guard !Task.isCancelled else { return }; self?.take(f, leagues) }
                }
                guard !Task.isCancelled else { return }
                self?.askingEsports = false
                force = false
                repeat { guard (try? await Task.sleep(for: .seconds(90))) != nil else { return } } while !NSApp.occlusionState.contains(.visible)
            }
        }
    }
    private func take(_ f: Esports.Feed, _ leagues: [String]?) {
        let next = esports.filter { $0.title != f.title } + [f]
        withAnimation(Motion.pick(Motion.quick, reduce: app.reduceMotion)) {
            esports = next
            rail = Esports.rail(next, leagues: leagues, now: nowMs()).map(\.game)
        }
        derive()
        Task {
            let made = await Esports.cups(next, now: nowMs())
            guard next == esports, made != cups else { return }
            withAnimation(Motion.pick(Motion.quick, reduce: app.reduceMotion)) { cups = made }
        }
    }

    func askTeams(_ titles: [Esports.Title], force: Bool = false) async {
        let source = own.esports, titles = titles.filter { [.cs2, .dota2].contains($0) }
        askingTeams.formUnion(titles); teamsFailed.subtract(titles)
        await withTaskGroup(of: (Esports.Title, Esports.Rankings?, [Esports.RatedTeam]?).self) { g in
            for t in titles { g.addTask { t == .cs2 ? (t, await source.rankings(force: force), nil) : (t, nil, await source.rated(force: force)) } }
            for await (t, r, d) in g where !Task.isCancelled {
                withAnimation(Motion.pick(Motion.quick, reduce: app.reduceMotion)) {
                    if let r { rankings = r }
                    if let d { rated = d }
                    if r == nil, d == nil { teamsFailed.insert(t) }
                    askingTeams.remove(t)
                }
            }
        }
        askingTeams.subtract(titles)
    }

    private func run(_ name: String, _ keys: [String], every: Int, _ again: Bool, _ take: @escaping @MainActor (SportsSnapshot) -> Void) {
        asking[name]?.task.cancel(); asking[name]?.every.cancel()
        asking[name] = nil
        guard !keys.isEmpty else { take(SportsSnapshot()); return derive() }
        let schedule = schedule, age = again ? 0 : every == 60 ? 15_000 : 900_000
        func once(_ age: Int) -> Task<Void, Never> {
            Task { [weak self] in
                for await s in schedule.load(keys, maxAge: age) {
                    guard !Task.isCancelled else { return }
                    take(s)
                    self?.derive()
                }
            }
        }
        let task = once(age)
        asking[name] = (task, Task { [weak self] in
            while (try? await Task.sleep(for: .seconds(every))) != nil {
                guard let self, NSApp.occlusionState.contains(.visible) else { continue }
                asking[name]?.task.cancel()
                asking[name]?.task = once(every == 60 ? 15_000 : 900_000)
            }
        })
    }

    var busy: Bool { board.pending + upcoming.pending + hot.pending > 0 }
    var stale: Bool { board.stale || upcoming.stale }
    var failures: [String] {
        var seen = Set<String>()
        return (board.failed + upcoming.failed).map { $0.split(separator: "@").first.map(String.init) ?? $0 }.map { $0 == "SOCCER_ALL" ? tr("Soccer") : data.league($0).map(SportsWords.name) ?? $0 }.filter { seen.insert($0).inserted }
    }

    // MARK: What the page draws

    func derive() {
        turn += 1
        let mine = turn, s = scope, data = data, days = days, selected = selected, tab = tab, board = board, upcoming = upcoming, hot = hot, fav = favourites, esports = esports
        Task {
            let made = await Self.made(board, upcoming, hot, s, tab, selected, fav, esports, data, days)
            guard mine == turn else { return }
            if made != shown { withAnimation(Motion.pick(Motion.quick, reduce: app.reduceMotion)) { shown = made } }
            follow(made.all)
        }
    }

    @concurrent private nonisolated static func made(_ b: SportsSnapshot, _ u: SportsSnapshot, _ h: SportsSnapshot, _ s: SportsPicks.Scope, _ tab: Tab, _ selected: [String],
                                                     _ fav: SportsFavourites, _ esports: [Esports.Feed], _ data: SportsData, _ days: SportsDays) async -> Shown {
        var out = Shown()
        let now = days.now()
        let board = tab == .live ? b.games : SportsPicks.games(b.games, of: s.keys, in: data.leagues)
        let later = SportsPicks.games(u.games, of: s.keys, in: data.leagues)
        out.all = SportsBoard.merged(later, board, days)
        out.live = board.filter { $0.state == .live }
        out.liveNow = board.filter(\.isLive)
        let next = SportsBoard.cards(out.all.filter { $0.state == .pre && $0.startMs >= now })
        let tags = Set(selected.compactMap { data.league($0)?.tag })
        let group = { (g: SportsGame) in data.group(ofTag: g.league) }
        let within = s.group == "all" ? out.all : out.all.filter { group($0) == s.group }
        out.following = within.filter { $0.state != .post && fav.follows($0) }
        if ["all", "esports"].contains(s.group) { out.following = Esports.followed(esports, fav.teams, beside: out.following, now: now) }
        out.fights = next.filter { ["combat", "boxing"].contains(group($0)) }
        let coming = next.filter { s.group == "all" ? tags.contains($0.league) : group($0) == s.group }
        out.heroes = SportsPicks.featured(live: out.live, upcoming: s.group == "all" ? next : coming)
        out.coming = SportsPicks.varied(coming)
        out.pitch = board.first { $0.state == .live && group($0) == "soccer" } ?? board.first { $0.state == .pre && group($0) == "soccer" }
        out.liveDays = Set(out.live.map { days.stamp($0.startMs) })
        out.nothing = within.isEmpty
        out.schedule = Schedule(tab == .live ? out.liveNow : board, data)
        if tab == .hot { out.hot = SportsPicks.hot(SportsBoard.merged(h.games, [], days), days, data) { fav.follows($0) } }
        return out
    }

    // MARK: On Live TV's first page

    /// What is live or next in the leagues chosen, or in the one picked there; nil until something is known (sports-marquee.tsx).
    private(set) var ahead: [SportsGame]?
    private(set) var aheadLeague: String?
    private static let aheadKey = "harbor.sports.league"
    var aheadLeagues: [SportsLeague] { selected.compactMap { data.league($0) }.filter { $0.group != "esports" } }

    func pick(ahead key: String?) {
        guard key != aheadLeague else { return }
        withAnimation(Motion.pick(Motion.quick, reduce: app.reduceMotion)) { aheadLeague = key; ahead = nil }
        app.store.set(key ?? "all", for: Self.aheadKey)
    }

    /// Goes on while that page is looked at.
    func watchAhead() async {
        let scope = SportsPicks.scope(data.leagues, selected: selected, group: "all", browsing: false, league: aheadLeague ?? "")
        var today = SportsSnapshot(), later = SportsSnapshot()
        func show() async {
            let made = await Self.ahead(today.games, later.games, scope.keys, data, days)
            // Nothing yet isn't nothing: the first answers may be of leagues with no game.
            guard !Task.isCancelled, !made.isEmpty || later.pending == 0, made != ahead else { return }
            withAnimation(Motion.pick(Motion.quick, reduce: app.reduceMotion)) { ahead = made }
        }
        later.pending = 1
        while !Task.isCancelled {
            now = nowMs()
            for await s in schedule.load(boards(scope, days.today), maxAge: 15_000) { today = s; await show() }
            for await s in schedule.load(scope.keys.map { "\($0)@\(days.today)@upcoming" }, maxAge: 900_000) { later = s; await show() }
            repeat { guard (try? await Task.sleep(for: .seconds(60))) != nil else { return } } while !NSApp.occlusionState.contains(.visible)
        }
    }

    @concurrent private nonisolated static func ahead(_ today: [SportsGame], _ later: [SportsGame], _ keys: [String], _ data: SportsData, _ days: SportsDays) async -> [SportsGame] {
        let all = SportsPicks.games(SportsBoard.merged(later, today, days), of: keys, in: data.leagues), now = days.now()
        return Array(SportsBoard.cards(all.filter(\.isLive)).prefix(18) + SportsBoard.cards(all.filter { $0.state == .pre && $0.startMs >= now }).prefix(18))
    }

    // MARK: What is followed

    func change(_ edit: (inout SportsFavourites) -> Void) {
        edit(&favourites)
        stores.save(favourites)
        derive()
    }

    /// What the setup chose.
    func personalize(leagues: [String], teams: [SportsTeam], odds: Bool) {
        change { f in
            f.personalized = true; f.leagues = leagues; f.teams = teams
            f.home = f.home.filter { _, id in teams.contains { $0.teamId == id } }
        }
        app.change(["sportsLeagues": .array(leagues.map(JSON.string)), "sportsShowOdds": .bool(odds)])
        group = "all"; league = ""; browsing = false
        ask()
    }

    /// The leagues alone, from Live TV's row (sports-customize-modal.tsx). None at all means the usual ones.
    func choose(leagues: [String]) {
        change { $0.personalized = !leagues.isEmpty; $0.leagues = leagues }
        app.change(["sportsLeagues": .array(leagues.map(JSON.string))])
        ask()
    }

    /// The schedule of one league, from its page.
    func show(league l: SportsLeague) {
        browsing = !selected.contains(l.key)
        group = l.group; league = l.key; tab = .schedule
        ask()
    }
    /// In or out of what the first page is made of.
    func follow(league l: SportsLeague) {
        let has = selected.contains(l.key), next = has ? selected.filter { $0 != l.key } : selected + [l.key]
        // The last one stays: a page of nothing says less than the usual leagues.
        guard !next.isEmpty else { return }
        withAnimation(Motion.quick) { change { $0.personalized = true; $0.leagues = next } }
        app.change(["sportsLeagues": .array(next.map(JSON.string))])
        ask()
    }

    func attach(_ edit: (inout SportsSources) -> Void) { edit(&sources); sources.save(app.secrets) }

    // MARK: Reminders

    func reminder(_ g: SportsGame) -> SportsReminder? { let id = SportsReminder.id(g); return reminders.first { $0.id == id } }

    func remind(_ r: SportsReminder?, for g: SportsGame) {
        let id = SportsReminder.id(g)
        reminders.removeAll { $0.id == id }
        if let r { reminders.append(r) }
        stores.save(reminders)
        app.extras.sports.watch()
    }

    func take(_ list: [SportsReminder]) { if list != reminders { reminders = list; stores.save(list) } }

    /// A fixture that moved takes its reminder with it.
    private func follow(_ games: [SportsGame]) {
        guard !reminders.isEmpty else { return }
        let byId = Dictionary(games.map { (SportsReminder.id($0), $0) }) { a, _ in a }
        var list = reminders, moved = false
        for i in list.indices { if let g = byId[list[i].id], list[i].follow(g) { moved = true } }
        if moved { take(list) }
    }

    // MARK: Going somewhere

    func open(_ g: SportsGame, from rect: CGRect? = nil) {
        let around = shown.all.filter { $0.league == g.league && $0.context?.id == g.context?.id && $0.context != nil }
        app.open(.sports(.event(g, around: around.count > 1 ? around : [])), from: rect.map { PageOrigin(rect: $0, art: g.artwork ?? g.poster, aspect: $0.height / max($0.width, 1)) })
    }
    /// The event a reminder was of, once its schedule has it.
    func open(reminder id: String) {
        guard app.place == .sports, app.extras.sports.consent == .accepted, let r = reminders.first(where: { $0.id == id }) ?? stores.reminders().first(where: { $0.id == id }) else { return }
        let key = data.league(tag: r.league).map { "\($0.key)@\(days.stamp(r.startMs))@day" }
        Task {
            var game = (shown.all + rail).first { SportsReminder.id($0) == id }
            if game == nil, let key { for await s in schedule.load([key], maxAge: 900_000) { game = s.games.first { SportsReminder.id($0) == id }; if game != nil { break } } }
            guard let game, app.place == .sports, app.pages.isEmpty else { return }
            open(game)
        }
    }
    /// An evening's bouts, opened as the one event they are.
    func open(_ bouts: [SportsGame], from rect: CGRect? = nil) {
        guard let g = bouts.first else { return }
        app.open(.sports(.event(g, around: bouts.count > 1 ? bouts : [])), from: rect.map { PageOrigin(rect: $0, art: g.artwork ?? g.poster, aspect: $0.height / max($0.width, 1)) })
    }
    func open(_ l: SportsLeague, from rect: CGRect? = nil) { app.open(.sports(.league(l)), from: rect.map { PageOrigin(rect: $0, art: nil, aspect: $0.height / max($0.width, 1)) }) }
    func open(_ c: Esports.Cup, from rect: CGRect? = nil) { app.open(.sports(.cup(c)), from: rect.map { PageOrigin(rect: $0, art: c.title.info(data)?.art, aspect: $0.height / max($0.width, 1)) }) }
    func open(_ t: SportsTeam, from rect: CGRect? = nil) { app.open(.sports(.team(t)), from: rect.map { PageOrigin(rect: $0, art: nil, aspect: $0.height / max($0.width, 1)) }) }

    /// A bout of the card that is open: the two against each other.
    func show(bout g: SportsGame) { app.open(.sports(.event(g, around: []))) }
    func open(_ a: SportsAthlete, league: String) { app.open(.sports(.athlete(a, league: league))) }
    /// Whom a line of a table is about.
    func open(_ r: SportsStandings.Row, league l: SportsLeague?) {
        guard let l else { return }
        if let id = r.athleteId { return open(SportsAthlete(athleteId: id, name: r.name, source: l.isDb ? "thesportsdb" : "espn", image: r.athleteImage), league: l.tag) }
        if !r.teamId.isEmpty, !SportsWords.individual.contains(l.group) { open(SportsTeam(teamId: r.teamId, leagueKey: l.key, group: l.group, name: r.name, abbr: r.abbr, logo: r.logo)) }
    }

    /// A side of an esports match, as a team of its title.
    func squad(_ g: SportsGame, _ s: SportsSide) -> SportsTeam? {
        guard ["opendota", "esports-arena"].contains(g.source), let t = Esports.Title(league: g.league), !s.name.isEmpty else { return nil }
        let team = SportsTeam(t, id: s.id, name: s.name, logo: s.logo)
        return team.title == nil ? nil : team
    }

    /// The team a side is, where its sport has teams (team-profile-link.tsx).
    func team(_ g: SportsGame, _ s: SportsSide) -> SportsTeam? {
        guard let l = data.league(tag: g.league), !SportsWords.individual.contains(l.group), !s.id.isEmpty, !s.name.isEmpty else { return nil }
        return SportsTeam(teamId: s.id, leagueKey: l.key, group: l.group, name: s.name, abbr: s.abbr, logo: s.logo)
    }
}

extension SportsModel.Schedule {
    init(_ games: [SportsGame], _ data: SportsData) {
        self.games = games
        total = SportsBoard.evenings(games).count
        groups = data.groups.compactMap { g in
            let n = SportsBoard.evenings(games.filter { data.group(ofTag: $0.league) == g.key }).count
            return n == 0 ? nil : (g.key, n)
        }
    }
}

/// Whether the profile has Sports, whose it is, and what has to go on without a page of it open.
@MainActor
@Observable
final class SportsDesk {
    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private var current: SportsModel?
    @ObservationIgnored private var watching: Task<Void, Never>?
    private(set) var consent: SportsConsent
    /// The profile has a playlist with channels, as far as it was asked.
    private var channels: Set<String> = []

    init(app: AppModel) { self.app = app; consent = SportsStores(app.store, profile: "").consent }

    /// In the sidebar: with channels to watch on or asked for without, and not declined (use-sports-enabled.ts).
    var isOffered: Bool {
        guard let p = app.active, !p.kid, consent != .declined, app.settings?["hideContent"]?.object?["sports"]?.bool != true else { return false }
        return app.setting("sportsWithoutProvider")?.bool == true || hasChannels
    }
    var hasChannels: Bool {
        guard let p = app.active else { return false }
        if let l = app.extras.live, l.known { return l.sources.contains(where: Self.plays) }
        return channels.contains(p.syncId)
    }

    private static func plays(_ s: PlaylistSource) -> Bool { s.kind != .epg && (s.isLocal || !s.url.isEmpty || s.creds != nil) }

    /// Kids have no Sports.
    var model: SportsModel? {
        guard let p = app.active, !p.kid else { return nil }
        if current?.profile.syncId != p.syncId { current = SportsModel(app: app, profile: p) }
        return current
    }

    /// The account was read, or somebody came in.
    func check() {
        guard let p = app.active, !p.kid else { watching?.cancel(); watching = nil; return }
        Task {
            let list = await app.trackers.playlists(p.syncId, createdAt: p.createdAt) + (app.extras.live?.localPlaylists ?? [])
            if list.contains(where: Self.plays) { channels.insert(p.syncId) } else { channels.remove(p.syncId) }
            if let m = current, m.profile.syncId == p.syncId { await m.readKey() }
            leave()
            watch()
        }
    }

    func answer(_ c: SportsConsent) {
        withAnimation(Motion.pick(Motion.open, reduce: app.reduceMotion)) { consent = c }
        SportsStores(app.store, profile: "").set(c)
        leave()
        watch()
    }

    /// Its entry is gone from the sidebar.
    func leave() { if app.place == .sports, !app.places.contains(.sports) { app.place = app.places.contains(.live) ? .live : .home } }

    // MARK: Reminders

    /// Looks every half minute while there is a reminder to give and Sports was agreed to.
    func watch() {
        watching?.cancel(); watching = nil
        guard consent == .accepted, let p = app.active, !p.kid else { return }
        let stores = SportsStores(app.store, profile: p.syncId)
        guard !stores.reminders().isEmpty else { return }
        watching = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, app.active?.syncId == p.syncId else { return }
                await SportsBell(app: app, stores: stores).ring { list in current?.profile.syncId == p.syncId ? current?.take(list) : stores.save(list) }
                if stores.reminders().isEmpty { return }
                guard (try? await Task.sleep(for: .seconds(30))) != nil else { return }
            }
        }
    }
}
