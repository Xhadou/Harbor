import HarborKit
import SwiftUI

struct HotFilter: Equatable {
    enum Window { case all, week, live }
    var window = Window.all
    var sport: String?
}

/// The events of the coming month worth a look, by what the schedule says of them (hot-events.tsx).
struct HotEventsView: View {
    let sports: SportsModel
    let nav: CardNav
    @Binding var filter: HotFilter
    let width: CGFloat

    @MainActor private static func items(_ s: SportsModel, _ f: HotFilter) -> [SportsPicks.Hot] {
        s.shown.hot.filter { h in
            guard f.sport == nil || h.group == f.sport else { return false }
            return switch f.window { case .all: true; case .week: h.game.startMs < s.now + 7 * 86_400_000; case .live: h.game.state == .live }
        }
    }
    @MainActor private static func week(_ s: SportsModel, _ items: [SportsPicks.Hot]) -> [SportsGame] {
        items.map(\.game).filter { $0.startMs < s.now + 7 * 86_400_000 }.sorted { $0.startMs < $1.startMs }
    }
    @MainActor private static func grid(_ width: CGFloat) -> GridFit { GridFit(width: width - Theme.pageInset * 2, target: 290) }
    private static func wide(_ width: CGFloat) -> Bool { width >= 900 }

    @MainActor static func lines(_ s: SportsModel, _ f: HotFilter, width: CGFloat) -> [CardNav.Line] {
        let items = items(s, f)
        return [.init(row: "lead", items: items.prefix(1).map(\.id)), .init(row: "week", items: week(s, items).map(\.id), columns: 1), .init(row: "more", items: items.dropFirst().map(\.id), columns: grid(width).columns)]
    }

    var body: some View {
        let items = Self.items(sports, filter), week = Self.week(sports, items), inner = width - Theme.pageInset * 2, g = Self.grid(width)
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 10) {
                PillPicker([(HotFilter.Window.all, tr("All highlights")), (.week, tr("Next 7 days")), (.live, tr("Live now"))], value: Binding(get: { filter.window }, set: { filter.window = $0 }))
                let have = Set(sports.shown.hot.map(\.group))
                ChoiceMenu(title: tr("All sports"), none: tr("All sports"), options: sports.data.groups.filter { have.contains($0.key) }.map { ($0.key, SportsWords.name($0)) }, value: Binding(get: { filter.sport }, set: { filter.sport = $0 }))
                Spacer(minLength: 0)
            }
            if let lead = items.first {
                if Self.wide(width) {
                    HStack(alignment: .top, spacing: 20) {
                        let w = (inner - 20) * 0.62
                        poster(lead, w, (w * 9 / 16).rounded())
                        list(week, height: (w * 9 / 16).rounded()).frame(maxWidth: .infinity)
                    }
                } else {
                    poster(lead, inner, (inner * 9 / 16).rounded())
                    list(week, height: nil)
                }
                if items.count > 1 {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(tr("More events")).font(Typeface.heading).foregroundStyle(Theme.ink)
                        Text(tr("{n} events", ["n": items.count - 1])).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                    }
                    .padding(.bottom, -8)
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(g.cell), spacing: GridFit.gap), count: g.columns), alignment: .leading, spacing: 22) {
                        ForEach(items.dropFirst()) { h in
                            CardButton(id: CardID(row: "more", item: h.id), nav: nav, press: { sports.open(h.game, from: $0) }) { lit in GameCard(sports: sports, game: h.game, width: g.cell, lit: lit) }
                                .contextMenu { GameMenu(sports: sports, game: h.game) }
                        }
                    }
                    .id("more")
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("How these events are picked")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkMuted)
                    Text(tr("Selected from available schedules using championship stages, headline fight cards, major leagues, race weekends and your followed teams. These are editorial highlights, not measured audience rankings."))
                    if sports.hot.stale || !sports.hot.failed.isEmpty { Text(tr("Some events use saved schedules. Check event details for the latest status.")) }
                }
                .font(Typeface.small).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 720, alignment: .leading)
            } else if sports.hot.pending > 0 {
                RoundedRectangle(cornerRadius: Theme.panelRadius).fill(Theme.surface).frame(height: 340).accessibilityHidden(true)
            } else {
                PageNote(symbol: "flame", title: filter.window == .live ? tr("No live highlights right now.") : tr("No events match these filters."), text: tr("Try all highlights, or explore the full sports schedule."),
                         action: filter == HotFilter() ? (tr("Explore sports"), { sports.show(.explore) }) : (tr("All highlights"), { filter = HotFilter() }))
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .animation(Motion.quick, value: filter)
    }

    private func poster(_ h: SportsPicks.Hot, _ w: CGFloat, _ height: CGFloat) -> some View {
        CardButton(id: CardID(row: "lead", item: h.id), nav: nav, press: { sports.open(h.game, from: $0) }) { lit in LeadPoster(sports: sports, hot: h, width: w, height: height, lit: lit) }
            .id("lead").contextMenu { GameMenu(sports: sports, game: h.game) }
    }

    private func list(_ games: [SportsGame], height: CGFloat?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("This week")).font(Typeface.heading).foregroundStyle(Theme.ink)
            if games.isEmpty { Text(tr("No highlights scheduled this week.")).font(Typeface.body).foregroundStyle(Theme.inkMuted) }
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(games) { g in
                        CardButton(id: CardID(row: "week", item: g.id), nav: nav, press: { sports.open(g, from: $0) }) { lit in WeekRow(sports: sports, game: g, lit: lit) }
                            .contextMenu { GameMenu(sports: sports, game: g) }
                    }
                }
                .padding(.bottom, height == nil ? 0 : 28)
            }
            .scrollIndicators(.never).scrollDisabled(height == nil)
            .mask { VStack(spacing: 0) { Color.black; if height != nil { LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 28) } } }
        }
        .frame(height: height)
        .id("week")
    }
}

private struct LeadPoster: View {
    let sports: SportsModel
    let hot: SportsPicks.Hot
    let width: CGFloat
    let height: CGFloat
    let lit: Bool
    @State private var art = SportsArt.Art()

    var body: some View {
        let g = hot.game, league = sports.data.league(tag: g.league)
        ZStack(alignment: .bottomLeading) {
            GameFace(game: g, width: width, height: height, art: art)
            LinearGradient(colors: [.black.opacity(0.85), .clear], startPoint: .bottom, endPoint: .center)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    if let league { LeagueMark(league: league, size: 22) }
                    Text(verbatim: "\(SportsWords.league(g)) · \(tr(hot.reason))").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                }
                Text(verbatim: SportsWords.title(g)).font(.system(size: CGFloat(28).fitted, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.7)
                Text(verbatim: g.state == .live ? [SportsWords.isEvent(g) ? "" : "\(g.away.score) : \(g.home.score)", g.detail].filter { !$0.isEmpty }.joined(separator: " · ") : [SportsWords.when(g, sports.days), g.context?.venue ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(Typeface.body).foregroundStyle(Theme.inkMuted).lineLimit(1)
            }
            .multilineTextAlignment(.leading).padding(20)
        }
        .frame(width: width, height: height)
        .clipShape(.rect(cornerRadius: Theme.panelRadius))
        .lift(lit, width: width * 1.6)
        .accessibilityElement(children: .combine)
        .task(id: g.id) { art = await sports.art.art(g) }
    }
}

private struct WeekRow: View {
    let sports: SportsModel
    let game: SportsGame
    let lit: Bool

    var body: some View {
        let league = sports.data.league(tag: game.league), locale = SportsWords.locale
        // A day without a time is that day everywhere.
        let ms = game.dateOnly.map { sports.days.start(of: $0.replacingOccurrences(of: "-", with: "")) + 12 * 3_600_000 } ?? game.startMs
        HStack(spacing: 12) {
            VStack(spacing: 0) {
                Text(verbatim: sports.days.format(ms, "d", locale)).font(.system(size: 17, weight: .bold)).monospacedDigit().foregroundStyle(Theme.ink)
                Text(verbatim: sports.days.format(ms, "MMM", locale)).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.inkSubtle)
            }
            .frame(width: 38)
            if SportsWords.events.contains(league?.group ?? "") { if let league { LeagueMark(league: league, size: 34).frame(width: 62) } }
            else { HStack(spacing: 6) { SideMark(side: game.away, league: league, size: 28); SideMark(side: game.home, league: league, size: 28) } }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: SportsWords.league(game)).font(Typeface.caption).foregroundStyle(Theme.inkSubtle)
                Text(verbatim: SportsWords.title(game)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).frame(height: 56)
        .background(lit ? Theme.fill : Theme.fillWell, in: .rect(cornerRadius: 10))
        .animation(Motion.quick, value: lit)
        .accessibilityElement(children: .combine)
    }
}
