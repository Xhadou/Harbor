import HarborKit
import SwiftUI

/// An event as a card: the two sides over their sport's picture, or the event's own picture, and the words under it (hub-cards.tsx).
struct GameCard: View {
    let sports: SportsModel
    let game: SportsGame
    let width: CGFloat
    let lit: Bool
    @State private var art = SportsArt.Art()

    nonisolated static let words: CGFloat = 82
    nonisolated static func picture(_ width: CGFloat) -> CGFloat { (width * 9 / 16).rounded() }
    nonisolated static func height(_ width: CGFloat) -> CGFloat { picture(width) + 8 + words }

    var body: some View {
        let h = Self.picture(width), event = SportsWords.isEvent(game), rows = SportsPicks.context(game, now: sports.now)
        VStack(alignment: .leading, spacing: 8) {
            GameFace(game: game, width: width, height: h, art: art)
                .clipShape(.rect(cornerRadius: Theme.cardRadius))
                .lift(lit, width: width)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: SportsWords.title(game)).font(Typeface.cardTitle).foregroundStyle(Theme.ink)
                HStack(spacing: 5) {
                    Text(verbatim: SportsWords.league(game))
                    let note = game.isLive || game.state == .post ? game.detail : SportsWords.when(game, sports.days, short: true)
                    if !note.isEmpty {
                        Text(verbatim: "·")
                        Text(verbatim: note).layoutPriority(1)
                    }
                }
                .font(Typeface.cardCaption).foregroundStyle(Theme.inkMuted)
                Group {
                    if event, !game.away.name.isEmpty { Text(verbatim: "\(game.home.name) · \(game.away.name)") }
                    // Where and which round on one line, who shows it on the next.
                    let places = rows.filter { $0.kind != .broadcast }, shows = rows.filter { $0.kind == .broadcast }
                    if !places.isEmpty { HStack(spacing: 9) { ForEach(places, id: \.kind) { part($0) } } }
                    ForEach(shows, id: \.kind) { part($0) }
                }
                .font(Typeface.small).foregroundStyle(Theme.inkSubtle)
            }
            .lineLimit(1)
            .frame(width: width, height: Self.words, alignment: .topLeading)
            .belowLift(lit, width: width, height: h)
        }
        .frame(width: width, alignment: .leading)
        .accessibilityElement(children: .combine)
        .task(id: SportsArt.key(game)) { if event || game.league == "UFC" { art = await sports.art.art(game) } }
    }

    private func part(_ r: SportsPicks.ContextRow) -> some View {
        let (symbol, name) = switch r.kind {
        case .stage: ("trophy", tr("Round"))
        case .venue: ("mappin", tr("Venue"))
        case .broadcast: ("tv", tr("Where to watch"))
        case .start: ("clock", "")
        }
        return HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 9.5, weight: .medium)).accessibilityLabel(name)
            Text(verbatim: r.ms.map { SportsWords.soon($0, sports.now) } ?? r.text)
        }
        .layoutPriority(r.kind == .stage ? 1 : 0)
    }
}

/// The picture of an event: its own, or its sport's with both sides' marks and the score on it.
struct GameFace: View {
    let game: SportsGame
    let width: CGFloat
    let height: CGFloat
    var art = SportsArt.Art()

    var body: some View {
        let league = SportsData.current.league(tag: game.league), event = SportsWords.isEvent(game), fight = ["combat", "boxing"].contains(league?.group ?? "")
        let own = game.artwork ?? game.poster, mark = (height * 0.36).rounded()
        ZStack {
            EventArt(game: game, width: width, height: height, backdrop: art.backdrop)
            LinearGradient(colors: [.black.opacity(own == nil ? 0.5 : 0.1), .black.opacity(own == nil ? 0.62 : 0.5)], startPoint: .top, endPoint: .bottom)
            if own == nil {
                if event, !fight || (game.home.logo.isEmpty && art.home == nil && game.away.logo.isEmpty && art.away == nil) {
                    SideMark(side: SportsSide(logo: RacingVenues.venue(of: game)?.logo ?? ""), league: league, size: mark * 1.5)
                } else {
                    HStack(spacing: 0) {
                        sided(game.away, SideMark(side: game.away, league: league, size: mark * (fight ? 1.5 : 1), logo: art.away))
                        middle.frame(width: width * 0.3)
                        sided(game.home, SideMark(side: game.home, league: league, size: mark * (fight ? 1.5 : 1), logo: art.home))
                    }
                    .padding(.horizontal, width * 0.04)
                }
            }
        }
        .frame(width: width, height: height)
        .overlay(alignment: .topLeading) { GameState(game: game).font(.system(size: 11, weight: .semibold)).padding(10) }
        .overlay(alignment: .bottom) { if own == nil { SetLine(game: game).padding(.bottom, 9) } }
    }

    /// A side's mark, and under it the matches it has won and lost.
    private func sided(_ side: SportsSide, _ mark: some View) -> some View {
        mark.overlay(alignment: .bottom) {
            if let r = side.record, !r.isEmpty, height > 110 {
                Text(verbatim: r).font(.system(size: 10.5, weight: .medium)).monospacedDigit().foregroundStyle(Theme.inkMuted).lineLimit(1).fixedSize().offset(y: 17)
                    .accessibilityLabel(Text(verbatim: "\(tr("Overall Record")): \(r)"))
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var middle: some View {
        if game.state == .pre || (game.home.score.isEmpty && game.away.score.isEmpty) {
            Text(tr("vs")).font(.system(size: height * 0.1, weight: .semibold)).foregroundStyle(Theme.inkMuted)
        } else {
            Text(verbatim: "\(game.away.score) – \(game.home.score)").font(.system(size: height * 0.17, weight: .bold)).monospacedDigit().foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.4)
                .contentTransition(.numericText())
        }
    }
}

/// Set by set, with the tie-breaks, who serves, and the points of the game that is on.
struct SetLine: View {
    let game: SportsGame

    var body: some View {
        let a = game.away, b = game.home, n = max(a.periods?.count ?? 0, b.periods?.count ?? 0)
        if SportsWords.sets.contains(SportsData.current.group(ofTag: game.league)), n > 0 {
            HStack(spacing: 9) {
                if a.serving == true { ball }
                ForEach(0..<n, id: \.self) { i in
                    HStack(alignment: .top, spacing: 1) { figure(a.periods, i); Text(verbatim: "–").foregroundStyle(Theme.inkSubtle); figure(b.periods, i) }
                }
                if let x = a.currentPoint, let y = b.currentPoint { Text(verbatim: "\(x) : \(y)").foregroundStyle(Theme.inkMuted) }
                if b.serving == true { ball }
            }
            .font(.system(size: 12, weight: .semibold)).monospacedDigit().lineLimit(1).fixedSize()
            .accessibilityElement(children: .combine)
        }
    }

    private var ball: some View { Circle().fill(Color(hex: 0xC8E64C)).frame(width: 6, height: 6).accessibilityLabel(tr("Serving")) }

    @ViewBuilder private func figure(_ all: [SportsSide.Period]?, _ i: Int) -> some View {
        if let all, i < all.count { let p = all[i]
            Text(verbatim: p.value).foregroundStyle(p.winner == true ? Theme.ink : Theme.inkMuted)
            if let t = p.tiebreak, !t.isEmpty { Text(verbatim: t).font(.system(size: 8, weight: .semibold)).foregroundStyle(Theme.inkMuted) }
        }
    }
}

/// A named row of events.
struct GameRow: View {
    let sports: SportsModel
    let nav: CardNav
    let id: String
    let title: String
    var note: String?
    let games: [SportsGame]
    let sizes: CardSizes
    var first = false

    var body: some View {
        if !games.isEmpty {
            let height = GameCard.height(sizes.wide)
            RowSlot(id: id, height: height + 22 + CardSizes.headGap, first: first) {
                VStack(alignment: .leading, spacing: CardSizes.headGap) {
                    RowHeading(title: title, kicker: note)
                    Strip(row: id, items: Array(games.prefix(36)), nav: nav, cell: sizes.wide, height: height) { g, rect in sports.open(g, from: rect) } card: { g, _, lit in
                        GameCard(sports: sports, game: g, width: sizes.wide, lit: lit).panelMenu { GameMenu(sports: sports, game: g) }
                    }
                }
            }
            .transition(.opacity)
        }
    }
}

/// What a right click on an event offers.
struct GameMenu: View {
    let sports: SportsModel
    let game: SportsGame

    var body: some View {
        Button(tr("Match center"), systemImage: "sportscourt") { sports.open(game) }
        if game.canRemind(sports.now) {
            let set = sports.reminder(game) != nil
            Button(tr(set ? "Reminder set" : "Remind me"), systemImage: set ? "bell.fill" : "bell") { sports.askReminder(game) }
        }
        ForEach([game.away, game.home].compactMap { sports.team(game, $0) ?? sports.squad(game, $0) }) { t in
            PanelRule()
            Button { sports.open(t) } label: { Text(verbatim: t.name) }
            Button(sports.favourites.has(t) ? tr("Unfollow") : tr("Follow"), systemImage: sports.favourites.has(t) ? "star.slash" : "star") { sports.change { $0.toggle(t) } }
        }
    }
}

extension SportsGame {
    /// Only what has a published start still to come.
    func canRemind(_ now: Int) -> Bool { dateOnly == nil && state == .pre && startMs > now }
}

/// What the page puts first, one after another every nine seconds unless it is looked at (hub-carousel.tsx).
struct SportsHero: View {
    let sports: SportsModel
    let games: [SportsGame]
    let nav: CardNav
    let width: CGFloat
    let still: Bool
    @State private var at: String?
    @State private var over = false
    @State private var paused = false
    @State private var art: [String: SportsArt.Art] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let row = "hero", picks = "picks"
    private var height: CGFloat { min(max(width * 0.36, 300), 460) }

    var body: some View {
        let i = games.firstIndex { $0.id == at } ?? 0, game = games[i]
        VStack(alignment: .leading, spacing: 14) {
            CardButton(id: CardID(row: Self.row, item: "open"), nav: nav, press: { sports.open(game, from: $0) }) { lit in
                HeroFace(sports: sports, game: game, art: art[game.id] ?? .init(), width: width, height: height).id(game.id).transition(.opacity)
                    .frame(width: width, height: height)
                    .clipShape(.rect(cornerRadius: Theme.panelRadius))
                    .lift(lit, width: width * 2.4)
            }
            .id(Self.row)
            .panelMenu { GameMenu(sports: sports, game: game) }
            .overlay(alignment: .bottomTrailing) {
                if games.count > 1 {
                    HStack(spacing: 6) {
                        arrow("chevron.backward", tr("Previous featured event")) { step(-1) }
                        arrow(paused ? "play.fill" : "pause.fill", tr(paused ? "Play carousel" : "Pause carousel")) { paused.toggle() }
                        arrow("chevron.forward", tr("Next featured event")) { step(1) }
                    }
                    .padding(18)
                }
            }
            if games.count > 1 {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(games) { g in
                                CardButton(id: CardID(row: Self.picks, item: g.id), nav: nav, press: { _ in show(g.id) }) { lit in HeroPick(game: g, on: g.id == game.id, lit: lit) }
                            }
                        }
                        .padding(.vertical, 8)
                    }
                    .scrollIndicators(.never).scrollClipDisabled()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in proxy.scrollTo(game.id, anchor: .center) }
                    .padding(.vertical, -8)
                }
                .id(Self.picks)
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .onHover { over = $0 }
        .task(id: Turn(ids: games.map(\.id), at: game.id, still: still || over || paused || reduceMotion)) {
            if art[game.id] == nil { let a = await sports.art.art(game); withAnimation(Motion.quick) { art[game.id] = a } }
            guard !still, !over, !paused, !reduceMotion, games.count > 1, (try? await Task.sleep(for: .seconds(9))) != nil else { return }
            step(1)
        }
    }

    private struct Turn: Equatable { var ids: [String], at: String, still: Bool }

    private func step(_ n: Int) {
        let i = games.firstIndex { $0.id == at } ?? 0
        show(games[(i + n + games.count) % games.count].id)
    }
    private func show(_ id: String) { withAnimation(reduceMotion ? Motion.reduced : .easeInOut(duration: 0.6)) { at = id } }

    private func arrow(_ symbol: String, _ name: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 30, height: 30).background(.black.opacity(0.45), in: .circle).contentShape(Circle())
        }
        .buttonStyle(.plain).help(name).accessibilityLabel(name)
    }
}

private struct HeroFace: View {
    let sports: SportsModel
    let game: SportsGame
    let art: SportsArt.Art
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let league = sports.data.league(tag: game.league), own = game.artwork ?? game.poster, race = ["motorsport", "golf"].contains(league?.group ?? "")
        let mark = min(height * 0.36, width * 0.15), named = !(game.context?.name ?? "").isEmpty
        ZStack(alignment: .leading) {
            EventArt(game: game, width: width, height: height, backdrop: art.backdrop)
            LinearGradient(stops: [.init(color: .black.opacity(0.84), location: 0), .init(color: .black.opacity(0.55), location: 0.5), .init(color: .black.opacity(own == nil ? 0.3 : 0), location: 1)], startPoint: .leading, endPoint: .trailing).flipsForRightToLeftLayoutDirection(true)
            LinearGradient(colors: [.black.opacity(0.5), .clear], startPoint: .bottom, endPoint: .center)
            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        if game.isLive { LiveBadge() } else { Text(tr("On the radar")).foregroundStyle(Theme.inkMuted) }
                        if let league { LeagueMark(league: league, size: 24) }
                        Text(verbatim: SportsWords.league(game)).foregroundStyle(Theme.ink)
                    }
                    .font(.system(size: 13, weight: .semibold))
                    Group {
                        if named { Text(verbatim: game.context!.name).lineLimit(3) } else {
                            VStack(alignment: .leading, spacing: 0) { Text(verbatim: game.away.name); Text(verbatim: "\(tr("vs")) \(game.home.name)") }.lineLimit(2)
                        }
                    }
                    .font(.system(size: CGFloat(40).fitted, weight: .bold)).foregroundStyle(Theme.ink).minimumScaleFactor(0.55)
                    Text(verbatim: [SportsWords.when(game, sports.days), game.context?.venue ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(Typeface.lead).foregroundStyle(Theme.inkMuted).lineLimit(2)
                    HStack(spacing: 8) {
                        Text(tr("Explore event")).font(.system(size: 13, weight: .semibold)).foregroundStyle(.black).padding(.horizontal, 18).frame(height: 36).background(Theme.ink, in: .capsule)
                        if game.savedAt != nil { Text(tr("Saved schedule")).font(Typeface.small).foregroundStyle(Theme.inkMuted) }
                    }
                    .padding(.top, 6)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if own == nil {
                    VStack(spacing: 14) {
                        if race || (named && game.away.name.isEmpty) {
                            SideMark(side: SportsSide(logo: RacingVenues.venue(of: game)?.logo ?? ""), league: league, size: mark * 1.5)
                        } else {
                            HStack(spacing: mark * 0.24) {
                                SideMark(side: game.away, league: league, size: mark, logo: art.away)
                                SideMark(side: game.home, league: league, size: mark, logo: art.home)
                            }
                            if game.state != .pre { Text(verbatim: "\(game.away.score) – \(game.home.score)").font(.system(size: 34, weight: .bold)).monospacedDigit().foregroundStyle(Theme.ink).contentTransition(.numericText()) }
                        }
                    }
                    .fixedSize()
                }
            }
            .padding(.horizontal, CGFloat(36).fitted).padding(.vertical, 30)
        }
        .frame(width: width, height: height)
        .accessibilityElement(children: .combine)
    }
}

private struct HeroPick: View {
    let game: SportsGame
    let on: Bool
    let lit: Bool

    var body: some View {
        let league = SportsData.current.league(tag: game.league)
        HStack(spacing: 9) {
            if game.home.logo.isEmpty && game.away.logo.isEmpty { SideMark(side: SportsSide(), league: league, size: 24) }
            else { HStack(spacing: 3) { SideMark(side: game.away, league: league, size: 22); SideMark(side: game.home, league: league, size: 22) } }
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: game.isLive ? tr("Live now") : game.league).font(.system(size: 10.5, weight: .medium)).foregroundStyle(game.isLive ? Theme.danger : Theme.inkSubtle)
                Text(verbatim: game.context?.name.isEmpty == false ? game.context!.name : [game.away.abbr.isEmpty ? game.away.name : game.away.abbr, game.home.abbr.isEmpty ? game.home.name : game.home.abbr].joined(separator: " · "))
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(on ? Theme.ink : Theme.inkMuted)
            }
            .lineLimit(1).frame(maxWidth: 170, alignment: .leading)
        }
        .padding(.horizontal, 12).frame(height: 44)
        .background(on ? Theme.fill : Theme.fillWell, in: .rect(cornerRadius: 12))
        .lift(lit, width: 180)
        .animation(Motion.quick, value: on)
    }
}
