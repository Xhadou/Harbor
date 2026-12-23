import HarborKit
import SwiftUI

/// One part of an event's page, under its heading.
struct EventPart<Content: View>: View {
    let title: String
    var note: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink)
                if let note, !note.isEmpty { Text(note).font(Typeface.small).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true) }
            }
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A quiet ground for figures.
struct Slab: ViewModifier {
    var padding: CGFloat = 18
    func body(content: Content) -> some View {
        content.padding(padding).frame(maxWidth: .infinity, alignment: .leading).background(Theme.fillWell, in: .rect(cornerRadius: Theme.panelRadius))
    }
}
extension View { func slab(_ padding: CGFloat = 18) -> some View { modifier(Slab(padding: padding)) } }

/// Loading, or that there is nothing.
struct EventNote: View {
    let text: String
    var busy = false

    var body: some View {
        HStack(spacing: 10) {
            if busy { ProgressView().controlSize(.small) }
            Text(text).font(Typeface.body).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
        }
        .frame(minHeight: 28)
    }
}

/// Both sides' figures against each other (match-panel.tsx).
struct StatBars: View {
    let rows: [MatchStatRow]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 32)], spacing: 16) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                let s = MatchWords.share(r)
                VStack(spacing: 7) {
                    HStack {
                        Text(verbatim: r.homeValue.isEmpty ? "0" : r.homeValue).foregroundStyle(s.home >= s.away ? Theme.ink : Theme.inkMuted)
                        Spacer(minLength: 8)
                        Text(MatchWords.stat(r.label).map { tr($0) } ?? r.label).font(.system(size: 12.5)).foregroundStyle(Theme.inkMuted).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(verbatim: r.awayValue.isEmpty ? "0" : r.awayValue).foregroundStyle(s.away >= s.home ? Theme.ink : Theme.inkMuted)
                    }
                    .font(.system(size: 14, weight: .semibold)).monospacedDigit()
                    ShareBar(home: s.home, away: s.away)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .slab()
        .animation(Motion.quick, value: rows)
    }
}

/// Grows from the middle to where the two stand.
private struct ShareBar: View {
    let home: Double
    let away: Double
    @State private var grown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            HStack(spacing: 3) {
                Capsule().fill(home >= away ? Theme.ink : Theme.inkSubtle).frame(width: max(0, (g.size.width - 3) * (grown ? home : 0.5)))
                Capsule().fill(away >= home ? Theme.ink : Theme.inkSubtle)
            }
        }
        .frame(height: 5)
        .onAppear { withAnimation(Motion.pick(.easeOut(duration: 0.7), reduce: reduceMotion)) { grown = true } }
    }
}

/// What happened, one side's to the left, the other's to the right.
struct MatchTimeline: View {
    let detail: MatchDetail
    let width: CGFloat

    var body: some View {
        let sided = width > 620
        LazyVStack(spacing: sided ? 8 : 12) {
            ForEach(Array(detail.events.enumerated()), id: \.offset) { _, e in
                let side = PitchSide.side(of: e, detail)
                if sided {
                    HStack(spacing: 14) {
                        Group { if side == "home" { line(e, trailing: true) } else { Color.clear.frame(height: 1) } }.frame(maxWidth: .infinity, alignment: .trailing)
                        minute(e)
                        Group { if side != "home" { line(e, trailing: false) } else { Color.clear.frame(height: 1) } }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    HStack(alignment: .top, spacing: 12) { minute(e); line(e, trailing: false); Spacer(minLength: 0) }
                }
            }
        }
        .slab()
    }

    private func minute(_ e: MatchEvent) -> some View {
        Text(verbatim: e.time.isEmpty ? "–" : e.time).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ink)
            .padding(.horizontal, 8).frame(minWidth: 46, minHeight: 24).background(Theme.fill, in: .capsule)
    }

    private func line(_ e: MatchEvent, trailing: Bool) -> some View {
        HStack(spacing: 9) {
            if !trailing { EventMark(event: e) }
            VStack(alignment: trailing ? .trailing : .leading, spacing: 2) {
                Text(verbatim: e.participantName?.isEmpty == false ? e.participantName! : e.text).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                if e.participantName?.isEmpty == false, !e.text.isEmpty { Text(verbatim: e.text).font(Typeface.small).foregroundStyle(Theme.inkMuted) }
            }
            .multilineTextAlignment(trailing ? .trailing : .leading).fixedSize(horizontal: false, vertical: true)
            if trailing { EventMark(event: e) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The kind of thing that happened (play-event-icon.tsx).
struct EventMark: View {
    let event: MatchEvent
    var size: CGFloat = 14

    var body: some View {
        let kind = SportsLineups.play(event)
        Group {
            switch kind {
            case "yellow_card": RoundedRectangle(cornerRadius: 1.5).fill(Color(red: 0.96, green: 0.8, blue: 0.25)).frame(width: size * 0.62, height: size * 0.86)
            case "red_card": RoundedRectangle(cornerRadius: 1.5).fill(Theme.danger).frame(width: size * 0.62, height: size * 0.86)
            default: Image(systemName: Self.symbol(kind)).font(.system(size: size, weight: .medium)).foregroundStyle(Theme.inkMuted)
            }
        }
        .frame(width: size + 6, height: size + 6)
        .accessibilityHidden(true)
    }

    static func symbol(_ kind: String) -> String {
        switch kind {
        case "goal": "soccerball"
        case "substitution": "arrow.left.arrow.right"
        case "touchdown", "score": "plus.circle"
        case "kick": "figure.australian.football"
        case "interception", "fumble": "arrow.uturn.backward"
        case "sack", "incomplete": "xmark"
        case "pass": "arrow.up.forward"
        case "run": "figure.run"
        case "penalty": "flag"
        case "timeout": "pause.circle"
        case "homerun": "baseball"
        case "strikeout": "k.circle"
        case "three": "3.circle"
        case "save": "hand.raised"
        case "finish": "flag.checkered"
        case "period": "clock"
        case "play": "play"
        default: "circle.fill"
        }
    }
}

/// How the two did against each other before.
struct MeetingsView: View {
    let result: HeadToHead

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                figure("\(result.played)", tr("Meetings"))
                figure("\(result.aWins)", result.teamA.abbr.isEmpty ? result.teamA.name : result.teamA.abbr)
                figure("\(result.draws)", tr("Draws"))
                figure("\(result.bWins)", result.teamB.abbr.isEmpty ? result.teamB.name : result.teamB.abbr)
                figure("\(plain(result.aScored)) – \(plain(result.bScored))", tr("Goals"))
            }
            ForEach(result.meetings.prefix(6)) { m in
                Rectangle().fill(Theme.fillWell).frame(height: 1)
                HStack(spacing: 12) {
                    Text(verbatim: m.startMs > 0 ? Date(timeIntervalSince1970: Double(m.startMs) / 1000).formatted(.dateTime.day().month(.abbreviated).year().locale(SportsWords.locale)) : m.season).foregroundStyle(Theme.inkMuted)
                    Spacer()
                    Text(verbatim: "\(m.home.abbr.isEmpty ? m.home.name : m.home.abbr) \(m.home.score) – \(m.away.score) \(m.away.abbr.isEmpty ? m.away.name : m.away.abbr)").fontWeight(.semibold).monospacedDigit().foregroundStyle(Theme.ink).environment(\.layoutDirection, .leftToRight)
                }
                .font(.system(size: 13)).lineLimit(1)
            }
        }
        .slab()
    }

    private func plain(_ d: Double) -> String { d == d.rounded() ? String(Int(d)) : String(d) }
    private func figure(_ value: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Text(verbatim: value).font(.system(size: 22, weight: .bold)).monospacedDigit().foregroundStyle(Theme.ink)
            Text(verbatim: label).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
        }
        .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

/// A competition's table, a group at a time (standings-panel.tsx).
struct StandingsView: View {
    let table: SportsStandings
    /// The sides whose match this is.
    var marked: Set<String> = []
    let width: CGFloat
    var open: ((SportsStandings.Row) -> Void)?
    @State private var picked: String?

    var body: some View {
        let group = table.groups.first { $0.id == picked } ?? marked.sorted().lazy.compactMap { table.row(of: $0)?.group }.first ?? table.groups.first
        if let group {
            let heads = SportsStandings.headings(table.sport, group.rows), cell: CGFloat = width < 560 ? 34 : 46
            VStack(alignment: .leading, spacing: 12) {
                if table.groups.count > 1 {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(table.groups) { g in
                                let press = { withAnimation(Motion.quick) { picked = g.id } }
                                Button(g.name, action: press).buttonStyle(PillButton(on: g.id == group.id)).spot("group:\(g.id)", radius: 19, press: press)
                            }
                        }
                    }
                    .scrollIndicators(.never).scrollClipDisabled()
                }
                LazyVStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Text(verbatim: "#").frame(width: 34, alignment: .leading)
                        Spacer(minLength: 0)
                        ForEach(heads) { h in Text(tr(h.label)).frame(width: h.wide ? cell + 12 : cell, alignment: .trailing) }
                    }
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.inkSubtle).padding(.horizontal, 14).frame(height: 34)
                    ForEach(group.rows) { r in
                        let own = marked.contains(r.teamId)
                        StandingsRow(on: own, id: "row:\(r.id)", press: open.map { go in { go(r) } }) {
                            HStack(spacing: 0) {
                                Text(verbatim: "\(r.rank)").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(own ? Theme.ink : Theme.inkSubtle).frame(width: 34, alignment: .leading)
                                HStack(spacing: 10) {
                                    SportsMark([r.athleteImage, r.logo], size: 24) { Circle().fill(Theme.fill).frame(width: 20, height: 20) }
                                    Text(verbatim: width < 560 && !r.shortName.isEmpty ? r.shortName : r.name).font(.system(size: 13.5, weight: own ? .semibold : .regular)).foregroundStyle(own ? Theme.ink : Theme.inkMuted).lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                ForEach(heads) { h in
                                    Text(verbatim: h.value(r).isEmpty ? "–" : h.value(r)).font(.system(size: 13, weight: h.strong ? .bold : .regular)).foregroundStyle(h.strong || own ? Theme.ink : Theme.inkMuted)
                                        .frame(width: h.wide ? cell + 12 : cell, alignment: .trailing).environment(\.layoutDirection, .leftToRight)
                                }
                            }
                            .monospacedDigit()
                        }
                    }
                }
                .padding(.vertical, 6).background(Theme.fillWell, in: .rect(cornerRadius: Theme.panelRadius))
                .id(group.id).transition(.opacity)
            }
        }
    }
}

private struct StandingsRow<Content: View>: View {
    let on: Bool
    let id: String
    let press: (() -> Void)?
    @ViewBuilder let content: () -> Content
    @State private var over = false

    var body: some View {
        let face = content().padding(.horizontal, 14).frame(height: 42).background(on ? Theme.fill : over && press != nil ? Theme.fill.opacity(0.6) : .clear).contentShape(Rectangle())
        if let press {
            Button(action: press) { face }.buttonStyle(.plain).onHover { over = $0 }.animation(Motion.quick, value: over).spot(id, radius: 8, press: press)
        } else { face }
    }
}

/// The players' figures of a match, a table for each side and part of the game (player-match-stats.tsx).
struct PlayerTables: View {
    let detail: MatchDetail
    var open: ((MatchPlayer) -> Void)?
    @State private var picked = 0

    var body: some View {
        let tables = detail.playerStats ?? [], deals = detail.partnerships ?? [], names = tables.map(title) + deals.map(title), at = min(picked, max(0, names.count - 1))
        VStack(alignment: .leading, spacing: 12) {
            if names.count > 1 {
                SortMenu(options: Array(names.enumerated()).map { ($0.offset, $0.element) }, value: Binding(get: { at }, set: { v in withAnimation(Motion.quick) { picked = v } }), symbol: nil)
            } else if let n = names.first { Text(verbatim: n).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink) }
            Group {
                if at < tables.count { players(tables[at]) } else if at - tables.count < deals.count { partnerships(deals[at - tables.count]) }
            }
            .id(at).transition(.opacity)
        }
    }

    private func side(_ id: String) -> String? { [detail.game.home, detail.game.away].first { $0.id == id }?.name }
    private func title(_ t: MatchPlayerTable) -> String {
        [side(t.teamId), t.name.isEmpty ? tr("Players") : Words.current.text(t.name), t.innings.map { tr("Innings {n}", ["n": $0]) }].compactMap { $0 }.joined(separator: " · ")
    }
    private func title(_ t: MatchPartnerships) -> String { [side(t.teamId), tr("Partnerships"), tr("Innings {n}", ["n": t.innings])].compactMap { $0 }.joined(separator: " · ") }

    private func players(_ t: MatchPlayerTable) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let s = t.summary, !s.isEmpty { Text(verbatim: s).font(Typeface.body).foregroundStyle(Theme.inkMuted).padding(14) }
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    head(tr("Players")).frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(Array(t.rows.enumerated()), id: \.offset) { _, r in
                        let go = { open?(r.player); return () }
                        Button(action: go) {
                            HStack(spacing: 10) {
                                PlayerFace(player: r.player, size: 28)
                                Text(verbatim: r.player.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, minHeight: 42, maxHeight: 42, alignment: .leading).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).disabled(open == nil)
                        .spot("player:\(t.teamId):\(r.player.id):\(t.name)", on: open != nil, radius: 8, press: go)
                    }
                }
                .frame(width: 190).padding(.leading, 14)
                ScrollView(.horizontal) {
                    Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 0) {
                        GridRow { ForEach(Array(t.labels.enumerated()), id: \.offset) { i, l in head(Words.current.text(l)).help(Words.current.text(i < t.descriptions.count ? t.descriptions[i] : l)) } }
                        ForEach(Array(t.rows.enumerated()), id: \.offset) { _, r in
                            GridRow { ForEach(Array(r.values.enumerated()), id: \.offset) { _, v in Text(verbatim: v).font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.inkMuted).frame(height: 42) } }
                        }
                    }
                    .padding(.horizontal, 14)
                }
                .scrollIndicators(.automatic)
            }
        }
        .padding(.vertical, 6).background(Theme.fillWell, in: .rect(cornerRadius: Theme.panelRadius))
    }

    private func head(_ s: String) -> some View { Text(s).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.inkSubtle).lineLimit(1).fixedSize().frame(height: 34) }

    private func partnerships(_ t: MatchPartnerships) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 0) {
            GridRow { head(tr("Players")); head(tr("Wicket")); head(tr("Runs")); head(tr("Overs")) }
            ForEach(Array(t.rows.enumerated()), id: \.offset) { _, r in
                GridRow {
                    Text(verbatim: r.players.map { "\($0.name) · \($0.runs)" }.joined(separator: "   ")).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                    Text(verbatim: r.wicket); Text(verbatim: r.runs); Text(verbatim: r.overs)
                }
                .font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.inkMuted).frame(height: 38)
            }
        }
        .slab(14)
    }
}

/// A player's portrait, or the number on the shirt.
struct PlayerFace: View {
    let player: MatchPlayer
    let size: CGFloat

    var body: some View {
        SportsMark([player.image], size: size) {
            if player.jersey.isEmpty { Image(systemName: "person.fill").font(.system(size: size * 0.42)).foregroundStyle(Theme.inkSubtle) }
            else { Text(verbatim: player.jersey).font(.system(size: size * 0.4, weight: .bold)).monospacedDigit().foregroundStyle(Theme.ink) }
        }
        .background(Theme.fill, in: .circle).clipShape(.circle)
    }
}

/// The score set by set, quarter by quarter, or innings by innings (score-breakdown.tsx).
struct ScoreGrid: View {
    let game: SportsGame
    let sport: String

    var body: some View {
        let sides = [game.home, game.away], n = Set(sides.flatMap { ($0.periods ?? []).map(\.period) }).sorted(), point = sides.contains { $0.currentPoint != nil }
        if !n.isEmpty || point {
            ScrollView(.horizontal) {
                Grid(alignment: .trailing, horizontalSpacing: 20, verticalSpacing: 12) {
                    GridRow {
                        Text(verbatim: "").gridColumnAlignment(.leading)
                        ForEach(n, id: \.self) { p in Text(heading(p)) }
                        if point { Text(tr("Current points")) }
                        Text(tr(ScoreTable.metric(sport))).fontWeight(.semibold)
                    }
                    .font(.system(size: 11.5)).foregroundStyle(Theme.inkSubtle)
                    ForEach(Array(sides.enumerated()), id: \.offset) { _, s in
                        GridRow {
                            HStack(spacing: 8) {
                                SideMark(side: s, league: SportsData.current.league(tag: game.league), size: 22)
                                Text(verbatim: s.name).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(s.winner || game.state != .post ? Theme.ink : Theme.inkMuted).lineLimit(1)
                                if s.serving == true { Circle().fill(Theme.ink).frame(width: 6, height: 6).accessibilityLabel(tr("Serving")) }
                            }
                            ForEach(n, id: \.self) { p in
                                let v = s.periods?.first { $0.period == p }
                                HStack(alignment: .top, spacing: 1) {
                                    Text(verbatim: v?.value ?? "–").foregroundStyle(v?.winner == true ? Theme.ink : Theme.inkMuted)
                                    if let t = v?.tiebreak { Text(verbatim: t).font(.system(size: 9)).foregroundStyle(Theme.inkSubtle) }
                                }
                            }
                            if point { Text(verbatim: s.currentPoint ?? "–").foregroundStyle(Theme.ink) }
                            Text(verbatim: s.score.isEmpty ? "–" : s.score).fontWeight(.bold).foregroundStyle(Theme.ink)
                        }
                        .font(.system(size: 14)).monospacedDigit()
                    }
                }
                .padding(18)
            }
            .scrollIndicators(.never)
            .fixedSize(horizontal: false, vertical: true)
            .background(Theme.fillWell, in: .rect(cornerRadius: Theme.panelRadius))
        }
    }

    private func heading(_ n: Int) -> String {
        let (kind, i) = ScoreTable.heading(n, sport, league: game.league)
        return switch kind {
        case .set: tr("Set {n}", ["n": i])
        case .period: tr("Period {n}", ["n": i])
        case .quarter: tr("Quarter {n}", ["n": i])
        case .innings: "\(i)"
        case .overtime: i <= 1 ? tr("Overtime") : "\(tr("Overtime")) \(i)"
        }
    }
}
