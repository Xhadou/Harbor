import HarborKit
import Observation
import SwiftUI

/// Over the page's rows.
struct AroundTop: View {
    let model: AppModel
    let session: BrowseSession
    let around: AroundModel
    let nav: CardNav
    let sizes: CardSizes

    var body: some View {
        let tiles = around.tiles, chips = around.chips
        if !tiles.isEmpty || !chips.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                if !tiles.isEmpty {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(maximum: 236), spacing: 12, alignment: .top), count: columns(tiles.count)), alignment: .leading, spacing: 12) {
                        ForEach(tiles) { t in
                            if let title = t.title {
                                CardButton(id: CardID(row: "facts", item: t.id), nav: nav, press: { rect in model.open(title, from: rect.map { PageOrigin(rect: $0, art: title.poster) }) }) { FactTile(tile: t, lit: $0) }
                            } else { FactTile(tile: t, lit: false) }
                        }
                    }
                }
                if !chips.isEmpty {
                    FlowLine(spacing: 8) {
                        ForEach(chips) { c in
                            if let go = c.go {
                                CardButton(id: CardID(row: "chips", item: c.id), nav: nav, press: { follow(go, $0) }) { FactChip(text: c.text, opens: true, lit: $0) }
                            } else { FactChip(text: c.text, opens: false, lit: false) }
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.pageInset)
            .transition(.opacity)
        }
        if let list = around.honours {
            TitleRow(model: model, session: session, nav: nav, row: "honoured", title: Words.current.text(list.curator), kicker: tr("Top ten films of {year}", ["year": year]), items: around.honoured, sizes: sizes, first: true,
                     all: { model.open(.curated(list.id), from: nil) })
                .transition(.opacity)
        }
        if !around.canon.isEmpty {
            TitleRow(model: model, session: session, nav: nav, row: "canon", title: tr("The canon"),
                     kicker: around.kind == "tv" ? tr("The series that carried {name} beyond its own borders", ["name": name]) : tr("The films that carried {name} beyond its own borders", ["name": name]),
                     items: around.canon, sizes: sizes, first: true)
                .transition(.opacity)
        }
    }

    /// All in one line, or in two of the same length: never one left over on its own.
    private func columns(_ n: Int) -> Int {
        CGFloat(n) * 184 <= sizes.available - Theme.pageInset ? n : max(2, (n + 1) / 2)
    }

    private var year: Int { if case .year(let y) = around.filter { y } else { 0 } }
    private var name: String { if case .country(let iso, let n) = around.filter { TileList.countryName(iso, n) } else { "" } }

    private func follow(_ go: AroundModel.Go, _ rect: CGRect?) {
        switch go {
        case .page(let f, let kind): model.open(.list(.filter(f, kind: kind)), from: rect.map { PageOrigin(rect: $0, art: nil) })
        case .site(let url): NSWorkspace.shared.open(url)
        }
    }
}

/// Under them.
struct AroundRest: View {
    let model: AppModel
    let session: BrowseSession
    let around: AroundModel
    let nav: CardNav
    let sizes: CardSizes
    /// The studio's, the network's or the country's.
    let name: String

    var body: some View {
        let facts = around.facts
        if !around.grossing.isEmpty, let facts {
            TitleRow(model: model, session: session, nav: nav, row: "grossing", title: tr("Top grossing"), kicker: tr("Box office champions"), items: around.grossing, sizes: sizes,
                     captions: words(facts.grossing.enumerated().map { ($1, "#\($0 + 1) · \(AroundModel.money($1.revenue))") }))
        }
        if !around.sagas.isEmpty { franchises }
        if !around.longest.isEmpty, let facts {
            TitleRow(model: model, session: session, nav: nav, row: "longest", title: tr("Marathon material"), kicker: tr("The longest-running shows on {name}", ["name": name]), items: around.longest, sizes: sizes,
                     captions: words(facts.longest.map { ($0, "\(tr("{n} episodes", ["n": $0.episodes])) · \(tr("{n} seasons", ["n": $0.seasons]))") }))
        }
        people("faces", tr("Faces of {name}", ["name": name]), tr("The actors who appear most across {name} titles", ["name": name]), around.faces)
        people("makers", tr("Behind the camera"), tr("The directors and creators {name} works with most", ["name": name]), around.makers)
        if let titles = around.titles { decades(titles) }
    }

    private func words(_ l: [(AroundTitle, String)]) -> [String: String] { Dictionary(l.map { (TitleRef($0.meta).id, $1) }) { a, _ in a } }

    private var franchises: some View {
        let picture = (sizes.wide * 9 / 16).rounded(), sagas = session.sagas
        return RowSlot(id: "sagas", height: 22 + CardSizes.headGap + picture + 8 + CardSizes.words) {
            VStack(alignment: .leading, spacing: CardSizes.headGap) {
                RowHeading(title: tr("Franchises"), kicker: tr("The universes {name} built", ["name": name]))
                Strip(row: "sagas", items: around.sagas, nav: nav, cell: sizes.wide, height: picture + 8 + CardSizes.words) { s, rect in
                    model.open(.saga(s.saga), from: rect.map { PageOrigin(rect: $0, art: sagas.art(s.saga), aspect: 9 / 16) })
                } card: { s, _, lit in SagaCard(saga: s, sagas: sagas, width: sizes.wide, lit: lit) }
            }
        }
    }

    @ViewBuilder private func people(_ row: String, _ title: String, _ kicker: String, _ list: [PersonRef]) -> some View {
        if !list.isEmpty {
            RowSlot(id: row, height: 22 + CardSizes.headGap + sizes.people) {
                VStack(alignment: .leading, spacing: CardSizes.headGap) {
                    RowHeading(title: title, kicker: kicker)
                    Strip(row: row, items: list, nav: nav, cell: sizes.person, height: sizes.people, spacing: 20) { p, rect in
                        model.open(.person(p), from: rect.map { PageOrigin(rect: $0, art: p.photo) })
                    } card: { p, _, lit in PersonCard(name: p.name, caption: p.note, photo: p.photo, width: sizes.person, lit: lit) }
                }
            }
        }
    }

    private func decades(_ titles: GridModel) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            RowHeading(title: tr("Through the decades"))
            FlowLine(spacing: 8) {
                ForEach(around.decades, id: \.self) { d in
                    CardButton(id: CardID(row: "decades", item: String(d)), nav: nav, press: { _ in around.pick(d) }) { FactChip(text: "\(String(d))s", opens: true, lit: $0, on: around.decade == d) }
                }
            }
            .padding(.horizontal, Theme.pageInset)
            Group {
                if titles.items.isEmpty {
                    if titles.done { Text(tr("Nothing here yet.")).font(.system(size: 14)).foregroundStyle(Theme.inkSubtle).padding(.horizontal, Theme.pageInset) } else { RowPlaceholder(cell: sizes.poster, picture: sizes.poster * 1.5) }
                } else if let d = around.decade {
                    TitleRow(model: model, session: session, nav: nav, row: "decade", title: "\(String(d))s", items: titles.items, sizes: sizes, first: true, more: titles.more)
                }
            }
            .id(around.decade)
            .transition(.opacity)
        }
    }
}

private struct FactTile: View {
    let tile: AroundModel.Tile
    let lit: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(tile.value).font(.system(size: 24, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ink).contentTransition(.numericText()).minimumScaleFactor(0.7).frame(height: 29)
            Text(tile.label).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.inkSubtle)
            Text(tile.note ?? " ").font(.system(size: 13)).foregroundStyle(lit ? Theme.ink : Theme.inkMuted)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(lit ? Theme.fill : Theme.fillWell, in: .rect(cornerRadius: 14))
        .animation(Motion.quick, value: lit)
        .accessibilityElement(children: .combine)
    }
}

private struct FactChip: View {
    let text: String
    let opens: Bool
    let lit: Bool
    var on = false

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(on ? Color.black : opens ? Theme.ink : Theme.inkMuted)
            .lineLimit(1)
            .padding(.horizontal, opens ? 14 : 2)
            .frame(height: 32)
            .background(on ? AnyShapeStyle(Theme.ink) : opens ? AnyShapeStyle(lit ? Theme.fill : Theme.fillWell) : AnyShapeStyle(.clear), in: .capsule)
            .animation(Motion.quick, value: lit)
            .animation(Motion.quick, value: on)
    }
}
