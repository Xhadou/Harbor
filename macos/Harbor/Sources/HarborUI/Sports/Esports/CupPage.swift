import HarborKit
import SwiftUI

/// The tournament above its matches (esports-event-page.tsx): when it is, who plays in it, and what the schedules have of it.
struct CupPage: View {
    let model: AppModel
    let sports: SportsModel
    let cup: Esports.Cup
    let active: Bool
    @State private var stage: String?
    @State private var phase = Phase.all
    @State private var more = CupExtras()
    enum Phase: Hashable { case all, upcoming, results }

    var body: some View {
        let title = cup.title.info(sports.data), mine = sports.esports.first { $0.title == cup.title }?.matches.filter(cup.has) ?? []
        let now = Esports.current(mine, now: sports.now).filter { $0.state == .live }
        SubjectPage(model: model, active: active, kicker: cup.series ?? title?.name ?? "", title: cup.name, lines: [[title?.name ?? "", cup.dates(year: true), cup.chip ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")],
                    group: "esports", banner: title?.art, searching: .constant(false)) {
            SportsMark([cup.logo], size: 116) { if let title { GameMark(title: title, width: 116, height: 60).foregroundStyle(Theme.ink) } }
        } actions: {
            if let m = now.first ?? mine.filter({ $0.state == .pre && $0.startMs >= sports.now }).min(by: { $0.startMs < $1.startMs }) {
                let go = { sports.open(m.game) }
                Button(action: go) { Label(tr("Match center"), systemImage: "sportscourt") }.buttonStyle(PillButton(on: true, large: true)).spot("main", radius: 22, press: go)
            }
            if let u = cup.page { OutLink(label: URL(string: u)?.host() ?? u, address: u, large: true) }
        } content: { w in
            if !now.isEmpty { EventPart(title: tr("Live now")) { lines(now, w) } }
            overview
            EventPart(title: tr("Teams"), note: cup.teams.isEmpty ? nil : tr("{count} competing", ["count": cup.teams.count])) {
                if cup.teams.isEmpty { EventNote(text: tr("Teams will appear when this competition announces its participants.")) }
                PeopleGrid(people: cup.teams.enumerated().map { i, t in .init(id: "\(i)", name: t.name, note: "", image: t.logo, symbol: "shield", round: false) }) { id in
                    guard let t = Int(id).map({ cup.teams[$0] }) else { return }
                    let team = SportsTeam(cup.title, id: t.id, name: t.name, logo: t.logo)
                    if team.title != nil { sports.open(team) }
                }
            }
            if let f = more.facts {
                ForEach(Array(f.trees.enumerated()), id: \.offset) { _, t in EventPart(title: tr("Results")) { CupTree(rounds: t); WikiCredit(facts: f) } }
            }
            if !mine.isEmpty {
                EventPart(title: tr("Matches")) {
                    if more.facts?.listOnly == true { EventNote(text: tr("Match list only; bracket structure is not available for this title.")) }
                    schedule(mine, w)
                }
            }
            let grounds = more.facts?.grounds(cup.title, sports.data) ?? []
            if !more.clips.isEmpty || !grounds.isEmpty {
                EventPart(title: tr("Media")) {
                    if !more.clips.isEmpty { ClipGrid(model: model, clips: more.clips) }
                    if !grounds.isEmpty { CupMaps(grounds: grounds).padding(.top, more.clips.isEmpty ? 0 : 10) }
                }
            }
            if let f = more.facts, case let prizes = f.prizes.filter({ $0.usd != nil || !$0.teams.isEmpty }), !prizes.isEmpty {
                EventPart(title: tr("Prize pool")) { CupPrizes(prizes: prizes).slab(); WikiCredit(facts: f) }
            }
            if let b = title?.broadcasts, !b.isEmpty {
                EventPart(title: tr("Where to watch")) {
                    Flow(spacing: 8) {
                        ForEach(b, id: \.url) { b in
                            let go = { EsportsLinks.open(b.url) }
                            Button(action: go) { Label { Text(verbatim: b.title) } icon: { Image(systemName: "play.tv") } }.buttonStyle(PillButton()).spot("channel:\(b.url)", radius: 19, press: go)
                        }
                        if let u = title?.officialUrl { OutLink(label: tr("Official schedule"), address: u) }
                    }
                }
            }
            Text(tr("Logos belong to their owners. Coverage and regional viewing availability vary.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
        }
        .onAppear { sports.appear() }
        .onDisappear { sports.disappear() }
        .task(id: cup) { await more.load(cup, sports, reduce: model.reduceMotion) }
    }

    @ViewBuilder private var overview: some View {
        let f = more.facts
        let prize = f?.usd.map { $0.formatted(.currency(code: "USD").precision(.fractionLength(0)).locale(SportsWords.locale)) } ?? cup.prizeText ?? ""
        let facts = [(tr("Date"), cup.dates(year: true)), (tr("Location"), f?.place ?? ""), (tr("Venue"), f?.venueUrl == nil ? f?.venue ?? "" : ""), (tr("Host"), f?.hosts.joined(separator: ", ") ?? ""),
                     (tr("Prize pool"), prize), (tr("Format"), f?.format ?? ""), (tr("Teams"), f?.teams.map(String.init) ?? "")].filter { !$0.1.isEmpty }
        if !facts.isEmpty {
            EventPart(title: tr("Overview")) {
                VStack(alignment: .leading, spacing: 14) {
                    FactFlow(facts: facts)
                    if let v = f?.venue, let u = f?.venueUrl { OutLink(label: v, address: u) }
                }
                .frame(maxWidth: .infinity, alignment: .leading).slab()
                if let f { WikiCredit(facts: f) }
            }
        }
    }

    /// Its matches day by day, of one stage and only to come or done where that is picked.
    @ViewBuilder private func schedule(_ all: [Esports.Match], _ w: CGFloat) -> some View {
        var seen = Set<String>()
        let stages = all.compactMap(\.event.stage).filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(12)
        let shown = all.filter { m in (stage == nil || m.event.stage == stage) && (phase == .all || (m.state == .post) == (phase == .results)) }.sorted { ($0.startMs, $0.id) < ($1.startMs, $1.id) }
        let days = Dictionary(grouping: shown) { sports.days.stamp($0.startMs) }
        if stages.count > 1 { PartPicker(model: model, parts: [(String?.none, tr("All"))] + stages.map { ($0, $0) }, part: $stage) }
        PartPicker(model: model, parts: [(Phase.all, tr("All")), (.upcoming, tr("Upcoming")), (.results, tr("Results"))], part: $phase)
        if shown.isEmpty { EventNote(text: tr("No matches in the current schedule.")) }
        ForEach(days.keys.sorted(), id: \.self) { d in
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: Days.weekday(isoDay(d)) ?? "").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.inkMuted)
                lines(days[d]!, w)
            }
        }
    }

    private func lines(_ m: [Esports.Match], _ w: CGFloat) -> some View { VStack(spacing: 0) { ForEach(m) { SquadLine(sports: sports, match: $0, narrow: w < 640) } } }
}

/// A match in a page of spots.
struct SquadLine: View {
    let sports: SportsModel
    let match: Esports.Match
    let narrow: Bool
    @State private var over = false

    var body: some View {
        let go = { sports.open(match.game) }
        Button(action: go) { EsportsLine(sports: sports, match: match, narrow: narrow, lit: over).padding(.horizontal, 12) }
            .buttonStyle(.plain).frame(height: EsportsArena.line).onHover { over = $0 }
            .panelMenu { GameMenu(sports: sports, game: match.game) }
            .spot("match:\(match.id)", radius: 14, press: go)
    }
}
