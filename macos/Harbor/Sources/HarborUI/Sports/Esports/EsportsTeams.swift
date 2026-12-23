import HarborKit
import SwiftUI

/// The teams of the titles shown, the ranked and rated ones first (esports-teams.tsx).
struct EsportsTeams: View {
    let sports: SportsModel
    let nav: CardNav
    @Binding var filter: ArenaFilter
    let width: CGFloat

    @MainActor static func fit(_ width: CGFloat) -> GridFit { GridFit(width: width - Theme.pageInset * 2, target: 300) }
    @MainActor static func groups(_ s: SportsModel, _ f: ArenaFilter) -> [(title: Esports.Title, squads: [Esports.Squad])] { Esports.squads(s.esports, s.rankings, s.rated, titles: f.titles(s), query: f.text, now: s.now) }
    @MainActor static func lines(_ s: SportsModel, _ f: ArenaFilter, width: CGFloat) -> [CardNav.Line] {
        let n = fit(width).columns
        return groups(s, f).map { g in .init(row: "t:\(g.title.rawValue)", items: g.squads.prefix(f.teams).map(\.id), columns: n) }
    }

    var body: some View {
        let groups = Self.groups(sports, filter), titles = filter.titles(sports), busy = sports.askingEsports || !sports.askingTeams.isEmpty
        VStack(alignment: .leading, spacing: 30) {
            Text(filter.title == .dota2 ? tr("Dota 2 team ratings and tracked professional records from OpenDota.") : [nil, .cs2].contains(filter.title) ? tr("Current rankings first. Explore teams and their players.") : tr("Live first. Your next series right behind it."))
                .font(Typeface.body).foregroundStyle(Theme.inkMuted).padding(.horizontal, Theme.pageInset)
            ForEach(titles, id: \.self) { t in
                let mine = groups.first { $0.title == t }?.squads ?? [], waits = t == .cs2 && sports.rankings == nil && sports.askingTeams.contains(t), failed = sports.teamsFailed.contains(t)
                if !mine.isEmpty || waits || failed { group(t, waits ? [] : mine, waits: waits, failed: failed).transition(.opacity) }
            }
            if groups.isEmpty, sports.teamsFailed.isDisjoint(with: titles) {
                if busy { EventNote(text: tr("Loading…"), busy: true).padding(.horizontal, Theme.pageInset) }
                else if !filter.text.isEmpty { PageNote(symbol: "magnifyingglass", title: tr("No teams match your search."), text: "", action: (tr("Clear filters"), { filter.clear() })) }
                else {
                    let site = titles.first?.info(sports.data)?.officialUrl
                    PageNote(symbol: "person.3", title: tr("Explore the official team directory"), text: tr("Detailed team records are not supplied by this game’s free feed."), action: site.map { u in (tr("Official esports site"), { EsportsLinks.open(u) }) })
                }
            }
        }
    }

    private func group(_ t: Esports.Title, _ squads: [Esports.Squad], waits: Bool, failed: Bool) -> some View {
        let g = Self.fit(width), title = t.info(sports.data), row = "t:\(t.rawValue)"
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                if let title { GameMark(title: title, width: 54, height: 20).foregroundStyle(Theme.ink) }
                Text(verbatim: title?.name ?? "").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                Spacer(minLength: 8)
                if t == .cs2, let r = sports.rankings {
                    Button { EsportsLinks.open(r.page) } label: { HStack(spacing: 5) { Text(verbatim: r.label(sports)); Image(systemName: "arrow.up.forward").font(.system(size: 9, weight: .semibold)) }.contentShape(Rectangle()) }.buttonStyle(.plain)
                } else if t == .dota2, !sports.rated.isEmpty { Text(verbatim: "OpenDota") }
            }
            .font(Typeface.small).foregroundStyle(Theme.inkSubtle).lineLimit(1)
            if waits { EventNote(text: tr("Loading…"), busy: true) }
            if failed {
                HStack(spacing: 12) {
                    Text(t == .cs2 ? tr("Rankings are temporarily unavailable.") : tr("Team details could not be loaded.")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                    Button(tr("Retry")) { Task { await sports.askTeams([t], force: true) } }.buttonStyle(PillButton())
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(g.cell), spacing: GridFit.gap), count: g.columns), alignment: .leading, spacing: 12) {
                ForEach(squads.prefix(filter.teams)) { s in SquadButton(sports: sports, nav: nav, row: row, squad: s, width: g.cell) }
            }
            .id(row)
            if squads.count > filter.teams {
                Button(tr("Load more")) {
                    // From every game's first few to all of this one's.
                    withAnimation(Motion.quick) { if filter.title == nil, filter.text.isEmpty { filter = ArenaFilter(title: t, part: .teams) } else { filter.limit += 48 } }
                }
                .buttonStyle(PillButton(large: true)).frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, Theme.pageInset)
    }
}

/// Dota 2's best rated, under the matches.
struct KnownTeams: View {
    static let row = "known"
    let sports: SportsModel
    let nav: CardNav
    let all: () -> Void

    @MainActor static func squads(_ s: SportsModel) -> [Esports.Squad] { Array((Esports.squads(s.esports, nil, s.rated, titles: [.dota2], query: "", now: s.now).first?.squads ?? []).filter { $0.rated != nil }.prefix(8)) }

    var body: some View {
        let squads = Self.squads(sports)
        if !squads.isEmpty {
            RowSlot(id: Self.row, height: 22 + CardSizes.headGap + SquadTile.height) {
                VStack(alignment: .leading, spacing: CardSizes.headGap) {
                    RowHeading(title: tr("Teams to know"), kicker: tr("Dota 2 · active teams, real records"), all: all, over: (nav, Self.row))
                    Strip(row: Self.row, items: squads, nav: nav, cell: 270, height: SquadTile.height) { s, rect in sports.open(s.team, from: rect) } card: { s, _, lit in SquadTile(sports: sports, squad: s, width: 270, lit: lit).contextMenu { FollowMenu(sports: sports, team: s.team) } }
                }
            }
            .transition(.opacity)
        }
    }
}

private struct SquadButton: View {
    let sports: SportsModel
    let nav: CardNav
    let row: String
    let squad: Esports.Squad
    let width: CGFloat

    var body: some View {
        CardButton(id: CardID(row: row, item: squad.id), nav: nav, press: { sports.open(squad.team, from: $0) }) { lit in SquadTile(sports: sports, squad: squad, width: width, lit: lit) }
            .contextMenu { FollowMenu(sports: sports, team: squad.team) }
    }
}

struct FollowMenu: View {
    let sports: SportsModel
    let team: SportsTeam

    var body: some View {
        let on = sports.favourites.has(team)
        Button(on ? tr("Unfollow") : tr("Follow"), systemImage: on ? "star.slash" : "star") { withAnimation(Motion.quick) { sports.change { $0.toggle(team) } } }
    }
}

private struct SquadTile: View {
    static let height: CGFloat = 68
    let sports: SportsModel
    let squad: Esports.Squad
    let width: CGFloat
    let lit: Bool

    var body: some View {
        HStack(spacing: 12) {
            if let r = squad.ranking { Text(verbatim: "\(r.rank)").font(.system(size: 15, weight: .bold)).monospacedDigit().foregroundStyle(Theme.inkMuted).frame(minWidth: 22) }
            TeamMark(team: squad.team, size: 38)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(verbatim: squad.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    if sports.favourites.has(squad.team) { Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(Theme.inkMuted).transition(.opacity).accessibilityLabel(tr("Following")) }
                }
                Text(verbatim: words).font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkSubtle)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).frame(width: width, height: Self.height)
        .background(Theme.surface, in: .rect(cornerRadius: Theme.cardRadius))
        .lift(lit, width: width)
        .accessibilityElement(children: .combine)
    }

    private var words: String {
        func n(_ v: Double, _ digits: Int = 2) -> String { v.formatted(.number.precision(.fractionLength(0...digits)).locale(SportsWords.locale)) }
        if let r = squad.rated { return "\(tr("Rating")) \(r.rating.map { n($0, 0) } ?? "—") · \(r.wins.map(String.init) ?? "—") \(tr("W")) · \(r.losses.map(String.init) ?? "—") \(tr("L"))" }
        if let p = squad.ranking?.points { return "\(tr("Ranking points")) \(n(p))" }
        return "\(tr("Upcoming")) \(squad.matches.count { $0.state == .pre }) · \(tr("Recent results")) \(squad.matches.count { $0.state == .post })"
    }
}
