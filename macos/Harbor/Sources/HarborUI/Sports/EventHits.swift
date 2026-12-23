import HarborKit
import SwiftUI

/// Fixtures the search box found (sports-row.tsx); each leads to Sports.
struct EventHits: View {
    let model: AppModel
    let nav: CardNav
    let hits: [SportsHit]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Sports")).font(Typeface.heading).foregroundStyle(Theme.ink)
            if model.extras.sports.hasChannels == false { Text(tr("Set up Live TV to watch these events.")).font(Typeface.body).foregroundStyle(Theme.inkSubtle) }
            VStack(spacing: 2) {
                ForEach(hits) { h in
                    CardButton(id: CardID(row: "sports", item: h.id), nav: nav, press: { _ in open() }) { lit in
                        HStack(spacing: 16) {
                            Group {
                                if let picture = h.thumb ?? h.poster { CardPicture(picture, width: 96, height: 60) } else {
                                    SportsMark([h.badge], size: 46) { Image(systemName: "trophy").font(.system(size: 18)).foregroundStyle(Theme.inkSubtle) }
                                }
                            }
                            .frame(width: 96, height: 60).background(Theme.elevated)
                                .clipShape(.rect(cornerRadius: 10))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: h.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                                Text(verbatim: [h.league, date(h.startMs)].filter { !$0.isEmpty }.joined(separator: " · ")).font(Typeface.small).foregroundStyle(Theme.inkMuted)
                            }
                            .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(10).background(Theme.raised.opacity(lit ? 0.7 : 0), in: .rect(cornerRadius: 14)).contentShape(Rectangle())
                        .animation(Motion.quick, value: lit)
                    }
                }
            }
            .padding(.horizontal, -10)
        }
        .frame(maxWidth: 760, alignment: .leading)
        .padding(.horizontal, Theme.pageInset)
        .id("sports")
    }

    private func open() { model.browse?.search.remember(); model.goTo(.sports) }
    private func date(_ ms: Int) -> String {
        Date(timeIntervalSince1970: Double(ms) / 1000).formatted(.dateTime.day().month(.abbreviated).year().locale(SportsWords.locale))
    }
}
