import HarborKit
import SwiftUI

/// What a tournament's wiki and video channel add to its page (esports-event-sections.tsx).
@MainActor
@Observable
final class CupExtras {
    private(set) var facts: CupFacts?
    private(set) var clips: [AthleteClip] = []

    func load(_ cup: Esports.Cup, _ sports: SportsModel, reduce: Bool) async {
        async let read = sports.wiki.facts(cup)
        async let films = sports.tube.clips(of: cup)
        let f = await read
        guard !Task.isCancelled else { return }
        withAnimation(Motion.pick(Motion.open, reduce: reduce)) { facts = f }
        let c = await films
        guard !Task.isCancelled else { return }
        withAnimation(Motion.pick(Motion.open, reduce: reduce)) { clips = c }
    }
}

/// The licence asks for the source beside everything read there.
struct WikiCredit: View {
    let facts: CupFacts
    var body: some View {
        HStack(spacing: 10) {
            Text(verbatim: "\(tr("Source")): \(CupFacts.credit)").font(Typeface.small).foregroundStyle(Theme.inkSubtle)
            if !facts.page.isEmpty { OutLink(label: URL(string: facts.page)?.host() ?? facts.page, address: facts.page) }
        }
    }
}

/// One tree of matches, round beside round; it moves sideways where it is wider than the page.
struct CupTree: View {
    let rounds: [CupFacts.Round]

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 18) {
                ForEach(rounds, id: \.number) { r in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(verbatim: "\(tr("Round")) \(r.number)").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkMuted)
                        ForEach(r.matches) { match($0) }
                    }
                    .frame(width: 236, alignment: .leading)
                }
            }
            .padding(.bottom, 4)
        }
        .scrollIndicators(.never)
    }

    private func match(_ m: CupFacts.Match) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(m.sides.enumerated()), id: \.offset) { _, s in
                HStack(spacing: 10) {
                    Text(verbatim: s.name ?? tr("TBD")).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(verbatim: s.score).monospacedDigit()
                }
                .font(.system(size: 14, weight: s.winner ? .bold : .regular))
                .foregroundStyle(s.winner ? Theme.ink : Theme.inkMuted)
            }
            if !m.maps.isEmpty {
                Flow(spacing: 8) {
                    ForEach(Array(m.maps.enumerated()), id: \.offset) { _, x in
                        HStack(spacing: 5) {
                            if let n = x.name { Text(verbatim: n) }
                            if let s = x.scores, s.count == 2 { Text(verbatim: "\(s[0]):\(s[1])").monospacedDigit().foregroundStyle(Theme.inkMuted) }
                        }
                        .font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.fillWell, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

/// Who won how much, the first three brighter.
struct CupPrizes: View {
    let prizes: [CupFacts.Prize]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(prizes.prefix(16).enumerated()), id: \.offset) { i, p in
                let podium = (p.rank ?? 9) <= 3
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(verbatim: p.place).monospacedDigit().frame(width: 74, alignment: .leading).foregroundStyle(podium ? Theme.ink : Theme.inkSubtle)
                    Text(verbatim: p.teams.joined(separator: ", ")).foregroundStyle(podium ? Theme.ink : Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if let m = p.usd { Text(verbatim: m.formatted(.currency(code: "USD").precision(.fractionLength(0)).locale(SportsWords.locale))).monospacedDigit().foregroundStyle(podium ? Theme.ink : Theme.inkMuted) }
                }
                .font(.system(size: 14, weight: podium ? .semibold : .regular))
                .padding(.vertical, 10)
                .overlay(alignment: .top) { if i > 0 { Rectangle().fill(Theme.ink.opacity(0.08)).frame(height: 1) } }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// The maps it is played on, each with its drawing where there is one.
struct CupMaps: View {
    let grounds: [CupFacts.Ground]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130, maximum: 180), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
            ForEach(grounds) { n in
                VStack(alignment: .leading, spacing: 7) {
                    Color.clear.aspectRatio(16 / 10, contentMode: .fit)
                        .overlay {
                            GeometryReader { g in
                                SportsMark([n.map?.image, n.map?.fallbackImage], size: max(g.size.width, g.size.height)) { Image(systemName: "map").font(.system(size: 22, weight: .light)).foregroundStyle(Theme.inkSubtle) }
                                    .frame(width: g.size.width, height: g.size.height)
                            }
                        }
                        .background(Theme.fillWell).clipShape(.rect(cornerRadius: 12))
                    Text(verbatim: n.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
