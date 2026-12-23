import AppKit
import HarborKit
import SwiftUI

/// One event in full (match-detail-view.tsx, hub-event-page.tsx): who plays and how it stands, where to watch it, and what is known of it.
struct EventPage: View {
    let model: AppModel
    let sports: SportsModel
    let active: Bool
    @State private var desk: EventDesk
    @State private var watch: WatchDesk
    @State private var keys = SpotKeys()
    @State private var part = Part.overview
    @State private var width: CGFloat = 0
    @FocusState private var focused: Bool

    enum Part: String, CaseIterable, Hashable { case overview, lineups, stats, timeline, standings }

    init(model: AppModel, sports: SportsModel, game: SportsGame, around: [SportsGame], active: Bool) {
        self.model = model; self.sports = sports; self.active = active
        _desk = State(initialValue: EventDesk(sports, game, around: around))
        _watch = State(initialValue: WatchDesk(sports, game))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    if width > 0 {
                        EventStage(sports: sports, desk: desk, watch: watch, width: width) { withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { proxy.scrollTo("watching", anchor: .top) } }
                        VStack(alignment: .leading, spacing: 36) {
                            if desk.failed { trouble.transition(.opacity) }
                            if parts.count > 1 {
                                ScrollView(.horizontal) { Segments(options: parts.map { ($0, name($0)) }, picked: part) { p in withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { part = p } } }.scrollIndicators(.never).transition(.opacity)
                            }
                            content.id(shown).transition(.opacity)
                        }
                        .padding(.horizontal, Theme.pageInset).padding(.top, 28)
                    }
                }
                .padding(.bottom, 72)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onAppear { keys.moved = { id in withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { proxy.scrollTo(id) } } }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(Theme.canvas)
        .overlay(alignment: .topLeading) { BackButton(action: model.back) }
        .holdsKeys($focused, when: active, model: model)
        .spotKeys(keys, start: "main", back: model.back)
        .onAppear { sports.appear() }
        .onDisappear { sports.disappear() }
        .task(id: active) { if active { await desk.run() } }
    }

    private var inner: CGFloat { width - Theme.pageInset * 2 }
    private var shown: Part { parts.contains(part) ? part : .overview }

    private var trouble: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(desk.detail != nil ? tr("Showing saved match details.") : desk.kind == .match ? tr("Match details are not available yet.") : tr("Event details are unavailable right now.")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                if desk.detail == nil, desk.kind == .match { Text(tr("The schedule is still available. Try refreshing the match details.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
            }
            Spacer(minLength: 0)
            let again = { Task { await desk.ask() }; return () }
            Button(desk.asking ? tr("Loading match details…") : tr("Retry"), action: again).buttonStyle(PillButton()).disabled(desk.asking).spot("retry", radius: 19, press: again)
        }
    }

    // MARK: Parts

    private var parts: [Part] {
        guard desk.kind == .match else { return [.overview] }
        let d = desk.detail
        var out = [Part.overview]
        if !desk.isIndividual, d.map({ !$0.homeRoster.isEmpty || !$0.awayRoster.isEmpty }) == true || (desk.group == "football" && desk.league?.isDb == false) { out.append(.lineups) }
        if let d, !d.allStats.isEmpty || d.playerStats?.isEmpty == false || d.partnerships?.isEmpty == false { out.append(.stats) }
        if d?.events.isEmpty == false { out.append(.timeline) }
        if desk.table?.groups.isEmpty == false { out.append(.standings) }
        return out
    }
    private func name(_ p: Part) -> String {
        switch p {
        case .overview: tr("Overview")
        case .lineups: tr("Lineups")
        case .stats: tr("Match stats")
        case .timeline: tr("Timeline")
        case .standings: tr("Standings")
        }
    }

    @ViewBuilder private var content: some View {
        let open: (MatchPlayer) -> Void = { desk.open($0) }
        switch shown {
        case .overview: overview
        case .lineups:
            if desk.group == "soccer", let d = desk.detail { SoccerLineups(detail: d, width: inner, open: open) }
            else if FieldLineups.sports.contains(desk.group) { FieldLineups(sports: sports, game: desk.game, detail: desk.detail, sport: desk.group, width: inner, open: open) }
            else if let d = desk.detail {
                LazyVGrid(columns: inner >= 560 ? [GridItem(.flexible(), spacing: 16, alignment: .top), GridItem(.flexible(), alignment: .top)] : [GridItem(.flexible())], alignment: .leading, spacing: 16) {
                    if !d.homeRoster.isEmpty { RosterList(title: desk.game.home.name, players: d.homeRoster, open: open) }
                    if !d.awayRoster.isEmpty { RosterList(title: desk.game.away.name, players: d.awayRoster, open: open) }
                }
            }
        case .stats:
            if let d = desk.detail {
                VStack(alignment: .leading, spacing: 32) {
                    if !d.allStats.isEmpty { StatBars(rows: d.allStats) }
                    if d.playerStats?.isEmpty == false || d.partnerships?.isEmpty == false { EventPart(title: tr("Player statistics")) { PlayerTables(detail: d, open: open) } }
                }
            }
        case .timeline: if let d = desk.detail { MatchTimeline(detail: d, width: inner) }
        case .standings:
            if let t = desk.table { StandingsView(table: t, marked: [desk.game.home.id, desk.game.away.id], width: inner) { r in sports.open(r, league: desk.league) } }
        }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 36) {
            if ScoreTable.isUseful(desk.game, desk.group), desk.kind == .match { ScoreGrid(game: desk.game, sport: desk.group) }
            if desk.game.state != .post { WatchPanel(desk: watch, width: inner).id("watching").padding(.bottom, watch.offers ? 0 : -36) }
            if desk.isArena { EsportsMatchPart(desk: desk, width: inner) }
            if desk.kind == .event { EventContent(desk: desk, width: inner) }
            if let t = Esports.Title(league: desk.game.league), let maps = sports.data.esportsMaps[t.rawValue] { MapExplorer(model: model, title: t, maps: maps, width: inner) }
            if desk.group == "combat" || desk.detail?.homeProfile != nil || desk.detail?.awayProfile != nil { FighterTable(game: desk.game, home: desk.detail?.homeProfile, away: desk.detail?.awayProfile) }
            else if desk.group == "boxing" { BoxingRecords(game: desk.game) }
            if desk.offersOdds { OddsPart(desk: desk) }
            if let h = desk.before { EventPart(title: tr("Head to head")) { MeetingsView(result: h) } }
            if desk.game.state != .post, !desk.isArena { WhereToWatch(game: desk.game) }
        }
    }
}

// MARK: - The top

/// The two sides or the event over its picture, with the score between and what can be done with it below.
struct EventStage: View {
    let sports: SportsModel
    let desk: EventDesk
    let watch: WatchDesk
    let width: CGFloat
    let toSources: () -> Void

    var body: some View {
        let g = desk.game, h = min(max(width * 0.42, 400), 560)
        ZStack(alignment: .bottom) {
            EventArt(game: g, width: width, height: h, backdrop: desk.art.backdrop ?? desk.published?.banner)
            LinearGradient(stops: [.init(color: .black.opacity(0.35), location: 0), .init(color: .black.opacity(0.45), location: 0.45), .init(color: Theme.canvas, location: 1)], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 22) {
                if desk.kind == .match { sides(h) } else { event }
                actions
            }
            .padding(.horizontal, Theme.pageInset).padding(.bottom, 8)
        }
        .frame(width: width, height: h)
    }

    private var narrow: Bool { width < 720 }

    private var competition: some View {
        let l = desk.league, press = { if let l { sports.open(l) } }
        return Button(action: press) {
            HStack(spacing: 9) {
                if let t = desk.isArena ? Esports.Title(league: desk.game.league)?.info(sports.data) : nil { GameMark(title: t, width: 58, height: 20) } else if let l { LeagueMark(league: l, size: 26) }
                Text(verbatim: [SportsWords.league(desk.game), desk.kind == .match ? desk.game.context?.round ?? desk.published?.round ?? "" : ""].filter { !$0.isEmpty }.joined(separator: " · "))
                if l != nil { Image(systemName: "chevron.forward").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.inkMuted) }
            }
            .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1).padding(.vertical, 4).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(l == nil).spot("league", radius: 12, press: press)
    }

    private var when: some View {
        let g = desk.game
        return Text(verbatim: [SportsWords.when(g, sports.days), g.context?.venue ?? "", g.context?.court ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(Typeface.lead).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center).lineLimit(2)
    }

    private func sides(_ h: CGFloat) -> some View {
        let g = desk.game, mark = min(h * 0.27, width * 0.17)
        return VStack(spacing: 18) {
            competition
            HStack(alignment: .top, spacing: 8) {
                side(g.home, mark, desk.art.home, "home")
                middle.frame(width: min(300, width * 0.3)).padding(.top, mark * 0.14)
                side(g.away, mark, desk.art.away, "away")
            }
            when
        }
    }

    private func side(_ s: SportsSide, _ mark: CGFloat, _ art: String?, _ id: String) -> some View {
        let team = sports.team(desk.game, s), who = desk.athlete(s), squad = team ?? sports.squad(desk.game, s), go = { if let squad { sports.open(squad) } else if let who { sports.open(who, league: desk.game.league) } }
        return Button(action: go) {
            VStack(spacing: 12) {
                SideMark(side: s, league: desk.league, size: mark, logo: who.flatMap(\.image) ?? art).clipShape(.rect(cornerRadius: who == nil ? 0 : mark / 2))
                    .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
                VStack(spacing: 4) {
                    HStack(spacing: 6) {
                        if let r = s.rank { Text(verbatim: "\(r)").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkMuted) }
                        Text(verbatim: s.name).font(.system(size: narrow ? 16 : 22, weight: .bold)).foregroundStyle(desk.game.state == .post && !s.winner && (desk.game.home.winner || desk.game.away.winner) ? Theme.inkMuted : Theme.ink)
                    }
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                    if let r = s.record, !r.isEmpty { Text(verbatim: r).font(Typeface.body).monospacedDigit().foregroundStyle(Theme.inkMuted) }
                }
            }
            .frame(maxWidth: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(squad == nil && who == nil)
        .spot("side-\(id)", on: squad != nil || who != nil, press: go) { v, lit in v.scaleEffect(lit ? 1.05 : 1).animation(lit ? Motion.liftIn : Motion.liftOut, value: lit) }
        .contextMenu {
            if let team { Button(sports.favourites.has(team) ? tr("Unfollow") : tr("Follow"), systemImage: sports.favourites.has(team) ? "star.slash" : "star") { sports.change { $0.toggle(team) } } }
        }
    }

    private var middle: some View {
        let g = desk.game, blank = g.state == .pre || (g.home.score.isEmpty && g.away.score.isEmpty)
        return VStack(spacing: 6) {
            state
            if blank { Text(tr("vs")).font(.system(size: 26, weight: .semibold)).foregroundStyle(Theme.inkMuted) } else {
                HStack(spacing: 12) { Text(verbatim: g.home.score); Text(verbatim: "–").foregroundStyle(Theme.inkMuted); Text(verbatim: g.away.score) }
                    .font(.system(size: narrow ? 34 : 54, weight: .bold)).monospacedDigit().foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.35)
                    .contentTransition(.numericText()).environment(\.layoutDirection, .leftToRight)
                if let u = ScoreTable.unit(g, desk.group) { Text(tr(u)).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
            }
            if g.state != .pre, !g.detail.isEmpty { Text(verbatim: g.detail).font(Typeface.body).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center).lineLimit(2) }
        }
        .animation(Motion.quick, value: g.home.score + g.away.score)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var state: some View {
        let g = desk.game
        Group {
            if g.savedAt != nil { Text(tr("Saved scores")).foregroundStyle(Theme.inkSubtle) }
            else if g.state == .live { LiveBadge() }
            else if g.state == .post { Text(tr("Final")).foregroundStyle(Theme.inkMuted) }
            else if g.startMs > sports.now { Text(verbatim: SportsWords.soon(g.startMs, sports.now)).foregroundStyle(Theme.inkMuted) }
            else { Text(tr("Upcoming")).foregroundStyle(Theme.inkMuted) }
        }
        .font(.system(size: 13, weight: .semibold))
    }

    private var event: some View {
        VStack(spacing: 12) {
            competition
            Text(verbatim: desk.title).font(.system(size: CGFloat(narrow ? 28 : 44).fitted, weight: .bold)).foregroundStyle(Theme.ink).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.6)
            if desk.game.hasTwoSides, desk.game.context?.name.isEmpty == false, !["combat", "motorsport", "golf"].contains(desk.group) {
                HStack(spacing: 14) {
                    SideMark(side: desk.game.home, league: desk.league, size: 44)
                    Text(verbatim: desk.game.state == .pre || desk.game.home.score.isEmpty ? "\(desk.game.home.name) \(tr("vs")) \(desk.game.away.name)" : "\(desk.game.home.name)  \(desk.game.home.score) – \(desk.game.away.score)  \(desk.game.away.name)").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                    SideMark(side: desk.game.away, league: desk.league, size: 44)
                }
            }
            state
            // A race or a round has no two sides to show the state between.
            if desk.game.isLive, ["motorsport", "golf"].contains(desk.group), !desk.game.detail.isEmpty { Text(verbatim: desk.game.detail).font(.system(size: 18, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ink) }
            when
        }
        .frame(maxWidth: 900)
    }

    private var actions: some View {
        ViewThatFits(in: .horizontal) { HStack(spacing: 10) { buttons }; VStack(spacing: 10) { buttons } }.animation(Motion.quick, value: watch.selected?.id)
    }

    @ViewBuilder private var buttons: some View {
        let g = desk.game
        if g.state != .post {
            let go = { if !watch.play() { toSources() } }
            Button(action: go) { Label(watch.stream != nil || watch.selected != nil ? g.state == .pre ? tr("Preview channel") : tr("Watch") : tr("Where to watch"), systemImage: watch.stream != nil || watch.selected != nil ? "play.fill" : "tv") }
                .buttonStyle(PillButton(on: true, large: true)).spot("main", radius: 22, press: go)
        }
        if g.canRemind(sports.now) {
            let set = sports.reminder(g) != nil, go = { sports.askReminder(g) }
            Button(action: go) { Label(set ? tr("Reminder set") : tr("Remind me"), systemImage: set ? "bell.fill" : "bell").contentTransition(.symbolEffect(.replace)) }
                .buttonStyle(PillButton(large: true)).spot("remind", radius: 22, press: go)
        }
        if let page = g.officialPage {
            let go = { if let u = URL(string: page) { NSWorkspace.shared.open(u) } }
            Button(action: go) { Label(g.league == "BOXING" ? tr("Official fight card") : tr("Official event page"), systemImage: "arrow.up.forward.square") }.buttonStyle(PillButton(large: true)).spot("official", radius: 22, press: go)
        }
    }
}

// MARK: - What goes with it

/// Services that carry it, opened outside (where-to-watch.tsx).
struct WhereToWatch: View {
    let game: SportsGame

    var body: some View {
        let list = SportsData.current.watchProviders(game)
        EventPart(title: tr("Where to watch")) {
            if list.isEmpty { Text(tr("No broadcaster was listed for this event. Check the competition’s official schedule for coverage in your region.")).font(Typeface.body).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230, maximum: 340), spacing: 10)], alignment: .leading, spacing: 10) {
                ForEach(list) { w in
                    PickLine(id: "provider:\(w.id)", art: w.provider.logo, symbol: "tv", title: w.provider.name, note: w.listed ? tr("Listed broadcaster") : tr("Check event availability"), on: false, leads: true) { go(w.provider.url) }
                        .background(Theme.fillWell, in: .rect(cornerRadius: 12))
                }
            }
            if game.league == "UFC" { link(tr("Official UFC watch guide"), "https://www.ufc.com/watch") }
            if game.league == "F1" { link(tr("Find your country's F1 broadcaster"), "https://www.formula1.com/en/information/f1-broadcast-information.45y3LNsT1D6VoK0ZmX8ciJ") }
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("Subscriptions, pay-per-view and regional availability are set by each provider. Check that the event is included before purchasing."))
                Text(tr("Use streams, M3U playlists and Xtream accounts you are authorized to access. Harbor does not provide subscriptions or bypass paywalls, DRM or regional restrictions."))
            }
            .font(Typeface.small).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func go(_ a: String) { if let u = URL(string: a) { NSWorkspace.shared.open(u) } }
    private func link(_ label: String, _ address: String) -> some View { OutLink(label: label, address: address) }
}

/// Something of an event opened in the browser.
struct OutLink: View {
    let label: String
    let address: String
    /// As tall as the page's own buttons beside it.
    var large = false

    var body: some View {
        let go = { if let u = URL(string: address) { NSWorkspace.shared.open(u) } }
        Button(action: go) { Label(label, systemImage: "arrow.up.forward.square") }.buttonStyle(PillButton(large: large)).spot("out:\(address)", radius: large ? 22 : 19, press: go)
    }
}

/// What a public market makes of it, only when asked (event-odds.tsx).
struct OddsPart: View {
    let desk: EventDesk

    var body: some View {
        EventPart(title: tr("Market odds"), note: desk.oddsAt == nil ? nil : tr("Market-implied probabilities. Prices can change; this is not a prediction.")) {
            if desk.oddsAt == nil {
                Button(desk.askingOdds ? tr("Loading market odds…") : tr("Market odds"), action: desk.askOdds).buttonStyle(PillButton()).disabled(desk.askingOdds).spot("odds", radius: 19, press: desk.askOdds)
            } else {
                if let list = desk.odds {
                    if list.isEmpty { EventNote(text: tr("No matching market is available.")) }
                    ForEach(list) { m in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(verbatim: m.question).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                            ForEach(m.outcomes, id: \.name) { o in
                                HStack(spacing: 12) {
                                    Text(verbatim: o.name).lineLimit(1).frame(width: 150, alignment: .leading)
                                    GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(Theme.fill); Capsule().fill(Theme.ink).frame(width: g.size.width * o.probability) } }.frame(height: 5)
                                    Text(verbatim: o.probability.formatted(.percent.precision(.fractionLength(0)).locale(SportsWords.locale))).monospacedDigit().frame(width: 48, alignment: .trailing)
                                }
                                .font(.system(size: 13)).foregroundStyle(Theme.inkMuted)
                            }
                            OutLink(label: tr("View market"), address: m.url)
                        }
                        .slab()
                    }
                } else { EventNote(text: tr("Market data is unavailable right now.")) }
                HStack(spacing: 12) {
                    Button(tr("Hide odds"), action: desk.hideOdds).buttonStyle(PillButton()).spot("odds", radius: 19, press: desk.hideOdds)
                    if let at = desk.oddsAt { Text(tr("Fetched {time}", ["time": Date(timeIntervalSince1970: Double(at) / 1000).formatted(.dateTime.hour().minute().locale(SportsWords.locale))])).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
                }
            }
        }
    }
}

/// Two fighters side by side.
struct FighterTable: View {
    let game: SportsGame
    let home: FighterProfile?
    let away: FighterProfile?

    var body: some View {
        EventPart(title: tr("Overview")) {
            VStack(spacing: 0) {
                HStack {
                    Text(verbatim: game.home.name).frame(maxWidth: .infinity, alignment: .leading)
                    Text(verbatim: game.away.name).multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).padding(.bottom, 6)
                row(tr("Overall Record"), game.home.record ?? "", game.away.record ?? "")
                row(tr("Age"), home?.age ?? "", away?.age ?? "")
                row(tr("Height"), home?.height ?? "", away?.height ?? "")
                row(tr("Weight"), home?.weight ?? "", away?.weight ?? "")
                row(tr("Reach"), home?.reach ?? "", away?.reach ?? "")
                row(tr("Stance"), home?.stance ?? "", away?.stance ?? "")
            }
            .slab()
            if home == nil, away == nil { EventNote(text: tr("Profile details not available.")) }
        }
    }

    @ViewBuilder private func row(_ label: String, _ a: String, _ b: String) -> some View {
        if !a.isEmpty || !b.isEmpty {
            HStack {
                Text(verbatim: a.isEmpty ? "–" : a).frame(maxWidth: .infinity, alignment: .leading)
                Text(label).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                Text(verbatim: b.isEmpty ? "–" : b).frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ink).frame(minHeight: 34).accessibilityElement(children: .combine)
        }
    }
}

/// What a promoter says of the two boxers (boxing-event-details.tsx).
struct BoxingRecords: View {
    let game: SportsGame

    var body: some View {
        let both = [game.home, game.away].filter { !$0.name.isEmpty }
        EventPart(title: tr("Overall Record")) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 16, alignment: .top)], spacing: 16) {
                ForEach(both, id: \.name) { s in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(verbatim: s.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                        if let r = BoxingRecord.parse(s.record) {
                            HStack(alignment: .top) {
                                ForEach(r, id: \.key) { k, v in
                                    VStack(alignment: .leading, spacing: 2) { Text(verbatim: v).font(.system(size: 22, weight: .bold)).monospacedDigit().foregroundStyle(Theme.ink); Text(tr(k)).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
                                        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                                }
                            }
                        } else { Text(verbatim: s.record?.isEmpty == false ? s.record! : tr("sports.boxing.tba")).font(Typeface.body).foregroundStyle(Theme.inkMuted) }
                    }
                    .slab()
                }
            }
        }
    }
}
