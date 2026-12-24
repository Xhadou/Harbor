import HarborKit
import SwiftUI

private struct Drift: Equatable { var count: Int, still: Bool }

/// Matches on now and soon, on Live TV's first page for whoever has Sports (live-home/sports/sports-marquee.tsx).
struct LiveSportsRow: View {
    static let row = "matches"
    let model: AppModel
    let sports: SportsModel
    let nav: CardNav
    let cell: CGFloat
    /// The page is in front, so the row may move on by itself.
    var front = true
    @State private var rest = MatchRest()
    @State private var turn = 0
    @State private var over = false
    @State private var peek: CGFloat = 200
    @State private var sheet: Sheet?
    @Environment(\.windowWidth) private var windowWidth
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Sheet: String, Identifiable { case leagues, tennis; var id: String { rawValue } }
    private static let tennis: Set<String> = ["TENNIS", "TENNIS_WTA"]
    private var hasTennis: Bool { picked.map(Self.tennis.contains) ?? sports.aheadLeagues.contains { Self.tennis.contains($0.key) } }

    /// The one league looked at, as long as it is still among those chosen.
    private var picked: String? { sports.aheadLeagues.contains { $0.key == sports.aheadLeague } ? sports.aheadLeague : nil }

    var body: some View {
        let height = GameCard.height(cell), games = sports.ahead, live = games?.count(where: \.isLive) ?? 0, leagues = sports.aheadLeagues
        VStack(alignment: .leading, spacing: 14) {
            RowHeading(title: tr("Live & Upcoming"), kicker: live > 0 ? tr("{n} LIVE", ["n": live]) : nil, all: { model.goTo(.sports) }, over: (nav, Self.row))
                .environment(\.rowTools, AnyView(HStack(spacing: 18) {
                    if hasTennis { QuietButton(title: tr("Tournaments"), symbol: "trophy") { sheet = .tennis }.transition(.opacity) }
                    QuietButton(title: tr("sports.customize"), symbol: "slider.horizontal.3") { sheet = .leagues }
                }
                .padding(.trailing, 10)))
            if leagues.count > 1 {
                PillLine(picked: picked ?? "all") {
                    SportPill(label: tr("All"), symbol: nil, on: picked == nil) { sports.pick(ahead: nil) }.id("all")
                    ForEach(leagues, id: \.key) { l in SportPill(label: SportsWords.name(l), symbol: nil, league: l, on: picked == l.key) { sports.pick(ahead: l.key) }.id(l.key) }
                }
            }
            ZStack(alignment: .topLeading) {
                if let games, !games.isEmpty {
                    Strip(row: Self.row, items: games, nav: nav, cell: cell, height: height, turn: turn) { g, rect in rest.hide(); sports.open(g, from: rect) } card: { g, _, lit in
                        GameCard(sports: sports, game: g, width: cell, lit: lit).panelMenu { GameMenu(sports: sports, game: g) }
                            .anchorPreference(key: MatchSpot.self, value: .bounds) { rest.shown?.game.id == g.id ? $0 : nil }
                            .onChange(of: lit) { _, on in rest.over(g, on, sports) }
                    }
                    .onHover { over = $0 }
                    .task(id: Drift(count: games.count, still: over || !front || reduceMotion || sheet != nil || rest.shown != nil)) {
                        guard games.count > 3, !over, front, !reduceMotion, sheet == nil, rest.shown == nil else { return }
                        while (try? await Task.sleep(for: .seconds(6))) != nil { if !nav.someLit.on { turn += 1 } }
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
        // Over the card it is of, never past the window's sides.
        .overlayPreferenceValue(MatchSpot.self) { spot in
            GeometryReader { g in
                if let spot, let shown = rest.shown {
                    let r = g[spot], half = MatchPeek.width / 2
                    // Under the card where the page has scrolled the room above it away.
                    let above = g.frame(in: .scrollView(axis: .vertical)).minY + r.minY > peek + 16
                    MatchPeek(shown: shown)
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { peek = $0 }
                        .frame(maxHeight: .infinity, alignment: above ? .bottom : .top)
                        .frame(width: MatchPeek.width, height: 400)
                        .position(x: min(max(r.midX, half + 12), max(half + 12, g.size.width - half - 12)), y: above ? r.minY - 212 : r.maxY + 212)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8)))
                }
            }
            .allowsHitTesting(false)
        }
        .zIndex(1)
        .sheet(item: $sheet) { s in
            let room = CGSize(width: windowWidth, height: PlayerModel.window?.contentView?.bounds.height ?? 760)
            Group { switch s { case .leagues: LiveSportsPick(sports: sports, room: room); case .tennis: TennisCupsView(sports: sports, room: room) } }.panelHost()
        }
        .onDisappear { rest.hide() }
        .id(Self.row)
        .task(id: [sports.aheadLeague ?? ""] + sports.selected) { await sports.watchAhead() }
    }
}

/// In the row's place while the Sports notice wasn't answered: its sources aren't asked before.
struct LiveSportsInvite: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            RowHeading(title: tr("Live & Upcoming"))
            HStack(spacing: 14) {
                Image(systemName: "sportscourt").font(.system(size: 17)).foregroundStyle(Theme.inkMuted)
                Text(tr("Scores and matches of the sports you follow stand here once you have read the Sports notice.")).font(Typeface.body).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button(tr("Review Sports notice")) { model.goTo(.sports) }.buttonStyle(PillButton(large: true))
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            .background(Theme.fillWell, in: .rect(cornerRadius: Theme.panelRadius))
            .padding(.horizontal, Theme.pageInset)
        }
    }
}
