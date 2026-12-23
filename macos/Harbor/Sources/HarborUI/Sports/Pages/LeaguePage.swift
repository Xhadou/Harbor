import HarborKit
import SwiftUI

/// A competition (league-guide.tsx): what it is, its table, its teams or its people, and what is on.
struct LeaguePage: View {
    let model: AppModel
    let sports: SportsModel
    let league: SportsLeague
    let active: Bool
    @State private var guide: LeagueGuide?
    @State private var asking = true
    @State private var part = Part.overview
    @State private var query = ""
    @State private var searching = false
    @FocusState private var typing: Bool

    enum Part: Hashable { case overview, teams, athletes, standings }

    var body: some View {
        let g = guide, on = sports.favourites.has(league: league.key) || sports.selected.contains(league.key)
        SubjectPage(model: model, active: active, kicker: [sports.data.group(league.group).map(SportsWords.name), g?.country].compactMap { $0 }.joined(separator: " · "), title: SportsWords.name(league), lines: [facts].filter { !$0.isEmpty },
                    group: league.group, league: league.tag, banner: g?.banner, searching: $searching) {
            LeagueMark(league: league, size: 104)
        } actions: {
            let show = { sports.show(league: league); model.back() }
            Button(action: show) { Label(tr("Schedule"), systemImage: "calendar") }.buttonStyle(PillButton(on: true, large: true)).spot("main", radius: 22, press: show)
            let follow = { sports.follow(league: league) }
            Button(action: follow) { Label(on ? tr("Following") : tr("Follow"), systemImage: on ? "star.fill" : "star").contentTransition(.symbolEffect(.replace)) }.buttonStyle(PillButton(large: true)).spot("follow", radius: 22, press: follow)
            if let site = g?.website ?? league.site { OutLink(label: tr("Competition website"), address: site, large: true) }
        } content: { w in
            if asking, g == nil { EventNote(text: tr("Loading league details…"), busy: true) }
            if let g, g.partial {
                HStack(spacing: 12) {
                    Text(g.teams.isEmpty && g.standings == nil ? tr("League details are unavailable right now.") : tr("Some league details are unavailable right now.")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                    let again = { Task { await load(force: true) }; return () }
                    Button(tr("Retry"), action: again).buttonStyle(PillButton()).disabled(asking).spot("retry", radius: 19, press: again)
                }
                .transition(.opacity)
            }
            PartPicker(model: model, parts: parts, part: $part)
            Group {
                switch shown {
                case .overview: overview(w)
                case .teams: teams
                case .athletes: athletes
                case .standings: if let t = g?.standings { StandingsView(table: t, width: w) { sports.open($0, league: league) } }
                }
            }
            .id(shown).transition(.opacity)
        }
        .onChange(of: typing) { searching = typing }
        .task { await load() }
    }

    private func load(force: Bool = false) async {
        if guide == nil { guide = await sports.guides.known(league) }
        asking = true
        let g = await sports.guides.league(league, force: force)
        guard !Task.isCancelled else { return }
        withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { guide = g; asking = false }
    }

    private var facts: String {
        guard let g = guide else { return "" }
        return [g.season.map { "\(tr("Season")) \($0)" }, g.founded.map { "\(tr("Founded")) \($0)" }, g.teams.isEmpty ? nil : tr("{n} teams", ["n": g.teams.count]), g.athletes.isEmpty ? nil : tr("sports.guide.athleteCount", ["count": g.athletes.count, "n": g.athletes.count])]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private var parts: [(Part, String)] {
        guard let g = guide else { return [] }
        var out = [(Part.overview, tr("Overview"))]
        if !g.athletes.isEmpty { out.append((.athletes, tr("sports.guide.athletes"))) }
        if !g.teams.isEmpty { out.append((.teams, tr("Teams"))) }
        if g.standings?.groups.isEmpty == false { out.append((.standings, tr("Standings"))) }
        return out
    }
    private var shown: Part { parts.contains { $0.0 == part } ? part : .overview }

    @ViewBuilder private func overview(_ w: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 32) {
            if let d = guide?.description, !d.isEmpty { LongText(text: d) } else if guide != nil { Text(tr("Browse the published teams and standings, or visit the competition’s official website.")).font(Typeface.lead).foregroundStyle(Theme.inkMuted) }
            let next = sports.shown.all.filter { $0.league == league.tag && $0.state != .post }.prefix(6)
            if !next.isEmpty {
                EventPart(title: tr("Schedule")) {
                    VStack(spacing: 2) { ForEach(Array(next)) { g in EventLine(sports: sports, game: g) { sports.open(g) } } }
                }
            }
            if let t = guide?.standings, let first = t.groups.first {
                let top = SportsStandings(t, only: first, rows: 5)
                EventPart(title: tr("Standings")) { StandingsView(table: top, width: w) { sports.open($0, league: league) } }
            }
            if guide?.limited == true { Text(tr("Showing the metadata available from this provider.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
        }
    }

    private var teams: some View {
        let all = guide?.teams ?? [], q = SportsText.search(query), rows = q.isEmpty ? all : all.filter { $0.team.matches(query) }
        return VStack(alignment: .leading, spacing: 16) {
            PageSearchField(prompt: tr("Search teams"), text: $query, focus: $typing).frame(maxWidth: 320)
            if rows.isEmpty { EventNote(text: tr("No teams match your search.")) }
            PeopleGrid(people: rows.map { .init(id: $0.id, name: $0.team.name, note: $0.location ?? $0.country ?? "", image: $0.team.logo, symbol: "shield", round: false) }) { id in if let t = all.first(where: { $0.id == id }) { sports.open(t.team) } }
        }
    }

    private var athletes: some View {
        let all = guide?.athletes ?? [], q = SportsText.search(query), rows = q.isEmpty ? all : all.filter { SportsText.search($0.name).contains(q) }
        return VStack(alignment: .leading, spacing: 16) {
            Text(tr("sports.guide.athleteIntro")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
            PageSearchField(prompt: tr("sports.guide.searchAthletes"), text: $query, focus: $typing).frame(maxWidth: 320)
            if rows.isEmpty { EventNote(text: tr("sports.guide.noAthleteMatch")) }
            PeopleGrid(people: rows.map { .init(id: $0.id, name: $0.name, note: "", image: $0.image) }) { id in if let a = all.first(where: { $0.id == id }) { sports.open(a, league: league.tag) } }
        }
    }
}

/// An event in one line: when, who, and how it stands.
struct EventLine: View {
    let sports: SportsModel
    let game: SportsGame
    let press: () -> Void
    @State private var over = false

    var body: some View {
        let l = sports.data.league(tag: game.league)
        Button(action: press) {
            HStack(spacing: 14) {
                Text(verbatim: SportsWords.when(game, sports.days, short: true)).font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkSubtle).frame(width: 118, alignment: .leading).lineLimit(1)
                let sides = game.hasTwoSides && !SportsWords.isEvent(game)
                if sides {
                    HStack(spacing: 7) { SideMark(side: game.away, league: l, size: 22); Text(verbatim: game.away.name); Text(verbatim: "·").foregroundStyle(Theme.inkSubtle); Text(verbatim: game.home.name); SideMark(side: game.home, league: l, size: 22) }
                } else { Text(verbatim: SportsWords.title(game)) }
                Spacer(minLength: 8)
                if game.state != .pre, sides, !game.home.score.isEmpty { Text(verbatim: "\(game.away.score) – \(game.home.score)").fontWeight(.bold).monospacedDigit() }
                GameState(game: game).font(.system(size: 11, weight: .semibold))
            }
            .font(.system(size: 13.5, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
            .padding(.horizontal, 12).frame(minHeight: 46).background(over ? Theme.fill : Theme.fillWell, in: .rect(cornerRadius: 10)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.animation(Motion.quick, value: over)
        .contextMenu { GameMenu(sports: sports, game: game) }
        .spot("event:\(game.id)", radius: 14, press: press)
    }
}
