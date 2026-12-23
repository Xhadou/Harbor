import HarborKit
import SwiftUI

/// What of the schedule is shown.
struct BoardFilter: Equatable {
    var sport = "all"
    var league = "all"
    var state: SportsGame.State?
    var text = ""
    var closed: Set<String> = []

    /// The leagues with what passes, live ones first.
    func leagues(_ s: SportsModel.Schedule, _ data: SportsData) -> [SportsModel.Schedule.League] {
        let q = text.lowercased()
        var order: [String] = [], by: [String: [SportsGame]] = [:]
        for g in s.games where sport == "all" || data.group(ofTag: g.league) == sport {
            guard league == "all" || g.league == league, state == nil || (g.state == state && (state != .live || g.savedAt == nil)), q.isEmpty || Self.words(g, data).contains(q) else { continue }
            if by[g.league] == nil { order.append(g.league) }
            by[g.league, default: []].append(g)
        }
        let all = order.map { tag in SportsModel.Schedule.League(id: tag, evenings: SportsBoard.evenings(by[tag]!), live: by[tag]!.count(where: \.isLive)) }
        return all.filter { $0.live > 0 } + all.filter { $0.live == 0 }
    }

    /// Whoever takes part, and the league's name.
    private static func words(_ g: SportsGame, _ data: SportsData) -> String {
        let people = ([g.home, g.away] + (g.field ?? [])).flatMap { [$0.name] + ($0.members ?? []).map(\.name) }
        return (people + [g.context?.name ?? "", data.league(tag: g.league)?.labelEn ?? ""]).joined(separator: " ").lowercased()
    }
}

/// A day's games, league by league (hub-schedule.tsx).
struct SportsBoardView: View {
    let sports: SportsModel
    let nav: CardNav
    let title: String
    @Binding var filter: BoardFilter
    var searching: FocusState<Bool>.Binding
    let width: CGFloat
    var liveOnly = false

    static let line: CGFloat = 60, head: CGFloat = 44
    static func lines(_ s: SportsModel, _ f: BoardFilter) -> [CardNav.Line] {
        f.leagues(s.shown.schedule, s.data).filter { !f.closed.contains($0.id) }.map { l in .init(row: "s:\(l.id)", items: l.evenings.map { $0[0].id }, columns: 1) }
    }

    var body: some View {
        let schedule = sports.shown.schedule, leagues = filter.leagues(schedule, sports.data), loading = sports.board.pending > 0
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.ink)
                Text(schedule.total == 1 ? tr("1 match") : tr("{n} matches", ["n": schedule.total])).font(Typeface.body).foregroundStyle(Theme.inkSubtle).contentTransition(.numericText())
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.pageInset)
            if schedule.groups.count > 1 {
                PillLine(picked: filter.sport) {
                    SportPill(label: tr("All sports"), symbol: "trophy", count: schedule.total, on: filter.sport == "all") { pick { $0.sport = "all"; $0.league = "all" } }.id("all")
                    ForEach(schedule.groups, id: \.key) { g in
                        if let s = sports.data.group(g.key) { SportPill(label: SportsWords.name(s), symbol: SportsWords.symbol(g.key), count: g.count, on: filter.sport == g.key) { pick { $0.sport = g.key; $0.league = "all" } }.id(g.key) }
                    }
                }
            }
            HStack(spacing: 10) {
                if !liveOnly {
                    PillPicker([(SportsGame.State?.none, tr("All matches")), (.live, tr("Live")), (.pre, tr("Upcoming")), (.post, tr("Final"))], value: Binding(get: { filter.state }, set: { s in filter.state = s }))
                }
                let tags = tags(schedule)
                if tags.count > 1 {
                    ChoiceMenu(title: tr("All leagues"), none: tr("All leagues"), options: tags.map { t in (t, sports.data.league(tag: t).map(SportsWords.name) ?? t) }, value: Binding(get: { filter.league == "all" ? nil : filter.league }, set: { v in pick { $0.league = v ?? "all" } }))
                }
                PageSearchField(prompt: tr("Find a match"), text: $filter.text, focus: searching).frame(maxWidth: 260)
                    .onSubmit { searching.wrappedValue = false }
                    .onExitCommand { if filter.text.isEmpty { searching.wrappedValue = false } else { filter.text = "" } }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.pageInset)
            if leagues.isEmpty {
                if loading {
                    VStack(spacing: 8) { ForEach(0..<5, id: \.self) { _ in RoundedRectangle(cornerRadius: 10).fill(Theme.elevated.opacity(0.5)).frame(height: Self.line - 8) } }.padding(.horizontal, Theme.pageInset).accessibilityHidden(true)
                } else {
                    PageNote(symbol: "calendar", title: !sports.board.failed.isEmpty ? tr("Some schedules are unavailable") : liveOnly ? tr("No live matches right now") : tr("No matches found"),
                             text: liveOnly ? tr("Try another sport or league. Live scores refresh automatically.") : tr("Choose another date, league or match filter."),
                             action: liveOnly || filter.state == nil ? nil : (tr("Show all matches"), { pick { $0.state = nil; $0.text = "" } }))
                }
            }
            ForEach(leagues) { l in
                let shut = filter.closed.contains(l.id)
                RowSlot(id: "s:\(l.id)", height: Self.head + (shut ? 0 : CGFloat(l.evenings.count) * Self.line), first: l.id == leagues.first?.id) { block(l, shut) }
            }
        }
        .animation(Motion.quick, value: filter)
    }

    private func pick(_ change: (inout BoardFilter) -> Void) { var f = filter; change(&f); filter = f }

    private func tags(_ s: SportsModel.Schedule) -> [String] {
        var seen = Set<String>()
        return s.games.filter { filter.sport == "all" || sports.data.group(ofTag: $0.league) == filter.sport }.map(\.league).filter { seen.insert($0).inserted }
    }

    private func block(_ l: SportsModel.Schedule.League, _ shut: Bool) -> some View {
        let league = sports.data.league(tag: l.id)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Button { pick { if !$0.closed.insert(l.id).inserted { $0.closed.remove(l.id) } } } label: {
                    HStack(spacing: 10) {
                        if let league { LeagueMark(league: league, size: 24) }
                        Text(verbatim: league.map(SportsWords.name) ?? l.id).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                        if l.live > 0 { Text(tr("{n} LIVE", ["n": l.live])).font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.danger) }
                        Text(verbatim: "\(l.evenings.count)").font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkSubtle)
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.inkSubtle).rotationEffect(.degrees(shut ? -90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer(minLength: 8)
                if let league { Button(tr("League guide")) { sports.open(league) }.buttonStyle(PillButton()) }
            }
            .frame(height: Self.head)
            if !shut {
                ForEach(l.evenings, id: \.first!.id) { bouts in
                    CardButton(id: CardID(row: "s:\(l.id)", item: bouts[0].id), nav: nav, press: { rect in sports.open(bouts, from: rect) }) { lit in FixtureRow(sports: sports, bouts: bouts, narrow: width < 720, lit: lit) }
                        .frame(height: Self.line)
                        .contextMenu { GameMenu(sports: sports, game: bouts[0]) }
                }
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .frame(width: width)
    }
}

/// One line of the schedule: when, who and how it stands.
struct FixtureRow: View {
    let sports: SportsModel
    let bouts: [SportsGame]
    let narrow: Bool
    let lit: Bool

    /// The bouts and the place; without a place, who leads or who plays.
    private func under(_ g: SportsGame) -> String {
        let venue = g.context?.venue ?? ""
        let parts = bouts.count > 1 ? [tr("{n} bouts", ["n": bouts.count]), venue] : !venue.isEmpty ? [venue] : [g.away.name, g.home.name]
        let said = parts.filter { !$0.isEmpty && $0 != g.context?.name }
        return said.isEmpty ? g.detail : said.joined(separator: " · ")
    }

    var body: some View {
        let g = bouts[0], league = sports.data.league(tag: g.league), group = league?.group ?? ""
        let event = SportsWords.events.contains(group) || (g.source == "thesportsdb-hub" && g.away.name.isEmpty)
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                if g.isLive { HStack(spacing: 6) { Circle().fill(Theme.danger).frame(width: 6, height: 6); Text(verbatim: g.detail.isEmpty ? tr("Live") : g.detail).foregroundStyle(Theme.ink) } }
                else if g.state == .post { Text(verbatim: g.detail.isEmpty ? tr("Final") : g.detail).foregroundStyle(Theme.inkMuted) }
                else { Text(verbatim: g.dateOnly != nil ? tr("Time TBA") : g.startMs > 0 ? sports.days.clock(g.startMs, locale: SportsWords.locale) : tr("TBD")).foregroundStyle(Theme.ink) }
                if g.savedAt != nil { Text(tr("Saved")).font(Typeface.caption).foregroundStyle(Theme.inkSubtle) }
            }
            .font(.system(size: 13, weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            .frame(width: narrow ? 90 : 112, alignment: .leading)
            if event {
                if group == "esports" { HStack(spacing: 4) { SideMark(side: g.home, league: league, size: 26); SideMark(side: g.away, league: league, size: 26) } }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: g.context?.name.isEmpty == false ? g.context!.name : g.home.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(verbatim: under(g))
                        .font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            } else {
                HStack(spacing: 12) {
                    side(g.away, league, .trailing)
                    Group {
                        if g.state == .pre { Text(tr("vs")).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
                        else {
                            HStack(spacing: 6) {
                                Text(verbatim: g.away.score).foregroundStyle(g.away.winner || g.state == .live ? Theme.ink : Theme.inkMuted)
                                Text(verbatim: ":").foregroundStyle(Theme.inkSubtle)
                                Text(verbatim: g.home.score).foregroundStyle(g.home.winner || g.state == .live ? Theme.ink : Theme.inkMuted)
                            }
                            .font(.system(size: 16, weight: .bold)).monospacedDigit().contentTransition(.numericText())
                        }
                    }
                    .frame(width: 84)
                    side(g.home, league, .leading)
                }
                .frame(maxWidth: .infinity)
            }
            Image(systemName: "chevron.forward").font(.system(size: 11, weight: .semibold)).foregroundStyle(lit ? Theme.ink : Theme.inkSubtle)
        }
        .padding(.horizontal, 14)
        .frame(height: SportsBoardView.line - 6)
        .background(lit ? Theme.fill : Theme.fillWell, in: .rect(cornerRadius: 10))
        .animation(Motion.quick, value: lit)
        .accessibilityElement(children: .combine)
    }

    private func side(_ s: SportsSide, _ league: SportsLeague?, _ edge: HorizontalAlignment) -> some View {
        HStack(spacing: 10) {
            if edge == .leading { SideMark(side: s, league: league, size: 26) }
            VStack(alignment: edge, spacing: 1) {
                Text(verbatim: narrow && !s.abbr.isEmpty ? s.abbr : s.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                if s.periods?.isEmpty == false, SportsWords.sets.contains(league?.group ?? "") { SetScores(side: s) }
            }
            .lineLimit(1)
            if edge == .trailing { SideMark(side: s, league: league, size: 26) }
        }
        .frame(maxWidth: .infinity, alignment: edge == .leading ? .leading : .trailing)
    }
}
