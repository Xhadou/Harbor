import AppKit
import HarborKit
import SwiftUI

/// A team (team-profile.tsx): what is on, who plays for it, its figures, results and honours.
struct TeamPage: View {
    let model: AppModel
    let sports: SportsModel
    let team: SportsTeam
    let active: Bool
    @State private var profile: TeamProfile?
    @State private var games: [SportsGame] = []
    @State private var asking = true
    /// What the esports schedules and CS2's ranking have of it.
    @State private var matches: [Esports.Match] = []
    @State private var rankings: Esports.Rankings?
    @State private var part = Part.overview
    @State private var query = ""
    @State private var searching = false
    @FocusState private var typing: Bool

    enum Part: Hashable { case overview, roster, stats, results, honors }

    private var league: SportsLeague? { sports.data.anyLeague(team.leagueKey) }

    var body: some View {
        let p = profile, on = sports.favourites.has(team)
        SubjectPage(model: model, active: active, kicker: league.map(SportsWords.name) ?? team.title?.info(sports.data)?.name ?? "", title: p?.name ?? team.name, lines: [], group: team.group, league: league?.tag, banner: nil, searching: $searching) {
            TeamMark(team: SportsTeam(teamId: team.teamId, leagueKey: team.leagueKey, group: team.group, name: team.name, abbr: team.abbr, logo: p?.logo ?? team.logo), size: 116)
        } actions: {
            let follow = { withAnimation(Motion.quick) { sports.change { $0.toggle(team) } } }
            if team.group != "esports" || team.title != nil { Button(action: follow) { Label(on ? tr("Following") : tr("Follow"), systemImage: on ? "star.fill" : "star").contentTransition(.symbolEffect(.replace)) }.buttonStyle(PillButton(on: !on, large: true)).spot("main", radius: 22, press: follow) }
            if let l = league { let go = { sports.open(l) }; Button(action: go) { Label { Text(verbatim: SportsWords.name(l)) } icon: { Image(systemName: "trophy") } }.buttonStyle(PillButton(large: true)).spot("league", radius: 22, press: go) }
        } content: { w in
            if let links = p?.links, !links.isEmpty { Flow(spacing: 8) { ForEach(links, id: \.url) { l in OutLink(label: Words.current.text(l.label), address: l.url) } } }
            if asking, p == nil { EventNote(text: tr("Loading team details…"), busy: true) }
            if let p, p.partial, !asking {
                HStack(spacing: 12) {
                    Text(p.facts.isEmpty && p.roster.isEmpty ? tr("Team details could not be loaded.") : tr("Some team details could not be loaded.")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                    let again = { Task { await load(force: true) }; return () }
                    Button(tr("Retry"), action: again).buttonStyle(PillButton()).spot("retry", radius: 19, press: again)
                }
            }
            if profile == nil, team.title != nil, !asking || !matches.isEmpty { squad(w) }
            if let p {
                PartPicker(model: model, parts: parts(p), part: $part)
                Group {
                    switch parts(p).contains(where: { $0.0 == part }) ? part : .overview {
                    case .overview: overview(p, w)
                    case .roster: roster(p)
                    case .stats:
                        VStack(alignment: .leading, spacing: 32) {
                            if let r = p.record { CareerTable(part: r, soccer: true); Text(tr("Statistics from matches tracked by Bo3.gg.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
                            if !p.statistics.isEmpty { FigureGrid(figures: p.statistics.map { (Words.current.text($0.label), $0.value) }) }
                        }
                    case .results: results(p)
                    case .honors: honors(p)
                    }
                }
                .id(part).transition(.opacity)
                if !p.sourceUrls.isEmpty { Flow(spacing: 8) { Text(tr("Sources")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).frame(height: 32); ForEach(p.sourceUrls, id: \.self) { u in OutLink(label: URL(string: u)?.host()?.replacing(/^www\./, with: "") ?? u, address: u) } } }
            }
        }
        .onChange(of: typing) { searching = typing }
        .task { await load() }
        .task {
            guard team.title == nil else { return }
            let g = await sports.teams.schedule(team)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { games = g }
        }
    }

    private func load(force: Bool = false) async {
        asking = true
        var league = league, source: String?
        if let title = team.title {
            let esports = sports.own.esports, mine = Esports.matches(of: team, await esports.feed(title), now: nowMs()), ranked = title == .cs2 ? await esports.rankings() : nil
            guard !Task.isCancelled else { return }
            withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { matches = mine; rankings = ranked }
            // Its own records have the rest; for the others the league its matches are in says which squad is meant.
            if title != .dota2, title != .cs2 { league = Esports.league(of: title, mine).flatMap(sports.data.anyLeague); source = "esports" }
        }
        guard let league else { return withAnimation(Motion.quick) { asking = false } }
        let p = await sports.clubs.profile(team, league, source: source, force: force)
        guard !Task.isCancelled else { return }
        withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { profile = p; asking = false }
    }

    private func parts(_ p: TeamProfile) -> [(Part, String)] {
        var out = [(Part.overview, tr("Overview"))]
        if !p.roster.isEmpty { out.append((.roster, tr("Roster"))) }
        if !p.statistics.isEmpty || p.record != nil { out.append((.stats, tr("Statistics"))) }
        if !p.events.isEmpty { out.append((.results, tr("Results"))) }
        if !p.honors.isEmpty { out.append((.honors, tr("Honors"))) }
        return out
    }

    @ViewBuilder private func overview(_ p: TeamProfile, _ w: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 32) {
            let form = team.title == nil ? team.form(games) : Array(matches.compactMap { Esports.outcome($0, for: team) }.prefix(5).reversed()), next = games.filter { $0.state != .post }.sorted { $0.startMs < $1.startMs }.prefix(4)
            if !form.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(form.enumerated()), id: \.offset) { _, o in
                        Text(o == .win ? tr("W") : o == .loss ? tr("L") : tr("D")).font(.system(size: 12, weight: .bold)).foregroundStyle(o == .win ? .black : Theme.inkMuted).frame(width: 26, height: 26).background(o == .win ? Theme.ink : Theme.fill, in: .circle)
                    }
                }
            }
            if !next.isEmpty { EventPart(title: tr("Schedule")) { VStack(spacing: 2) { ForEach(Array(next)) { g in EventLine(sports: sports, game: g) { sports.open(g) } } } } }
            if !p.facts.isEmpty { FactFlow(facts: p.facts.map { (Words.current.text($0.label), $0.value) }).slab() }
            if let d = p.description, !d.isEmpty { LongText(title: tr("About the team"), text: d) } else if p.facts.isEmpty, team.title == nil { EventNote(text: tr("Team history has not been published by this source.")) }
            if team.title != nil { squad(w) }
        }
    }

    private func squad(_ w: CGFloat) -> some View { SquadPart(sports: sports, team: team, matches: matches, rankings: rankings, width: w) }

    private func roster(_ p: TeamProfile) -> some View {
        let q = SportsText.search(query), rows = q.isEmpty ? p.roster : p.roster.filter { SportsText.search("\($0.name) \($0.position ?? "") \($0.jersey ?? "")").contains(q) }
        return VStack(alignment: .leading, spacing: 16) {
            if p.rosterLimited == true { Text(tr("This source may provide a partial roster.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
            PageSearchField(prompt: tr("Search players"), text: $query, focus: $typing).frame(maxWidth: 320)
            if rows.isEmpty { EventNote(text: tr("No players match your search.")) }
            PeopleGrid(people: rows.enumerated().map { i, r in .init(id: "\(i)", name: r.name, note: [r.position ?? "", (r.jersey ?? "").isEmpty ? "" : "#\(r.jersey!)"].filter { !$0.isEmpty }.joined(separator: " · "), image: r.image) }) { id in
                guard let i = Int(id), rows.indices.contains(i) else { return }
                if rows[i].source == "bo3" { if let u = rows[i].profileUrl.flatMap(URL.init) { NSWorkspace.shared.open(u) } } else if let l = league { sports.open(rows[i].athlete, league: l.tag) }
            }
        }
    }

    private func results(_ p: TeamProfile) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(p.events.enumerated()), id: \.offset) { i, e in
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: e.name).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Theme.ink)
                        Text(verbatim: [date(e.date), e.status ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(verbatim: e.score ?? "").font(.system(size: 14, weight: .bold)).monospacedDigit().foregroundStyle(Theme.ink)
                    if let u = e.sourceUrl, let url = URL(string: u) {
                        let go = { _ = NSWorkspace.shared.open(url) }
                        Button(action: go) { Image(systemName: "arrow.up.forward").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.inkMuted).frame(width: 28, height: 28).contentShape(Circle()) }.buttonStyle(.plain).accessibilityLabel(Text(verbatim: e.name)).spot("result:\(i)", radius: 14, press: go)
                    }
                }
                .padding(.horizontal, 14).frame(minHeight: 52)
            }
        }
        .padding(.vertical, 6).background(Theme.fillWell, in: .rect(cornerRadius: Theme.panelRadius))
    }

    private func date(_ s: String?) -> String {
        guard let s, let d = sports.days.day(of: s) else { return "" }
        return d.formatted(.dateTime.day().month(.abbreviated).year().locale(SportsWords.locale))
    }

    private func honors(_ p: TeamProfile) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
            ForEach(Array(p.honors.enumerated()), id: \.offset) { _, h in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "trophy.fill").font(.system(size: 17)).foregroundStyle(Theme.inkMuted).padding(.top, 2)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: Words.current.text(h.title)).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                        if let s = h.season { Text(verbatim: s).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
                        if let d = h.detail { Text(verbatim: d).font(Typeface.body).foregroundStyle(Theme.inkMuted) }
                        if let u = h.sourceUrl { OutLink(label: tr("Source"), address: u) }
                    }
                }
                .slab(14)
            }
        }
    }
}
