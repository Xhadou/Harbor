import HarborKit
import SwiftUI

/// The great tournaments of the titles shown, and the publisher's own schedule for a title without one (esports-events-row.tsx).
struct CupRow: View {
    enum Item: Identifiable, Equatable {
        case cup(Esports.Cup), publisher(SportsData.EsportsTitle)
        var id: String { switch self { case .cup(let c): c.id; case .publisher(let t): "publisher:\(t.id)" } }
    }
    static let row = "cups"

    @MainActor static func items(_ s: SportsModel, _ titles: [Esports.Title]) -> [Item] {
        let cups = s.cups.filter { titles.contains($0.title) }.prefix(18), have = Set(cups.map(\.title)), answered = Set(s.esports.map(\.title))
        return cups.map(Item.cup) + titles.filter { answered.contains($0) && !have.contains($0) }.compactMap { $0.info(s.data) }.map(Item.publisher)
    }

    let sports: SportsModel
    let nav: CardNav
    let items: [Item]
    let sizes: CardSizes

    var body: some View {
        if !items.isEmpty {
            let height = GameCard.height(sizes.wide)
            RowSlot(id: Self.row, height: height + 22 + CardSizes.headGap, first: true) {
                VStack(alignment: .leading, spacing: CardSizes.headGap) {
                    RowHeading(title: tr("Tournaments"), kicker: tr("Upcoming"))
                    Strip(row: Self.row, items: items, nav: nav, cell: sizes.wide, height: height) { i, rect in open(i, rect) } card: { i, _, lit in CupCard(item: i, sports: sports, width: sizes.wide, lit: lit) }
                }
            }
            .transition(.opacity)
        }
    }

    private func open(_ i: Item, _ rect: CGRect?) {
        switch i {
        case .cup(let c): sports.open(c, from: rect)
        case .publisher(let t): if let u = t.officialUrl { EsportsLinks.open(u) }
        }
    }
}

private struct CupCard: View {
    let item: CupRow.Item
    let sports: SportsModel
    let width: CGFloat
    let lit: Bool

    var body: some View {
        let h = GameCard.picture(width)
        VStack(alignment: .leading, spacing: 8) {
            face(h).frame(width: width, height: h).clipShape(.rect(cornerRadius: Theme.cardRadius)).lift(lit, width: width)
            VStack(alignment: .leading, spacing: 3) {
                switch item {
                case .cup(let c):
                    Text(verbatim: c.name).font(Typeface.cardTitle).foregroundStyle(Theme.ink)
                    HStack(spacing: 5) {
                        Text(verbatim: c.dates())
                        if let p = c.prizeText { Text(verbatim: "·"); Image(systemName: "trophy").font(.system(size: 10)); Text(verbatim: p) }
                    }
                    .font(Typeface.cardCaption).foregroundStyle(Theme.inkMuted)
                    Text(verbatim: c.series ?? c.title.info(sports.data)?.name ?? "").font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                case .publisher(let t):
                    Text(tr("Official schedule")).font(Typeface.cardTitle).foregroundStyle(Theme.ink)
                    // Rocket League's schedule is only its publisher's page.
                    Text(t.id == Esports.Title.rocketleague.rawValue ? tr("Official schedule available") : tr("No matches in the current schedule.")).font(Typeface.cardCaption).foregroundStyle(Theme.inkMuted)
                    Text(verbatim: t.name).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                }
            }
            .lineLimit(1)
            .frame(width: width, height: GameCard.words, alignment: .topLeading)
            .belowLift(lit, width: width, height: h)
        }
        .frame(width: width, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func face(_ h: CGFloat) -> some View {
        let title = switch item { case .cup(let c): c.title.info(sports.data); case .publisher(let t): SportsData.EsportsTitle?.some(t) }
        return ZStack {
            SportScene(group: "esports", width: width, height: h)
            CardPicture(title?.art, width: width, height: h)
            LinearGradient(colors: [.black.opacity(0.35), .black.opacity(0.72)], startPoint: .top, endPoint: .bottom)
            if case .cup(let c) = item, c.logo?.isEmpty == false { SportsMark([c.logo], size: h * 0.42) { if let title { GameMark(title: title, width: width * 0.4, height: h * 0.24) } }.offset(y: -h * 0.06) }
            else if let title { GameMark(title: title, width: width * 0.46, height: h * 0.28).foregroundStyle(Theme.ink) }
        }
        .overlay(alignment: .topLeading) {
            if case .cup(let c) = item {
                HStack(spacing: 6) {
                    if c.liveCount > 0 { LiveBadge() }
                    if let chip = c.chip { Text(verbatim: chip).foregroundStyle(Theme.ink) }
                }
                .font(.system(size: 11, weight: .semibold)).fixedSize().padding(10)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if case .cup(let c) = item, !c.teams.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(c.teams.prefix(4).enumerated()), id: \.offset) { _, t in SportsMark([t.logo], size: min(20, h * 0.14)) { Image(systemName: "shield").font(.system(size: min(11, h * 0.08))).foregroundStyle(Theme.inkMuted) } }
                    if c.teams.count > 4 { Text(verbatim: "+\(c.teams.count - 4)").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.inkMuted) }
                }
                .padding(10)
            }
        }
    }
}

extension Esports.Cup {
    /// "20 – 28 Dec", or the one day.
    @MainActor func dates(year: Bool = false) -> String {
        guard let startMs else { return "" }
        let from = Date(timeIntervalSince1970: Double(startMs) / 1000), to = Date(timeIntervalSince1970: Double(max(endMs ?? startMs, startMs)) / 1000), l = SportsWords.locale
        if Calendar.current.isDate(from, inSameDayAs: to) { return from.formatted(year ? .dateTime.day().month(.abbreviated).year().locale(l) : .dateTime.day().month(.abbreviated).locale(l)) }
        return (from..<to).formatted(year ? .interval.day().month(.abbreviated).year().locale(l) : .interval.day().month(.abbreviated).locale(l))
    }
    /// Its source names no currency.
    @MainActor var prizeText: String? { prize.flatMap { $0 > 0 ? $0.formatted(.number.notation(.compactName).precision(.fractionLength(0...1)).locale(SportsWords.locale)) : nil } }
}
