import HarborKit
import SwiftUI

/// The season around a Formula 1 weekend (f1-hub.tsx): the circuit, the drivers, the constructors.
struct F1Hub: View {
    let sports: SportsModel
    var game: SportsGame?
    let width: CGFloat
    @State private var season: F1.Season?
    @State private var circuit: String?
    @State private var teams = false
    @State private var again = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var year: Int { game.flatMap { Int(sports.days.stamp($0.startMs).prefix(4)) } ?? sports.days.year }

    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            if let s = season {
                if let races = s.races, let race = races.first(where: { $0.circuit == circuit }) ?? s.race(for: game, now: sports.days.now()) {
                    EventPart(title: tr("Circuit")) {
                        VStack(alignment: .leading, spacing: 14) {
                            let pick = Binding(get: { race.circuit }, set: { c in withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { circuit = c } })
                            SortMenu(options: races.map { ($0.circuit, $0.name) }, value: pick, symbol: "map").accessibilityLabel(tr("Choose circuit"))
                            TrackPart(race: race, width: width)
                        }
                    }
                }
                EventPart(title: tr("Standings"), note: (teams ? s.constructors : s.drivers).map { tr("After round {n}", ["n": $0.round]) }) {
                    VStack(alignment: .leading, spacing: 14) {
                        Segments(options: [(false, tr("Drivers")), (true, tr("Constructors"))], picked: teams) { t in withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { teams = t } }
                        Group { if teams { constructors(s) } else { drivers(s) } }.id(teams).transition(.opacity)
                    }
                }
                if s.partial {
                    HStack(spacing: 12) {
                        Text(tr("Some F1 data is unavailable. Saved results remain visible.")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                        let go = { again += 1 }
                        Button(tr("Retry"), action: go).buttonStyle(PillButton()).spot("f1-retry", radius: 19, press: go)
                    }
                }
                Text(tr("Results: Jolpica. Driver images: OpenF1 / Formula 1. Circuit outlines: Tomislav Bacinger (MIT).")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
            } else { EventNote(text: tr("Loading standings…"), busy: true) }
        }
        .task(id: again) {
            let s = await sports.own.f1.season(year, force: again > 0)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { season = s }
        }
    }

    private func drivers(_ s: F1.Season) -> some View {
        StandingRows(head: [tr("Driver"), tr("Wins"), tr("Points")], rows: (s.drivers?.rows ?? []).map { r in
            .init(id: r.id, place: r.position, name: r.driver?.name ?? "", note: r.teams.joined(separator: " · "), image: r.driver?.code.flatMap { s.faces[$0] }, short: r.driver?.code, values: [r.wins, r.points])
        }) { id in if let d = s.drivers?.rows.first(where: { $0.id == id })?.driver { sports.open(d.athlete, league: "F1") } }
    }

    private func constructors(_ s: F1.Season) -> some View {
        StandingRows(head: [tr("Constructor"), tr("Wins"), tr("Points")], rows: (s.constructors?.rows ?? []).map { .init(id: $0.id, place: $0.position, name: $0.teams.first ?? "", values: [$0.wins, $0.points]) })
    }
}

/// Places, faces and a few figures; a row leads to a page when there is one.
struct StandingRows: View {
    struct Row: Identifiable { var id: String, place: String, name: String; var note = ""; var image: String?; var short: String?; var values: [String] }
    let head: [String]
    let rows: [Row]
    var column: CGFloat = 64
    var press: ((String) -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(tr("Pos")).frame(width: 40, alignment: .leading)
                Text(verbatim: head.first ?? "").frame(maxWidth: .infinity, alignment: .leading)
                ForEach(Array(head.dropFirst().enumerated()), id: \.offset) { _, h in Text(verbatim: h).frame(width: column, alignment: .trailing) }
            }
            .font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.inkSubtle).lineLimit(1).padding(.horizontal, 14).frame(height: 34)
            LazyVStack(spacing: 0) { ForEach(rows) { r in StandingLine(row: r, column: column, press: press.map { p in { p(r.id) } }) } }
        }
        .padding(.vertical, 6).background(Theme.fillWell, in: .rect(cornerRadius: Theme.panelRadius))
    }
}

private struct StandingLine: View {
    let row: StandingRows.Row
    let column: CGFloat
    let press: (() -> Void)?
    @State private var over = false

    var body: some View {
        let line = HStack(spacing: 12) {
            Text(verbatim: row.place).font(.system(size: 14, weight: .bold)).monospacedDigit().foregroundStyle(row.place == "1" ? Theme.ink : Theme.inkMuted).frame(width: 40, alignment: .leading)
            HStack(spacing: 12) {
                if row.image != nil || press != nil {
                    SportsMark([row.image], size: 36) { Text(verbatim: row.short ?? "").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.inkSubtle) }.background(Theme.fill, in: .circle).clipShape(.circle)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: row.name).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                    if !row.note.isEmpty { Text(verbatim: row.note).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(row.values.enumerated()), id: \.offset) { i, v in
                Text(verbatim: v).font(.system(size: 13.5, weight: i == row.values.count - 1 ? .bold : .regular)).monospacedDigit().foregroundStyle(i == row.values.count - 1 ? Theme.ink : Theme.inkMuted).frame(width: column, alignment: .trailing)
            }
        }
        .lineLimit(1).padding(.horizontal, 14).frame(minHeight: 50).background(over ? Theme.fill : .clear).contentShape(Rectangle())
        if let press { Button(action: press) { line }.buttonStyle(.plain).onHover { over = $0 }.animation(Motion.quick, value: over).spot("standing:\(row.id)", radius: 10, press: press) } else { line.accessibilityElement(children: .combine) }
    }
}
