import HarborKit
import SwiftUI

/// Matches on now and soon, on Live TV's first page for whoever has Sports (live-home/sports/sports-marquee.tsx).
struct LiveSportsRow: View {
    static let row = "matches"
    let model: AppModel
    let sports: SportsModel
    let nav: CardNav
    let cell: CGFloat

    /// The one league looked at, as long as it is still among those chosen.
    private var picked: String? { sports.aheadLeagues.contains { $0.key == sports.aheadLeague } ? sports.aheadLeague : nil }

    var body: some View {
        let height = GameCard.height(cell), games = sports.ahead, live = games?.count(where: \.isLive) ?? 0, leagues = sports.aheadLeagues
        VStack(alignment: .leading, spacing: 14) {
            RowHeading(title: tr("Live & Upcoming"), kicker: live > 0 ? tr("{n} LIVE", ["n": live]) : nil, all: { model.goTo(.sports) }, over: (nav, Self.row))
            if leagues.count > 1 {
                PillLine(picked: picked ?? "all") {
                    SportPill(label: tr("All"), symbol: nil, on: picked == nil) { sports.pick(ahead: nil) }.id("all")
                    ForEach(leagues, id: \.key) { l in SportPill(label: SportsWords.name(l), symbol: nil, league: l, on: picked == l.key) { sports.pick(ahead: l.key) }.id(l.key) }
                }
            }
            ZStack(alignment: .topLeading) {
                if let games, !games.isEmpty {
                    Strip(row: Self.row, items: games, nav: nav, cell: cell, height: height) { g, rect in sports.open(g, from: rect) } card: { g, _, lit in
                        GameCard(sports: sports, game: g, width: cell, lit: lit).contextMenu { GameMenu(sports: sports, game: g) }
                    }
                    .id(sports.aheadLeague).transition(.opacity)
                } else if games == nil {
                    HStack(spacing: Theme.rowGap) { ForEach(0..<8, id: \.self) { _ in RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.surface).frame(width: cell, height: GameCard.picture(cell)) } }
                        .padding(.horizontal, Theme.pageInset).frame(minWidth: 0, maxWidth: .infinity, alignment: .leading).frame(height: height, alignment: .top).clipped()
                        .accessibilityHidden(true).transition(.opacity)
                } else {
                    Text(tr("No live or upcoming games right now.")).font(Typeface.body).foregroundStyle(Theme.inkSubtle)
                        .padding(.horizontal, Theme.pageInset).frame(height: 40).transition(.opacity)
                }
            }
        }
        .id(Self.row)
        .task(id: [sports.aheadLeague ?? ""] + sports.selected) { await sports.watchAhead() }
    }
}
