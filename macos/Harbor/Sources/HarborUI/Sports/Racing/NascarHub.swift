import HarborKit
import SwiftUI

/// A NASCAR race (nascar-hub.tsx): how it goes, the points, the weekend. Without the feed's answer, what the event says itself.
struct NascarHub<Otherwise: View>: View {
    let sports: SportsModel
    let game: SportsGame
    let width: CGFloat
    @ViewBuilder let otherwise: () -> Otherwise
    @State private var race: Nascar.Race?
    @State private var asked = false
    @State private var part = Part.results
    @State private var table: [Nascar.Standing]?
    @State private var tableFailed = false
    @State private var again = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Part: Hashable { case results, standings, schedule }

    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            if let r = race {
                VenuePart(app: sports.app, game: game, track: r.trackName, trackId: r.trackId, width: width)
                FigureGrid(figures: [(tr("Scheduled laps"), r.scheduledLaps), (tr("Completed laps"), r.completedLaps), (tr("Distance (mi)"), r.miles), (tr("Drivers"), r.results.isEmpty ? nil : Double(r.results.count)), (tr("Average speed (mph)"), r.results.first { $0.position == 1 }?.speed)]
                    .compactMap { k, v in v.map { (k, number($0)) } })
                VStack(alignment: .leading, spacing: 14) {
                    Segments(options: [(Part.results, r.state == .pre ? tr("The field") : tr("Results")), (.standings, tr("Standings")), (.schedule, tr("Event schedule"))], picked: part) { p in withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { part = p } }
                    Group { switch part { case .results: results(r); case .standings: standings; case .schedule: schedule(r) } }.id(part).transition(.opacity)
                }
                Flow(spacing: 10) {
                    Text(tr("Data and portraits supplied by NASCAR.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).frame(height: 34)
                    OutLink(label: tr("Official race center"), address: r.page)
                }
            } else if !asked { EventNote(text: tr("Loading race details…"), busy: true) } else {
                otherwise()
                let go = { again += 1 }
                Button(tr("Retry NASCAR data"), action: go).buttonStyle(PillButton()).spot("nascar-retry", radius: 19, press: go)
            }
        }
        .task(id: "\(game.id)|\(game.state.rawValue)|\(again)") {
            while !Task.isCancelled {
                let r = await sports.own.nascar.race(game)
                guard !Task.isCancelled else { return }
                withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { race = r ?? race; asked = true }
                guard game.state == .live, (try? await Task.sleep(for: .seconds(30))) != nil else { return }
            }
        }
        .task(id: "\(part)|\(race?.season ?? 0)|\(again)") {
            guard part == .standings, let r = race else { return }
            let t = await sports.own.nascar.standings(r.season, r.series)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { table = t ?? table; tableFailed = t == nil }
        }
    }

    private func number(_ d: Double?) -> String { d.map { $0.formatted(.number.locale(SportsWords.locale)) } ?? "—" }

    @ViewBuilder private func results(_ r: Nascar.Race) -> some View {
        if r.results.isEmpty { EventNote(text: tr("Entrants and starting positions appear when the feed publishes them.")) } else {
            let wide = width > 760
            StandingRows(head: wide ? [tr("Driver"), tr("Starting grid"), tr("Laps"), tr("Laps led"), tr("Gap"), tr("Points"), tr("Status")] : [tr("Driver"), tr("Laps"), tr("Gap")], rows: r.results.map { x in
                let gap = x.position == 1 ? tr("Leader") : x.delta.map { d in Double(d).map { $0.formatted(.number.precision(.fractionLength(0...3)).locale(SportsWords.locale)) } ?? d } ?? "—"
                return row(x.driver, x.position, wide ? [number(x.grid), number(x.laps), number(x.lapsLed), gap, number(x.points), x.status ?? "—"] : [number(x.laps), gap])
            }, column: wide ? 78 : 64) { id in open(r.results.first { $0.id == id }?.driver) }
        }
    }

    @ViewBuilder private var standings: some View {
        if let t = table {
            let wide = width > 760
            StandingRows(head: wide ? [tr("Driver"), tr("Wins"), tr("Top 5"), tr("Top 10"), tr("Starts"), tr("Points")] : [tr("Driver"), tr("Wins"), tr("Points")], rows: t.map { s in
                row(s.driver, s.position, wide ? [number(s.figures.wins), number(s.figures.top5), number(s.figures.top10), number(s.figures.starts), number(s.points)] : [number(s.figures.wins), number(s.points)])
            }) { id in open(t.first { $0.id == id }?.driver) }
        } else if tableFailed {
            HStack(spacing: 12) {
                Text(tr("Standings are unavailable.")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                let go = { tableFailed = false; again += 1 }
                Button(tr("Retry"), action: go).buttonStyle(PillButton()).spot("nascar-table", radius: 19, press: go)
            }
        } else { EventNote(text: tr("Loading standings…"), busy: true) }
    }

    private func row(_ d: Nascar.Driver, _ place: Double?, _ values: [String]) -> StandingRows.Row {
        .init(id: d.id, place: number(place), name: [d.number.map { "#\($0)" }, d.name].compactMap { $0 }.joined(separator: "  "), note: d.team ?? d.make ?? "", image: d.image ?? d.large, short: d.number, values: values)
    }
    private func open(_ d: Nascar.Driver?) { if let d { sports.open(d.athlete, league: game.league) } }

    private func schedule(_ r: Nascar.Race) -> some View {
        VStack(spacing: 0) {
            ForEach(r.sessions) { s in
                HStack {
                    Text(verbatim: s.name).fontWeight(.semibold).foregroundStyle(Theme.ink)
                    Spacer(minLength: 12)
                    Text(verbatim: Date(timeIntervalSince1970: Double(s.startMs) / 1000).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute().locale(SportsWords.locale))).foregroundStyle(Theme.inkMuted)
                }
                .font(.system(size: 13.5)).lineLimit(1).frame(minHeight: 42).accessibilityElement(children: .combine)
            }
        }
        .slab(14)
    }
}
