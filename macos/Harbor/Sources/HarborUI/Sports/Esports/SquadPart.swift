import HarborKit
import SwiftUI

/// Where a team of the esports schedules stands in the ranking, how it did and what it plays next (TeamMatches in esports-teams.tsx).
struct SquadPart: View {
    let sports: SportsModel
    let team: SportsTeam
    let matches: [Esports.Match]
    let rankings: Esports.Rankings?
    let width: CGFloat

    var body: some View {
        let own = rankings?.teams.first { $0.id == team.teamId }, done = Array(matches.filter { $0.state == .post }.prefix(8)), next = matches.filter { $0.state != .post }
        VStack(alignment: .leading, spacing: 32) {
            if own == nil {
                FigureGrid(figures: [(tr("Live now"), next.count { $0.state == .live }), (tr("Upcoming"), next.count { $0.state == .pre }), (tr("Recent results"), done.count)].map { ($0.0, "\($0.1)") })
            }
            if let own, let r = rankings {
                EventPart(title: tr("Ranking details"), note: tr("This ranking is supplied by Bo3.gg.")) {
                    let near = r.beside(own.id)
                    if !near.isEmpty {
                        FactFlow(facts: near.map { n in ("\(n.rank < own.rank ? tr("Points behind") : tr("Points ahead")) #\(n.rank) \(n.name)", abs((own.points ?? 0) - (n.points ?? 0)).formatted(.number.precision(.fractionLength(0...2)).locale(SportsWords.locale))) }).slab()
                    }
                    OutLink(label: r.label(sports), address: r.page)
                }
            }
            if !next.isEmpty { EventPart(title: tr("Matches")) { lines(next) } }
            EventPart(title: tr("Recent results"), note: done.isEmpty ? nil : tr("Form shown here covers completed matches in the current feed.")) {
                if done.isEmpty { EventNote(text: tr("No completed matches in the current feed.")) } else { lines(done) }
            }
        }
    }

    private func lines(_ m: [Esports.Match]) -> some View { VStack(spacing: 0) { ForEach(m) { SquadLine(sports: sports, match: $0, narrow: width < 640) } } }
}

extension Esports.Rankings {
    /// Whose ranking it is, and of which day.
    @MainActor func label(_ sports: SportsModel) -> String {
        let day = Days.date(asOf)?.formatted(.dateTime.day().month(.abbreviated).year().locale(SportsWords.locale)) ?? asOf
        return [source, isOfficial ? tr("Official ranking") : tr("Provider ranking"), day, stale ? tr("Saved schedule") : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
