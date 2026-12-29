import HarborKit
import SwiftUI

/// A match of an esports title (esports-match.tsx): where it is shown, its maps, and who plays.
struct EsportsMatchPart: View {
    let desk: EventDesk
    let width: CGFloat

    var body: some View {
        if let m = desk.match {
            let d = desk.squads
            if m.state != .post { broadcasts(m, d) }
            if let maps = d?.maps, !maps.isEmpty { EventPart(title: tr("Maps")) { grid(maps, m) } }
            if let d, !d.players.isEmpty {
                EventPart(title: d.players.contains { !$0.figures.isEmpty } ? tr("Players & match stats") : tr("Roster"), note: d.currentSquad ? tr("Current roster") : nil) {
                    VStack(alignment: .leading, spacing: 24) {
                        squad(m.teams[0].name, d.players.filter(\.home))
                        squad(m.teams[1].name, d.players.filter { !$0.home })
                    }
                }
            } else if desk.asking { EventNote(text: tr("Loading players…"), busy: true) }
            VStack(alignment: .leading, spacing: 12) {
                OutLink(label: m.title == .dota2 && m.state == .post ? tr("Full match statistics") : tr("Match center"), address: m.page)
                Text(tr("Match data is supplied by the linked source. Live player positions are shown only when reported by the provider.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// A broadcast opens where its organizer shows it.
    private func broadcasts(_ m: Esports.Match, _ d: EsportsDetail?) -> some View {
        var seen = Set<String>()
        let streams = (m.streams + (d?.streams ?? [])).filter { seen.insert($0.url).inserted }
        return EventPart(title: tr("Watch the action"), note: streams.isEmpty ? nil : tr("Broadcasts listed for this match.")) {
            Flow(spacing: 8) {
                ForEach(streams) { s in
                    let go = { EsportsLinks.open(s.url) }
                    Button(action: go) { Label { Text(verbatim: s.title) } icon: { Image(systemName: "play.tv") } }.buttonStyle(PillButton(large: true)).spot("stream:\(s.url)", radius: 21, press: go)
                }
                if streams.isEmpty {
                    ForEach(m.searches, id: \.site) { x in OutLink(label: "\(tr("Search")) · \(x.site)", address: x.url) }
                }
            }
        }
    }

    private func grid(_ maps: [EsportsDetail.Map], _ m: Esports.Match) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 12)], alignment: .leading, spacing: 12) {
            ForEach(maps) { map in
                VStack(alignment: .leading, spacing: 10) {
                    HStack { Text(verbatim: map.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink); Spacer(minLength: 8); Text(state(map.state)).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
                    ForEach(0..<2, id: \.self) { i in
                        let mine = map.scores.indices.contains(i) ? map.scores[i] : nil, other = map.scores.indices.contains(1 - i) ? map.scores[1 - i] : nil
                        HStack {
                            Text(verbatim: m.teams[i].name)
                            Spacer(minLength: 8)
                            Text(verbatim: mine.map(String.init) ?? "–").fontWeight(.bold).monospacedDigit()
                        }
                        .font(.system(size: 13.5)).foregroundStyle((mine ?? 0) > (other ?? 0) ? Theme.ink : Theme.inkMuted)
                    }
                }
                .lineLimit(1).slab(14).accessibilityElement(children: .combine)
            }
        }
    }

    private func state(_ s: String) -> String {
        switch s { case "finished", "completed": tr("Final"); case "current", "inProgress": tr("Live"); case "upcoming", "unstarted": tr("Upcoming"); default: Words.current.text(s) }
    }

    @ViewBuilder private func squad(_ name: String, _ players: [EsportsDetail.Player]) -> some View {
        if !players.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: name).font(Typeface.heading).foregroundStyle(Theme.ink)
                VStack(spacing: 0) { ForEach(players) { row($0) } }.padding(.vertical, 6).background(Theme.fillWell, in: .rect(cornerRadius: Theme.panelRadius))
            }
        }
    }

    private func row(_ p: EsportsDetail.Player) -> some View {
        let leads = p.accountId != nil || p.page != nil, go = { open(p) }
        return Button(action: go) {
            HStack(spacing: 14) {
                SportsMark([p.image], size: 34) { Image(systemName: "person.fill").font(.system(size: 13)).foregroundStyle(Theme.inkSubtle) }.background(Theme.fill, in: .circle).clipShape(.circle)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: p.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    if let n = p.note, !n.isEmpty { Text(verbatim: n).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
                }
                Spacer(minLength: 12)
                HStack(spacing: 18) {
                    ForEach(p.figures.prefix(max(1, Int((width - 260) / 84))), id: \.label) { f in
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(verbatim: f.value).font(.system(size: 13.5, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ink)
                            Text(verbatim: Words.current.text(f.label)).font(Typeface.caption).foregroundStyle(Theme.inkSubtle)
                        }
                        .frame(minWidth: 52, alignment: .trailing)
                    }
                }
            }
            .lineLimit(1).padding(.horizontal, 14).frame(minHeight: 54).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!leads)
        .spot("player:\(p.id)", on: leads, radius: 12, press: go)
        .accessibilityElement(children: .combine)
    }

    private func open(_ p: EsportsDetail.Player) {
        if let a = p.accountId { desk.sports.open(SportsAthlete(athleteId: a, name: p.name, source: "opendota", image: p.image), league: desk.game.league) }
        else if let u = p.page { EsportsLinks.open(u) }
    }
}
