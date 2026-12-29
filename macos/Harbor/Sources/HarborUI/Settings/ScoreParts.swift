import HarborKit
import SwiftUI

/// Which scores stand on cards and which on title pages, a switch for each (ratings-matrix.tsx).
struct ScoresPart: View {
    let model: AppModel
    /// The rows for cards, which know about the wide cards' own set, and the row for an anime's score.
    let rows: [SettingsRow]
    let anime: SettingsRow

    /// The switch the keys are on, of the row they are on.
    @State private var page = false

    private static let order: [TitleScore.Source] = [.imdb, .tmdb, .simkl, .rt, .audience, .metacritic, .letterboxd, .mdblist, .trakt, .mal]
    private static let column: CGFloat = 78

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(tr("Set up rating providers")) { model.center.show(page: "advanced", tab: "metadata", row: "tmdbKey") }.buttonStyle(.setting)
            HStack(spacing: 8) {
                Spacer()
                head(tr("Cards"), "photo", tr("The little score chip printed on poster cards across your rows and grids."))
                head(tr("Details"), "text.alignleft", tr("The ratings row on a title's detail page, next to runtime and genre."))
            }
            .padding(.top, 10)
            SettingLines {
                ForEach(Self.order, id: \.self) { line($0) }
                if anime.shown(model) { CatalogRow(model: model, row: anime) }
            }
            .animation(Motion.quick, value: anime.shown(model))
            Text(tr("The first score a title has, from the top of this list, is shown under its name.")).font(.system(size: 13)).foregroundStyle(Theme.inkSubtle)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 10)
            Text(tr("A title's page shows two of these: IMDb and Rotten Tomatoes, or the next best it has. An anime's page shows three, MyAnimeList first.")).font(.system(size: 13)).foregroundStyle(Theme.inkSubtle)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func head(_ title: String, _ symbol: String, _ help: String) -> some View {
        VStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 14)).frame(height: 16)
            Text(title).font(.system(size: 11, weight: .bold)).textCase(.uppercase).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(Theme.inkSubtle).frame(width: Self.column).help(help)
    }

    private func line(_ s: TitleScore.Source) -> some View {
        let lock = s.needs.flatMap { model.key($0)?.nilIfBlank == nil ? Self.locks[$0] : nil }.map { tr($0) }
        let row = rows.first { $0.id == s.cardField }
        let onCard = row?.get?(model)?.looseBool ?? false, onPage = model.setting(s.pageField)?.looseBool ?? true
        let name = row.map { tr($0.label) } ?? s.said.name
        let flipCard = { if lock == nil { row?.set?(model, .bool(!onCard)) } }
        // Whoever turns one on wants to see it, also where they were all hidden once.
        let flipPage = { model.change([s.pageField: .bool(!onPage), "showDetailRatings": true]) }
        return SettingLine(id: s.cardField, title: name, desc: lock ?? Self.notes[s].map { tr($0) }, press: { page ? flipPage() : flipCard() }, step: { page = $0 > 0 }) {
            ScoreMark(source: s, height: 20).saturation(lock == nil ? 1 : 0.4).frame(width: 52)
        } control: {
            Columned(id: s.cardField, second: false, page: page, width: Self.column) { WhiteSwitch(on: onCard && lock == nil, flip: flipCard).disabled(lock != nil).opacity(lock == nil ? 1 : 0.4) }
                .accessibilityLabel("\(name) \(tr("Cards"))")
            Columned(id: s.cardField, second: true, page: page, width: Self.column) { WhiteSwitch(on: onPage, flip: flipPage) }
                .accessibilityLabel("\(name) \(tr("Details"))")
        }
    }

    private static let locks = ["tmdbKey": trKey("Cards need a TMDB key."), "omdbKey": trKey("Cards need an OMDb key."), "mdblistKey": trKey("Cards need an MDBList key.")]
    private static let notes: [TitleScore.Source: String] = [
        .tmdb: trKey("The TMDB community score."), .audience: trKey("Rotten Tomatoes Popcornmeter, the audience score (%)."), .mal: trKey("Anime"),
    ]
}

/// One of a line's two switches, ringed where Return would press it.
private struct Columned<Content: View>: View {
    let id: String
    let second: Bool
    let page: Bool
    let width: CGFloat
    @ViewBuilder let content: Content
    @Environment(\.settingsKeys) private var keys

    var body: some View {
        let on = keys?.lit == id && page == second
        content
            .overlay { Capsule().strokeBorder(Theme.ink.opacity(on ? 0.75 : 0), lineWidth: 1.5).padding(-4) }
            .animation(Motion.quick, value: on)
            .frame(width: width)
    }
}
