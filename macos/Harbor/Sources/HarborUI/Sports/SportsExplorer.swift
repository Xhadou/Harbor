import HarborKit
import SwiftUI

struct ExploreState: Equatable {
    var leagues = false
    var query = ""
    var sport: String?
    var limit = 36
}

/// Every sport and league there is (sports-explorer.tsx).
struct SportsExplorer: View {
    let sports: SportsModel
    let nav: CardNav
    @Binding var state: ExploreState
    var searching: FocusState<Bool>.Binding
    let width: CGFloat

    private static func leagues(_ s: SportsModel, _ e: ExploreState) -> [SportsLeague] {
        let q = SportsText.search(e.query)
        return s.data.leagues.filter { l in
            guard !e.leagues || e.sport == nil || l.group == e.sport else { return false }
            return q.isEmpty || SportsText.search("\(l.key) \(l.tag) \(SportsWords.name(l)) \(l.labelEn) \(l.label) \(s.data.group(l.group).map(SportsWords.name) ?? l.group)").contains(q)
        }
    }
    private static func groups(_ s: SportsModel, _ e: ExploreState) -> [SportsGroup] {
        let have = Set(leagues(s, e).map(\.group))
        return s.data.groups.filter { have.contains($0.key) }
    }
    @MainActor private static func columns(_ width: CGFloat, _ leagues: Bool) -> GridFit { GridFit(width: width - Theme.pageInset * 2, target: leagues ? 300 : 250) }

    @MainActor static func lines(_ s: SportsModel, _ e: ExploreState, width: CGFloat) -> [CardNav.Line] {
        let n = columns(width, e.leagues).columns
        return [e.leagues ? .init(row: "leagues", items: leagues(s, e).prefix(e.limit).map(\.key), columns: n) : .init(row: "sports", items: groups(s, e).map(\.key), columns: n)]
    }

    var body: some View {
        let g = Self.columns(width, state.leagues), found = Self.leagues(sports, state)
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Find your next obsession")).font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.ink)
                Text(tr("From the biggest leagues to a new favorite sport.")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
            }
            HStack(spacing: 10) {
                PillPicker(counted: [(false, tr("Sports"), sports.data.groups.count), (true, tr("Leagues"), sports.data.leagues.count)], value: Binding(get: { state.leagues }, set: { state.leagues = $0; state.sport = nil; state.limit = 36 }))
                if state.leagues {
                    ChoiceMenu(title: tr("All sports"), none: tr("All sports"), options: sports.data.groups.map { ($0.key, SportsWords.name($0)) }, value: Binding(get: { state.sport }, set: { state.sport = $0; state.limit = 36 }))
                    if let s = state.sport { Button(tr("Schedule")) { sports.browse(s) }.buttonStyle(PillButton(large: true)) }
                }
                PageSearchField(prompt: tr("Search sports and leagues"), text: Binding(get: { state.query }, set: { state.query = $0; state.limit = 36 }), focus: searching).frame(maxWidth: 300)
                    .onSubmit { searching.wrappedValue = false }
                    .onExitCommand { if state.query.isEmpty { searching.wrappedValue = false } else { state.query = "" } }
                Spacer(minLength: 0)
            }
            if found.isEmpty { PageNote(symbol: "magnifyingglass", title: tr("No leagues match your search."), text: "") }
            else if state.leagues {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(g.cell), spacing: GridFit.gap), count: g.columns), alignment: .leading, spacing: 12) {
                    ForEach(found.prefix(state.limit)) { l in
                        CardButton(id: CardID(row: "leagues", item: l.key), nav: nav, press: { sports.open(l, from: $0) }) { lit in LeagueCard(league: l, group: sports.data.group(l.group), width: g.cell, lit: lit) }
                    }
                }
                .id("leagues")
                if found.count > state.limit { Button(tr("Show more")) { withAnimation(Motion.quick) { state.limit += 36 } }.buttonStyle(PillButton(large: true)).frame(maxWidth: .infinity) }
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(g.cell), spacing: GridFit.gap), count: g.columns), alignment: .leading, spacing: 20) {
                    ForEach(Self.groups(sports, state)) { s in
                        let all = sports.data.leagues.filter { $0.group == s.key }
                        CardButton(id: CardID(row: "sports", item: s.key), nav: nav, press: { _ in state.sport = s.key; state.leagues = true; state.limit = 36 }) { lit in SportCard(sport: s, leagues: all, width: g.cell, lit: lit) }
                            .contextMenu { Button(tr("Schedule"), systemImage: "calendar") { sports.browse(s.key) } }
                    }
                }
                .id("sports")
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .animation(Motion.quick, value: state)
    }
}

private struct SportCard: View {
    let sport: SportsGroup
    let leagues: [SportsLeague]
    let width: CGFloat
    let lit: Bool

    var body: some View {
        let h = (width * 0.62).rounded(), marks = leagues.filter { !$0.logo.isEmpty }.prefix(3)
        ZStack(alignment: .bottomLeading) {
            SportScene(group: sport.key, width: width, height: h)
            LinearGradient(colors: [.black.opacity(0.88), .black.opacity(0.25)], startPoint: .bottom, endPoint: .top)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) { ForEach(marks) { LeagueMark(league: $0, size: 30) } }.padding(.bottom, 6)
                Text(verbatim: SportsWords.name(sport)).font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.ink)
                Text(verbatim: "\(tr("Leagues")) · \(leagues.count)").font(Typeface.small).foregroundStyle(Theme.inkMuted)
            }
            .lineLimit(1).padding(14)
        }
        .frame(width: width, height: h)
        .clipShape(.rect(cornerRadius: Theme.cardRadius))
        .lift(lit, width: width)
        .accessibilityElement(children: .combine)
    }
}

struct LeagueCard: View {
    let league: SportsLeague
    let group: SportsGroup?
    let width: CGFloat
    let lit: Bool

    var body: some View {
        HStack(spacing: 14) {
            LeagueMark(league: league, size: 42)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: SportsWords.name(league)).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(verbatim: "\(group.map(SportsWords.name) ?? league.group) · \(league.isDb ? tr("Schedule") : tr("League guide"))").font(Typeface.small).foregroundStyle(Theme.inkSubtle)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).frame(width: width, height: 66)
        .background(Theme.surface, in: .rect(cornerRadius: Theme.cardRadius))
        .lift(lit, width: width)
        .accessibilityElement(children: .combine)
    }
}
