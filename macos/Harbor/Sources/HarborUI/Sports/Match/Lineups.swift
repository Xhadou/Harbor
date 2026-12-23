import HarborKit
import SwiftUI

/// A player where he stands on a ground; both in shares of it.
struct FieldMark: Identifiable {
    var id: String
    var x: Double, y: Double
    var player: MatchPlayer?
    var label: String
    var away = false
    var goals = 0
    var swap: PitchSide.Swap?
}

/// A ground seen from above with the players on it (pitch-view.tsx, field-preview.tsx, baseball-diamond.tsx, venue-preview.tsx).
struct FieldView: View {
    enum Ground { case pitch, gridiron, court, diamond, rink, turf }
    let ground: Ground
    let marks: [FieldMark]
    let width: CGFloat
    /// Runs from bottom to top, for a narrow page.
    var upright = false
    var names: (String, String) = ("", "")
    var bases: Set<Int> = []
    var open: ((MatchPlayer) -> Void)?
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var ratio: CGFloat {
        switch ground {
        case .pitch: upright ? 1.36 : 0.62
        case .gridiron, .court: 0.56
        case .rink: 0.5
        case .turf: 0.6
        case .diamond: 0.86
        }
    }

    var body: some View {
        let h = width * ratio, token = min(44, max(26, width * (upright ? 0.085 : 0.05)))
        ZStack {
            Canvas { c, s in Self.draw(ground, &c, s, upright: upright, names: names, bases: bases) }.accessibilityHidden(true)
            ForEach(Array(marks.enumerated()), id: \.element.id) { i, m in
                let along = ground == .pitch ? apart(m, token, upright ? h : width) : m.x
                let x = upright ? m.y : along, y = upright ? 1 - along : m.y
                token_(m, token)
                    .scaleEffect(shown ? 1 : 0.6).opacity(shown ? 1 : 0)
                    .animation(Motion.pick(.timingCurve(0.3, 0, 0.1, 1, duration: 0.42).delay(reduceMotion ? 0 : Double(i) * 0.018), reduce: reduceMotion), value: shown)
                    .position(x: min(max(x * width, token), width - token), y: min(max(y * h, token * 0.7), h - token))
            }
        }
        .frame(width: width, height: h)
        .background(Self.colour(ground))
        .clipShape(.rect(cornerRadius: Theme.panelRadius))
        // The ground is a drawing: it doesn't turn round for Arabic.
        .environment(\.layoutDirection, .leftToRight)
        .onAppear { shown = true }
    }

    /// The two front lines meet at the middle: on a small pitch each half draws back until faces and names are clear of each other.
    private func apart(_ m: FieldMark, _ token: CGFloat, _ length: CGFloat) -> Double {
        let front = 0.475, k = min(1, (0.5 - token * (upright ? 0.95 : 1.05) / max(1, length)) / front)
        return m.away ? 1 - (1 - m.x) * k : m.x * k
    }

    private static func colour(_ g: Ground) -> Color {
        switch g {
        case .pitch, .gridiron, .turf, .diamond: Color(red: 0.09, green: 0.2, blue: 0.14)
        case .court: Color(red: 0.25, green: 0.18, blue: 0.12)
        case .rink: Color(red: 0.15, green: 0.18, blue: 0.22)
        }
    }

    private func token_(_ m: FieldMark, _ size: CGFloat) -> some View {
        let go = { if let p = m.player { open?(p) } }
        return Button(action: go) {
            VStack(spacing: 3) {
                Group {
                    if let p = m.player, p.image?.isEmpty == false { PlayerFace(player: p, size: size) }
                    else {
                        Text(verbatim: m.player.map { $0.jersey.isEmpty ? m.label : $0.jersey } ?? m.label).font(.system(size: size * 0.36, weight: .bold)).monospacedDigit().foregroundStyle(m.away ? .black : .white)
                            .frame(width: size, height: size).background(m.away ? Color.white.opacity(0.92) : Color.black.opacity(0.62), in: .circle)
                    }
                }
                .opacity(m.player == nil ? 0.5 : 1)
                .overlay(alignment: .topTrailing) {
                    if m.goals > 0 {
                        HStack(spacing: 1) { Image(systemName: "soccerball").font(.system(size: 9)); if m.goals > 1 { Text(verbatim: "\(m.goals)").font(.system(size: 9, weight: .bold)) } }
                            .foregroundStyle(.black).padding(2.5).background(.white, in: .capsule).offset(x: 6, y: -4)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if let p = m.player, p.yellowCards + p.redCards > 0 { EventMark(event: MatchEvent(type: p.redCards > 0 ? "red_card" : "yellow_card"), size: 12).offset(x: -8, y: -6) }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let s = m.swap { Image(systemName: s == .on ? "arrow.up.circle.fill" : "arrow.down.circle.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(.white, .black.opacity(0.7)).offset(x: 4, y: 3) }
                }
                if let p = m.player { Text(verbatim: Self.short(p.name)).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1).shadow(color: .black.opacity(0.7), radius: 2).frame(maxWidth: size * 2.1) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(m.player == nil || open == nil)
        .help(m.player.map { [$0.name, $0.position].filter { !$0.isEmpty }.joined(separator: " · ") } ?? m.label)
        .accessibilityLabel(m.player.map { "\($0.name), \($0.position)" } ?? m.label)
        .spot("mark:\(m.id)", on: m.player != nil && open != nil, press: go) { v, lit in v.scaleEffect(lit ? 1.18 : 1).animation(Motion.quick, value: lit) }
    }

    private static func short(_ n: String) -> String { let p = n.split(separator: " "); return p.count > 1 ? p.dropFirst().joined(separator: " ") : n }

    // MARK: The lines on the ground

    private static func draw(_ g: Ground, _ c: inout GraphicsContext, _ s: CGSize, upright: Bool, names: (String, String), bases: Set<Int>) {
        let line = GraphicsContext.Shading.color(.white.opacity(0.22)), w = s.width, h = s.height
        func stroke(_ p: Path, _ width: CGFloat = 1.5) { c.stroke(p, with: line, lineWidth: width) }
        func rect(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat, _ r: CGFloat = 0) -> Path { Path(roundedRect: CGRect(x: x * w, y: y * h, width: dx * w, height: dy * h), cornerRadius: r) }
        func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: x * w - r, y: y * h - r, width: r * 2, height: r * 2)) }
        func across(_ x: CGFloat, from a: CGFloat = 0.03, to b: CGFloat = 0.97) -> Path { Path { $0.move(to: CGPoint(x: x * w, y: a * h)); $0.addLine(to: CGPoint(x: x * w, y: b * h)) } }
        switch g {
        case .pitch:
            if upright {
                stroke(rect(0.04, 0.02, 0.92, 0.96))
                stroke(Path { $0.move(to: CGPoint(x: 0.04 * w, y: h / 2)); $0.addLine(to: CGPoint(x: 0.96 * w, y: h / 2)) })
                stroke(circle(0.5, 0.5, w * 0.13))
                for (y, d) in [(0.02, 1.0), (0.98, -1.0)] {
                    stroke(rect(0.22, d > 0 ? y : y - 0.14, 0.56, 0.14)); stroke(rect(0.36, d > 0 ? y : y - 0.05, 0.28, 0.05))
                }
            } else {
                stroke(rect(0.02, 0.04, 0.96, 0.92)); stroke(across(0.5, from: 0.04, to: 0.96)); stroke(circle(0.5, 0.5, h * 0.15))
                for (x, d) in [(0.02, 1.0), (0.98, -1.0)] {
                    stroke(rect(d > 0 ? x : x - 0.14, 0.2, 0.14, 0.6)); stroke(rect(d > 0 ? x : x - 0.05, 0.36, 0.05, 0.28))
                }
            }
            c.fill(circle(0.5, 0.5, 3), with: line)
        case .gridiron:
            c.fill(rect(0, 0, 0.08, 1), with: .color(.black.opacity(0.24))); c.fill(rect(0.92, 0, 0.08, 1), with: .color(.black.opacity(0.24)))
            for i in 0...10 {
                let x = 0.08 + CGFloat(i) * 0.084
                stroke(across(x, from: 0, to: 1), i == 0 || i == 10 ? 2.5 : 1)
                if (1...9).contains(i) {
                    let n = c.resolve(Text(verbatim: "\(min(i, 10 - i) * 10)").font(.system(size: max(9, h * 0.045), weight: .bold)).foregroundStyle(.white.opacity(0.28)))
                    c.draw(n, at: CGPoint(x: x * w, y: h * 0.06)); c.draw(n, at: CGPoint(x: x * w, y: h * 0.94))
                }
            }
            for (x, n, a) in [(0.04, names.0, -90.0), (0.96, names.1, 90.0)] {
                var t = c
                t.translateBy(x: x * w, y: h / 2); t.rotate(by: .degrees(a))
                t.draw(Text(verbatim: n).font(.system(size: w * 0.034, weight: .black)).foregroundStyle(.white.opacity(0.3)), at: .zero)
            }
        case .court:
            stroke(rect(0.02, 0.03, 0.96, 0.94)); stroke(across(0.5)); stroke(circle(0.5, 0.5, h * 0.12))
            for left in [true, false] {
                stroke(rect(left ? 0.02 : 0.78, 0.34, 0.2, 0.32)); stroke(circle(left ? 0.22 : 0.78, 0.5, h * 0.11)); stroke(circle(left ? 0.065 : 0.935, 0.5, h * 0.018), 2)
                stroke(Path { p in
                    let hoop = CGPoint(x: (left ? 0.065 : 0.935) * w, y: h / 2), r = h * 0.44, edge = (left ? 0.02 : 0.98) * w
                    p.move(to: CGPoint(x: edge, y: h / 2 - r)); p.addLine(to: CGPoint(x: hoop.x, y: h / 2 - r))
                    p.addArc(center: hoop, radius: r, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: !left)
                    p.addLine(to: CGPoint(x: edge, y: h / 2 + r))
                })
            }
        case .rink:
            stroke(rect(0.015, 0.03, 0.97, 0.94, h * 0.28)); stroke(across(0.5), 3)
            for x in [0.36, 0.64] { stroke(across(x), 3) }
            for x in [0.09, 0.91] { stroke(across(x, from: 0.1, to: 0.9), 1) }
            stroke(circle(0.5, 0.5, h * 0.15))
            for x in [0.2, 0.8] { for y in [0.27, 0.73] { stroke(circle(x, y, h * 0.14), 1) } }
        case .turf:
            stroke(rect(0.02, 0.04, 0.96, 0.92))
            for x in [0.1, 0.32, 0.5, 0.68, 0.9] { stroke(across(x, from: 0.04, to: 0.96), x == 0.5 ? 2 : 1) }
        case .diamond:
            func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * w, y: y * h) }
            let home = at(0.5, 0.84), first = at(0.68, 0.65), second = at(0.5, 0.47), third = at(0.32, 0.65)
            c.fill(circle(0.5, 0.68, w * 0.27), with: .color(Color(red: 0.36, green: 0.25, blue: 0.16).opacity(0.75)))
            c.fill(Path { $0.move(to: home); $0.addLine(to: first); $0.addLine(to: second); $0.addLine(to: third); $0.closeSubpath() }, with: .color(Color(red: 0.11, green: 0.25, blue: 0.17)))
            c.fill(circle(0.5, 0.655, w * 0.028), with: .color(Color(red: 0.42, green: 0.3, blue: 0.2)))
            stroke(Path { $0.move(to: at(0.02, 0.33)); $0.addLine(to: home); $0.addLine(to: at(0.98, 0.33)) })
            stroke(Path { $0.move(to: at(0.02, 0.33)); $0.addQuadCurve(to: at(0.98, 0.33), control: at(0.5, -0.24)) })
            for (i, p) in [first, second, third, home].enumerated() {
                var b = c
                b.translateBy(x: p.x, y: p.y); b.rotate(by: .degrees(45))
                let on = bases.contains(i), r: CGFloat = on ? 8 : 5.5
                b.fill(Path(roundedRect: CGRect(x: -r, y: -r, width: r * 2, height: r * 2), cornerRadius: 1.5), with: .color(on ? .white : .white.opacity(0.5)))
            }
        }
    }
}

/// Football: both elevens on the pitch, and who else was there.
struct SoccerLineups: View {
    let detail: MatchDetail
    let width: CGFloat
    var open: ((MatchPlayer) -> Void)?
    var benches = true

    var body: some View {
        let home = PitchSide(detail.homeRoster, detail.homeFormation), away = PitchSide(detail.awayRoster, detail.awayFormation), upright = width < 620
        let goals = PitchSide.goals(detail.events, detail.homeRoster).merging(PitchSide.goals(detail.events, detail.awayRoster)) { a, _ in a }
        let swaps = PitchSide.swaps(detail.events, detail.homeRoster).merging(PitchSide.swaps(detail.events, detail.awayRoster)) { a, _ in a }
        VStack(alignment: .leading, spacing: 16) {
            if home.slots.isEmpty && away.slots.isEmpty { EventNote(text: tr("Lineup data is unavailable.")) } else {
                HStack { heading(detail.game.home, home); Spacer(minLength: 12); heading(detail.game.away, away) }
                FieldView(ground: .pitch, marks: marks(home, false, goals, swaps) + marks(away, true, goals, swaps), width: width, upright: upright, open: open)
            }
            let cols = width >= 560 ? [GridItem(.flexible(), spacing: 16, alignment: .top), GridItem(.flexible(), alignment: .top)] : [GridItem(.flexible())]
            if benches { LazyVGrid(columns: cols, alignment: .leading, spacing: 16) {
                if !home.bench.isEmpty { RosterList(title: detail.game.home.name, players: home.bench, goals: goals, swaps: swaps, open: open) }
                if !away.bench.isEmpty { RosterList(title: detail.game.away.name, players: away.bench, goals: goals, swaps: swaps, open: open) }
            } }
        }
    }

    private func heading(_ s: SportsSide, _ p: PitchSide) -> some View {
        HStack(spacing: 9) {
            SportsMark([s.logo], size: 24) { EmptyView() }
            Text(verbatim: s.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
            if !p.formation.isEmpty { Text(verbatim: p.formation).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.inkMuted).padding(.horizontal, 8).frame(height: 22).background(Theme.fill, in: .capsule) }
            if p.inferred, !p.slots.isEmpty { Text(tr("Estimated")).font(Typeface.caption).foregroundStyle(Theme.inkSubtle) }
        }
        .lineLimit(1)
    }

    private func marks(_ p: PitchSide, _ away: Bool, _ goals: [String: Int], _ swaps: [String: PitchSide.Swap]) -> [FieldMark] {
        p.slots.enumerated().map { i, s in
            FieldMark(id: "\(away ? "a" : "h")\(i)", x: away ? 1 - s.x * 0.5 : s.x * 0.5, y: away ? 1 - s.y : s.y, player: s.player, label: s.player.position, away: away, goals: goals[s.player.id] ?? 0, swap: swaps[s.player.id])
        }
    }
}

/// A list of players, by number.
struct RosterList: View {
    let title: String
    let players: [MatchPlayer]
    var goals: [String: Int] = [:]
    var swaps: [String: PitchSide.Swap] = [:]
    var ordered = false
    var open: ((MatchPlayer) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).padding(.bottom, 6)
            ForEach(Array(players.enumerated()), id: \.offset) { i, p in
                let go = { open?(p); return () }
                Button(action: go) {
                    HStack(spacing: 10) {
                        if ordered { Text(verbatim: "\(p.batOrder ?? i + 1)").monospacedDigit().foregroundStyle(Theme.inkSubtle).frame(width: 16) }
                        PlayerFace(player: p, size: 28)
                        Text(verbatim: p.name).foregroundStyle(Theme.ink).lineLimit(1)
                        Spacer(minLength: 4)
                        if let n = goals[p.id], n > 0 { HStack(spacing: 2) { Image(systemName: "soccerball").font(.system(size: 10)); if n > 1 { Text(verbatim: "\(n)") } }.foregroundStyle(Theme.ink) }
                        if p.yellowCards > 0 { EventMark(event: MatchEvent(type: "yellow_card"), size: 12) }
                        if p.redCards > 0 { EventMark(event: MatchEvent(type: "red_card"), size: 12) }
                        if let s = swaps[p.id] { Image(systemName: s == .on ? "arrow.up" : "arrow.down").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.inkMuted) }
                        if !p.jersey.isEmpty, p.image?.isEmpty == false { Text(verbatim: p.jersey).monospacedDigit().foregroundStyle(Theme.inkSubtle) }
                        Text(verbatim: p.position).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                    }
                    .font(.system(size: 13)).frame(minHeight: 36).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(open == nil)
                .spot("roster:\(title):\(i)", on: open != nil, radius: 8, press: go)
            }
        }
        .slab(14)
    }
}

/// The other sports whose places are published: American football's chart, basketball's five, baseball's field, and hockey, rugby and lacrosse.
struct FieldLineups: View {
    let sports: SportsModel
    let game: SportsGame
    let detail: MatchDetail?
    let sport: String
    let width: CGFloat
    var open: ((MatchPlayer) -> Void)?
    @State private var away: Bool?
    @State private var defence = false
    @State private var depth: [String: SportsFeed.Depth] = [:]
    @State private var asking = false

    static let sports: Set<String> = ["football", "basketball", "baseball", "hockey", "rugby", "lacrosse"]

    var body: some View {
        let home = detail?.homeRoster ?? [], guests = detail?.awayRoster ?? []
        VStack(alignment: .leading, spacing: 14) {
            switch sport {
            case "football": football
            case "basketball":
                let five = SportsLineups.basketball(home), other = SportsLineups.basketball(guests)
                if (five + other).contains(where: { $0.player != nil }) {
                    FieldView(ground: .court, marks: marks(five, false) + other.enumerated().map { i, s in FieldMark(id: "a\(i)", x: 1 - s.x / 100, y: s.y / 100, player: s.player, label: s.label, away: true) }, width: width, open: open)
                    note(trKey("Lineup positions, not live player tracking."))
                } else { note(trKey("Lineups have not been announced yet.")) }
                rosters
            case "baseball": baseball
            case "hockey":
                let five = SportsLineups.venue(sport, home), other = SportsLineups.venue(sport, guests)
                if (five + other).contains(where: { $0.player != nil }) {
                    FieldView(ground: .rink, marks: marks(five, false) + other.enumerated().map { i, s in FieldMark(id: "a\(i)", x: 1 - s.x / 100, y: s.y / 100, player: s.player, label: s.label, away: true) }, width: width, open: open)
                    note(trKey("Venue layout. Player locations are illustrative, not live tracking."))
                }
                rosters
            default:
                let slots = SportsLineups.venue(sport, away == true ? guests : home)
                if slots.contains(where: { $0.player != nil }) {
                    sides
                    FieldView(ground: .turf, marks: slots.enumerated().map { i, s in FieldMark(id: "\(away == true)\(i)", x: (s.x * 1.8 + 3) / 100, y: s.y / 100, player: s.player, label: s.label, away: away == true) }, width: width, open: open).id(away).transition(.opacity)
                    note(trKey("Venue layout. Player locations are illustrative, not live tracking."))
                }
                rosters
            }
        }
        .task(id: sport == "football" ? side.id : "") {
            guard sport == "football", depth[side.id] == nil else { return }
            asking = true
            let d = await sports.feed.depth(game, team: side.id)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.quick) { depth[side.id] = d ?? .init(); asking = false }
        }
    }

    private func note(_ s: String) -> some View { Text(tr(s)).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
    private func marks(_ slots: [LineupSlot], _ away: Bool) -> [FieldMark] { slots.enumerated().map { i, s in FieldMark(id: "\(away ? "a" : "h")\(s.label)\(i)", x: s.x / 100, y: s.y / 100, player: s.player, label: s.label, away: away) } }
    private var side: SportsSide { away == true ? game.away : game.home }

    private var sides: some View {
        HStack(spacing: 8) {
            ForEach([false, true], id: \.self) { a in
                let s = a ? game.away : game.home, press = { withAnimation(Motion.quick) { away = a } }
                Button(action: press) { HStack(spacing: 7) { SportsMark([s.logo], size: 18) { EmptyView() }; Text(verbatim: s.abbr.isEmpty ? s.name : s.abbr) } }
                    .buttonStyle(PillButton(on: (away ?? guestsPitch) == a)).spot("side:\(a)", radius: 19, press: press)
            }
        }
    }

    @ViewBuilder private var rosters: some View {
        let home = detail?.homeRoster ?? [], guests = detail?.awayRoster ?? []
        if !home.isEmpty || !guests.isEmpty {
            let cols = width >= 560 ? [GridItem(.flexible(), spacing: 16, alignment: .top), GridItem(.flexible(), alignment: .top)] : [GridItem(.flexible())]
            LazyVGrid(columns: cols, alignment: .leading, spacing: 16) {
                if !home.isEmpty { RosterList(title: game.home.name, players: home, open: open) }
                if !guests.isEmpty { RosterList(title: game.away.name, players: guests, open: open) }
            }
        }
    }

    // MARK: American football

    private var football: some View {
        let d = depth[side.id], chart = defence ? d?.defense ?? [] : d?.attack ?? [], slots = chart.isEmpty ? SportsLineups.football(attack: !defence) : chart
        return VStack(alignment: .leading, spacing: 14) {
            Flow(spacing: 8) {
                sides
                ForEach([false, true], id: \.self) { v in
                    let press = { withAnimation(Motion.quick) { defence = v } }
                    Button(tr(v ? "Defense" : "Offense"), action: press).buttonStyle(PillButton(on: defence == v)).spot("unit:\(v)", radius: 19, press: press)
                }
            }
            if let f = detail?.football {
                Flow(spacing: 22) {
                    fact(tr("Current down"), "\(f.down)")
                    if let v = f.distance { fact(tr("Distance"), "\(v)") }
                    if let v = f.yardLineText { fact(tr("Yard line"), v) }
                    if let id = f.possessionTeamId { fact(tr("Ball possession"), [game.home, game.away].first { $0.id == id }?.abbr ?? "–") }
                }
            }
            FieldView(ground: .gridiron, marks: marks(slots, away == true), width: width, names: (side.abbr, side.abbr), open: open).id("\(side.id)\(defence)\(chart.isEmpty)").transition(.opacity)
            if asking && d == nil { EventNote(text: tr("Loading lineups…"), busy: true) } else { note(chart.isEmpty ? trKey("Lineup data is unavailable.") : trKey("Current team depth chart. Game-day lineups and live positions may differ.")) }
            if let squad = d?.squad, !squad.isEmpty { RosterList(title: tr("Team roster"), players: squad, open: open); note(trKey("Current team roster. The starting lineup has not been confirmed.")) }
        }
    }

    private func fact(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(k).font(Typeface.small).foregroundStyle(Theme.inkSubtle); Text(verbatim: v).font(.system(size: 16, weight: .bold)).monospacedDigit().foregroundStyle(Theme.ink) }.accessibilityElement(children: .combine)
    }

    // MARK: Baseball

    /// The side now in the field.
    private var guestsPitch: Bool { sport == "baseball" && detail?.baseball?.pitcherId.map { id in detail!.awayRoster.contains { $0.id == id } } == true }

    private var baseball: some View {
        let guests = away ?? guestsPitch, roster = (guests ? detail?.awayRoster : detail?.homeRoster) ?? [], b = detail?.baseball, state = detail?.game.state ?? game.state
        let slots = SportsLineups.baseball(roster, state, pitcher: b?.pitcherId), order = SportsLineups.batting(roster, state), all = (detail?.homeRoster ?? []) + (detail?.awayRoster ?? [])
        let bases = state == .live ? Set([b?.onFirstId, b?.onSecondId, b?.onThirdId].enumerated().compactMap { $0.element == nil ? nil : $0.offset }) : []
        return VStack(alignment: .leading, spacing: 14) {
            sides
            if state == .live, let b {
                Flow(spacing: 22) {
                    if let v = b.balls { fact(tr("Balls"), "\(v)") }
                    if let v = b.strikes { fact(tr("Strikes"), "\(v)") }
                    if let v = b.outs { fact(tr("Outs"), "\(v)") }
                    if let p = all.first(where: { $0.id == b.pitcherId }) { fact(tr("Pitching"), p.name) }
                    if let p = all.first(where: { $0.id == b.batterId }) { fact(tr("At bat"), p.name) }
                }
            }
            let wide = width >= 760, field = wide ? width - 316 : width
            let ground = FieldView(ground: .diamond, marks: marks(slots, guests), width: field, bases: bases, open: open).id(guests).transition(.opacity)
            let batting = Group {
                if order.isEmpty { note(state == .pre ? trKey("Lineups have not been announced yet.") : trKey("Lineup unavailable")) }
                else { RosterList(title: tr("Batting order"), players: order, ordered: true, open: open) }
            }
            if wide { HStack(alignment: .top, spacing: 16) { ground; batting.frame(width: 300) } } else { ground; batting }
            note(trKey("Lineup positions · not live tracking"))
        }
    }
}
