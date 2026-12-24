import HarborKit
import SwiftUI

/// What an event that isn't two sides against each other is made of: a card of fights, sessions, a field, results.
struct EventContent: View {
    let desk: EventDesk
    let width: CGFloat

    private var sports: SportsModel { desk.sports }

    var body: some View {
        if desk.group == "combat" || desk.group == "boxing", !desk.around.isEmpty { FightCard(desk: desk, width: width) }
        else if let e = desk.published { published(e) }
        else if desk.game.source == "thesportsdb-hub" { if desk.asking { EventNote(text: tr("Loading event details…"), busy: true) } }
        else if let i = desk.info {
            if Nascar.Series(league: desk.game.league) != nil { NascarHub(sports: sports, game: desk.game, width: width) { competition(i) } } else {
                if desk.group == "motorsport", desk.game.league != "F1" { VenuePart(app: sports.app, game: desk.game, width: width) }
                competition(i)
            }
        }
        if desk.game.league == "F1" { F1Hub(sports: sports, game: desk.game, width: width) }
        if let f = desk.game.field, !f.isEmpty, desk.info?.entrants.isEmpty != false, desk.published == nil {
            EventPart(title: desk.game.state == .pre ? tr("Starting field") : tr("Leaderboard"), note: tr("{count} competing", ["count": f.count])) {
                EntrantRows(rows: f.enumerated().map { i, s in .init(id: "\(i)", position: i + 1, name: s.name, note: s.abbr == s.name ? "" : s.abbr, result: s.score, art: s.logo, people: s.members == nil ? person(s) : []) }) { open($0) }
            }
        }
    }

    private func person(_ s: SportsSide) -> [SportsAthlete] {
        SportsPeople.individual.contains(desk.group) ? [SportsAthlete(athleteId: s.athleteId ?? s.id, name: s.name, source: s.athleteSource ?? "espn", image: s.athleteImage)] : []
    }
    private func open(_ a: SportsAthlete) { sports.open(a, league: desk.game.league) }
    private func rows(_ e: [CompetitionInfo.Entrant]) -> [EntrantRow] { e.map { .init(id: $0.id, position: $0.position, name: $0.name, note: $0.team ?? "", result: $0.result, art: $0.athletes?.first?.image, people: $0.athletes ?? []) } }

    // MARK: Races and tournaments

    @ViewBuilder private func competition(_ i: CompetitionInfo) -> some View {
        if i.sessions.count > 1 || desk.game.league == "F1" {
            EventPart(title: tr("Event schedule")) {
                VStack(spacing: 0) {
                    ForEach(i.sessions) { s in
                        HStack(spacing: 14) {
                            Text(verbatim: s.name).fontWeight(.semibold).foregroundStyle(Theme.ink)
                            Spacer(minLength: 8)
                            Text(verbatim: s.status).foregroundStyle(Theme.inkSubtle)
                            Text(verbatim: Date(timeIntervalSince1970: Double(s.startMs) / 1000).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute().locale(SportsWords.locale))).foregroundStyle(Theme.inkMuted).monospacedDigit()
                        }
                        .font(.system(size: 13.5)).lineLimit(1).frame(minHeight: 40).accessibilityElement(children: .combine)
                    }
                }
                .slab(14)
            }
        }
        if !i.entrants.isEmpty { EventPart(title: i.results ? tr("Results") : tr("The field")) { EntrantRows(rows: rows(i.entrants), open: open) } }
        else if let t = i.resultText, !t.isEmpty { EventPart(title: tr("Results")) { Text(verbatim: t).font(Typeface.body).foregroundStyle(Theme.inkMuted).textSelection(.enabled) } }
        else if desk.game.field?.isEmpty != false {
            EventNote(text: desk.asking ? tr("Loading event schedule…") : desk.game.state == .post ? tr("Results are not available yet.") : tr("Entrants and starting positions appear when the feed publishes them."), busy: desk.asking)
        }
        if let v = i.venue, i.source == "thesportsdb" {
            HStack(spacing: 16) {
                if let p = v.image { CardPicture(p, width: 180, height: 110).frame(width: 180, height: 110).clipShape(.rect(cornerRadius: 10)) }
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: v.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                    if let l = v.location, !l.isEmpty { Text(verbatim: l).font(Typeface.body).foregroundStyle(Theme.inkMuted) }
                    if let w = v.website { OutLink(label: tr("Venue website"), address: w) }
                }
                Spacer(minLength: 0)
            }
            .slab(14)
        }
        if let d = i.description, !d.isEmpty { LongText(title: tr("Event details"), text: d) }
        let site = i.website ?? desk.league?.site
        if site != nil || i.sourceUrl != nil {
            Flow(spacing: 10) {
                if let site { OutLink(label: tr("Competition website"), address: site) }
                if let s = i.sourceUrl { OutLink(label: "TheSportsDB", address: s) }
            }
        }
    }

    // MARK: As TheSportsDB publishes it

    @ViewBuilder private func published(_ e: PublishedEvent) -> some View {
        if ScoreTable.isUseful(e.game, desk.group) { ScoreGrid(game: e.game, sport: desk.group) }
        let facts = [(tr("Venue"), e.venue ?? e.game.context?.venue ?? ""), (tr("Season"), e.season ?? ""), (tr("Round"), e.round ?? "")].filter { !$0.1.isEmpty }
        if !facts.isEmpty { FactFlow(facts: facts) }
        if let d = e.description, !d.isEmpty { LongText(title: tr("Event details"), text: d) }
        let c = e.classification
        if !c.isEmpty { EventPart(title: tr("Results")) { EntrantRows(rows: rows(c), open: open) } }
        else if let t = e.resultText, !t.isEmpty { EventPart(title: tr("Results")) { Text(verbatim: t).font(Typeface.body).foregroundStyle(Theme.inkMuted).textSelection(.enabled) } }
        VStack(alignment: .leading, spacing: 12) {
            Flow(spacing: 10) {
                if let v = e.videoUrl { OutLink(label: tr("View video"), address: v) }
                OutLink(label: tr("Event source"), address: e.sourceUrl)
            }
            Text(tr("Published schedule and results from TheSportsDB. Live tracking is not provided by this feed.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
        }
    }
}

struct FactFlow: View {
    let facts: [(String, String)]

    var body: some View {
        Flow(spacing: 28) {
            ForEach(facts, id: \.0) { k, v in
                VStack(alignment: .leading, spacing: 3) {
                    Text(k).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                    Text(verbatim: v).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).textSelection(.enabled)
                }
                .padding(.vertical, 4).accessibilityElement(children: .combine)
            }
        }
    }
}

/// A long description, four lines of it until asked for more.
struct LongText: View {
    var title: String?
    let text: String
    @State private var whole = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let long = text.count > 420, turn = { withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { whole.toggle() } }
        VStack(alignment: .leading, spacing: 12) {
            if let title { Text(title).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink) }
            Text(verbatim: text).font(Typeface.lead).foregroundStyle(Theme.ink.opacity(0.8)).lineSpacing(4).lineLimit(whole || !long ? nil : 4).textSelection(.enabled).frame(maxWidth: 760, alignment: .leading)
            if long { Button(whole ? tr("Show less") : tr("Show more"), action: turn).buttonStyle(PillButton()).spot("text:\(title ?? "")", radius: 19, press: turn) }
        }
    }
}

struct EntrantRow: Identifiable {
    var id: String
    var position: Int?
    var name: String
    var note: String
    var result: String
    var art: String?
    var people: [SportsAthlete]
}

/// A field or a table of results, ten first (event-field.tsx).
struct EntrantRows: View {
    let rows: [EntrantRow]
    let open: (SportsAthlete) -> Void
    @State private var all = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVStack(spacing: 0) {
                ForEach(rows.prefix(all ? rows.count : 10)) { r in
                    HStack(spacing: 14) {
                        Text(verbatim: r.position.map(String.init) ?? "–").font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.inkSubtle).frame(width: 26, alignment: .leading)
                        SportsMark([r.art], size: 30) { Image(systemName: "person.fill").font(.system(size: 12)).foregroundStyle(Theme.inkSubtle) }.background(Theme.fill, in: .circle).clipShape(.circle)
                        VStack(alignment: .leading, spacing: 1) {
                            if r.people.isEmpty { Text(verbatim: r.name).foregroundStyle(Theme.ink) } else {
                                HStack(spacing: 6) {
                                    ForEach(Array(r.people.enumerated()), id: \.offset) { i, a in
                                        if i > 0 { Text(verbatim: "/").foregroundStyle(Theme.inkSubtle) }
                                        let go = { open(a) }
                                        Button(action: go) { Text(verbatim: a.name).foregroundStyle(Theme.ink).contentShape(Rectangle()) }.buttonStyle(.plain).spot("entrant:\(r.id):\(i)", radius: 8, press: go)
                                    }
                                }
                            }
                            if !r.note.isEmpty { Text(verbatim: r.note).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
                        }
                        .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(verbatim: r.result).monospacedDigit().foregroundStyle(Theme.inkMuted).lineLimit(1)
                    }
                    .font(.system(size: 14, weight: .medium)).padding(.horizontal, 14).frame(minHeight: 46)
                }
            }
            .padding(.vertical, 6).background(Theme.fillWell, in: .rect(cornerRadius: Theme.panelRadius))
            if rows.count > 10 {
                let turn = { withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { all.toggle() } }
                Button(all ? tr("Show less") : tr("Show all {count}", ["count": rows.count]), action: turn).buttonStyle(PillButton()).spot("all-entrants", radius: 19, press: turn)
            }
        }
    }
}

/// The bouts of a fight night, by the part of the card they are on (fight-card.tsx).
struct FightCard: View {
    let desk: EventDesk
    let width: CGFloat

    var body: some View {
        ForEach(FightInfo.Section.allCases, id: \.self) { s in
            let bouts = desk.around.filter { (desk.fights[$0.id]?.section ?? .card) == s }.stableSortedByOrder { desk.fights[$0.id]?.order ?? 99 }
            if !bouts.isEmpty {
                EventPart(title: words(s), note: bouts.map(\.startMs).min().map { Date(timeIntervalSince1970: Double($0) / 1000).formatted(.dateTime.hour().minute().locale(SportsWords.locale)) }) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: min(420, width)), spacing: 12)], spacing: 12) {
                        ForEach(bouts) { b in Bout(game: b, league: desk.league, weight: desk.fights[b.id]?.weight ?? "") { desk.sports.show(bout: b) } }
                    }
                }
                .transition(.opacity)
            }
        }
    }

    private func words(_ s: FightInfo.Section) -> String {
        switch s {
        case .main: tr("Main card")
        case .prelims: tr("Prelims")
        case .early: tr("Early prelims")
        case .card: tr("Fight card")
        }
    }
}

private extension Array where Element == SportsGame {
    func stableSortedByOrder(_ order: (SportsGame) -> Int) -> [SportsGame] { enumerated().sorted { (order($0.element), $0.offset) < (order($1.element), $1.offset) }.map(\.element) }
}

private struct Bout: View {
    let game: SportsGame
    let league: SportsLeague?
    let weight: String
    let press: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: press) {
            HStack(spacing: 12) {
                face(game.home)
                VStack(spacing: 3) {
                    Text(verbatim: game.home.name).foregroundStyle(tint(game.home)); Text(tr("vs")).font(Typeface.small).foregroundStyle(Theme.inkSubtle); Text(verbatim: game.away.name).foregroundStyle(tint(game.away))
                    let note = [weight, game.state == .pre ? "" : game.detail].filter { !$0.isEmpty }.joined(separator: " · ")
                    if !note.isEmpty { Text(verbatim: note).font(Typeface.small).foregroundStyle(Theme.inkSubtle).padding(.top, 2) }
                }
                .font(.system(size: 14, weight: .semibold)).lineLimit(1).frame(maxWidth: .infinity)
                face(game.away)
            }
            .padding(12).background(over ? Theme.fill : Theme.fillWell, in: .rect(cornerRadius: Theme.panelRadius)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.animation(Motion.quick, value: over)
        .spot("bout:\(game.id)", radius: Theme.panelRadius + 4, press: press)
    }

    private func tint(_ s: SportsSide) -> Color { game.state == .post && !s.winner && (game.home.winner || game.away.winner) ? Theme.inkMuted : Theme.ink }
    private func face(_ s: SportsSide) -> some View {
        SportsMark([s.athleteImage, s.logo], size: 64) { Image(systemName: "person.fill").font(.system(size: 24)).foregroundStyle(Theme.inkSubtle) }.background(Theme.fill, in: .circle).clipShape(.circle)
    }
}
