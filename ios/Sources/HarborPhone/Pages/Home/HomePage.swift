import HarborKit
import SwiftUI

struct HomePage: View {
    @Environment(AppModel.self) private var app

    /// A child's Home is the page made for its age.
    static func isForAge(_ app: AppModel) -> Bool { app.active?.kid == true }

    var body: some View {
        Group {
            if Self.isForAge(app) {
                if let b = app.browse { FeedRows(session: b, place: .kids, feed: b.feed(.kids)).id(ObjectIdentifier(b)) } else { WaitingPage() }
            } else { OwnHome() }
        }
        .environment(\.heroPlays, true)
    }
}

struct OwnHome: View {
    /// Not on mobile data or somebody's hotspot, in Low Data Mode or in Low Power Mode.
    static func asksAhead(free: Bool, sparing: Bool, saving: Bool) -> Bool { free && !sparing && !saving }

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var type
    @State private var height: CGFloat = 860

    var body: some View {
        let parts = app.homeParts, art = parts.first == .hero, bare = !parts.contains { $0 != .hero && $0 != .again && $0 != .episodes }
        ScrollView {
            // The big picture isn't among the lazy rows: made again on the way back up, it cost a frame.
            VStack(alignment: .leading, spacing: Theme.rows) {
                if art { part(.hero) }
                LazyVStack(alignment: .leading, spacing: Theme.rows) {
                    ForEach(art ? Array(parts.dropFirst()) : parts) { part($0) }
                    if bare { if app.homeLoading && !app.loadsQuietly || app.homeAwaited || app.browse == nil { waiting } else { nothing(alone: parts.isEmpty) } }
                }
            }
            .padding(.top, art ? 0 : 8).padding(.bottom, 40)
        }
        .ignoresSafeArea(edges: art ? .top : []).scrollIndicators(.hidden).background(Theme.canvas)
        .bareTop(art, until: heroNames(height, type))
        .pulls(art: art) { await app.homeAgain() }.holdsStill()
        .onGeometryChange(for: CGFloat.self) { $0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom } action: { height = $0 }
        .task(id: BecauseRow.asked(app)) { await BecauseRow.read(app) }
        .task(id: app.continueWatching(.titles).map(\.videoId)) { await app.extras.continued.learn(app.continueWatching(.titles)) }
        .task(id: likely?.videoId) {
            // A Home merely passed through asks for nothing.
            guard let c = likely, (try? await Task.sleep(for: .milliseconds(1_200))) != nil else { return }
            app.lookAhead(SourcesRequest(title: c.title, videoId: c.videoId))
        }
        .animation(Motion.quick, value: bare)
    }

    /// What is most likely played from here: the addons are asked for it before it is pressed, where that costs nobody anything.
    private var likely: ContinueItem? {
        guard app.playback == nil, app.libraryIsOurs, !app.homeLoading, Self.asksAhead(free: Reach.shared.free, sparing: Reach.shared.sparing, saving: PhoneState.shared.saving) else { return nil }
        return app.homeArrangement.shows(.again) ? app.continueWatching(.titles).first(where: app.mayPlay) : nil
    }

    @ViewBuilder private func part(_ p: HomePart) -> some View {
        switch p {
        case .hero: HeroPager(titles: app.shownHero, height: heroHeight(height)).padding(.bottom, -8)
        case .again: ContinueShelf(kind: .titles)
        case .episodes: EpisodesShelf()
        case .series: SagaShelf()
        case .folders(let r): FoldersShelf(row: r)
        case .row(let r):
            let desk = app.extras.homeMore, page = desk.page(r) ?? (r.id.hasPrefix("collection-") ? .collection(String(r.id.dropFirst("collection-".count))) : .list(.home(r.id, title: r.title)))
            TitleShelf(id: r.id, title: r.title, note: r.addon, items: desk.items(r), ranked: r.ranked == true, more: { app.open(page) }, goesOn: { desk.more(r) })
        }
    }

    private var waiting: some View { ForEach(0..<3, id: \.self) { _ in ShelfWaiting(title: nil) } }

    /// No rows: no network, nothing to have any from, or what there is didn't answer.
    @ViewBuilder private func nothing(alone: Bool) -> some View {
        Group {
            if !Reach.shared.on { Nothing(symbol: "wifi.slash", title: tr("You're offline"), text: tr("Check your connection and try again."), action: tr("Try again")) { app.refreshHome() } }
            else if app.addons.isEmpty, app.browse?.hasKey != true {
                Nothing(symbol: "square.stack", title: tr("Nothing to show yet"), text: tr("Install an addon with catalogs, or add a TMDB key in Settings."), action: tr("nav.addons")) { Way.shared.settings = .init(page: "addons") }
            } else { Nothing(symbol: "wifi.exclamationmark", title: tr("Couldn't load this page"), text: tr("Check your connection and try again."), action: tr("Try again")) { app.refreshHome() } }
        }
        .frame(maxWidth: .infinity).frame(minHeight: alone ? height * 0.72 : 240)
    }
}

/// About two thirds of the page: what comes after it is seen to be there.
func heroHeight(_ page: CGFloat) -> CGFloat { max(480, (page * 0.68).rounded()) }
/// So far down, the name on it comes under the clock: what stands under the name is as tall as its words are set.
func heroNames(_ page: CGFloat, _ size: DynamicTypeSize) -> CGFloat {
    let of = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
    func line(_ s: UIFont.TextStyle) -> CGFloat { UIFont.preferredFont(forTextStyle: s, compatibleWith: of).lineHeight }
    // The facts and two lines of the story; set very large, two of facts and no story.
    return heroHeight(page) - 256 - line(.subheadline) * (size.isAccessibilitySize ? 2 : 3) - line(.headline)
}

extension AppModel {
    /// Pulled down: it is over when Home stands anew.
    func homeAgain() async {
        await browse?.browsing.tmdb.forget()
        refreshHome()
        try? await Task.sleep(for: .milliseconds(300))
        while homeLoading, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
    }
}

/// What was left part-way.
struct ContinueShelf: View {
    let kind: ContinueKind
    var title = tr("Continue Watching")
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var page

    var body: some View {
        let items = app.continueWatching(kind)
        Shelf(title, items: items, more: items.count > 3 ? { app.open(.list(.home(OwnList.again(kind), title: title))) } : nil) { ContinueCard(item: $0, width: CardSize.again(page)) }
            .holdsStill(row: items.first?.id)
    }
}

private struct EpisodesShelf: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var page

    var body: some View {
        let title = tr("New Episodes")
        Shelf(title, items: app.newEpisodes, more: app.newEpisodes.count > 3 ? { app.open(.list(.home(OwnList.episodes, title: title))) } : nil) { NewEpisodeCard(episode: $0, width: CardSize.again(page)) }
    }
}

/// TMDB's film collections.
struct SagaShelf: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var page

    var body: some View {
        if let sagas = app.browse?.sagas, !sagas.front.isEmpty {
            let width = CardSize.wide(page) * 0.82
            Shelf(tr("Collections"), items: sagas.front, least: (width * 9 / 16).rounded(), more: { Way.shared.open(.collections) }) { SagaTile(item: $0, sagas: sagas, width: width, row: "series") }
        }
    }
}

struct SagaTile: View {
    let item: SagaItem
    let sagas: SagasModel
    /// Nil where the place around it says how wide.
    let width: CGFloat?
    let row: String
    @Environment(AppModel.self) private var app
    @State private var usual: String?

    var body: some View {
        let source = "\(row)|\(item.id)", or = usual ?? sagas.art(item.saga)
        Button { Way.shared.open(.saga(item.saga), from: source) } label: { NameTile(name: item.saga.name, art: Portraits.shared.wide(Portraits.id(item.saga), or: or, app.browse), or: or, width: width, source: source) }
            .buttonStyle(.sinks)
            .task(id: item.id) {
                await Portraits.shared.look(for: item.saga, app.browse)
                // TMDB has moved it to another number.
                guard Portraits.shared.wide(Portraits.id(item.saga), or: or, app.browse) == nil else { return }
                let art = await sagas.ask(item.saga)?.backdrop
                withAnimation(Motion.quick) { usual = art }
            }
    }
}

/// Folders of lists the profile brought to its Home.
private struct FoldersShelf: View {
    let row: ShelfRow
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var page

    var body: some View {
        if let source = app.homeArrangement.sources.first(where: { $0.key == row.id }) {
            let tall = source.folders.first?.isPoster == true, width = tall ? CardSize.poster(page) : CardSize.wide(page) * 0.82
            Shelf(row.title, items: source.folders) { f in
                let from = "\(row.id)|\(f.id)"
                Button { Way.shared.next(from: from); app.open(f, of: source.id, from: nil) } label: { NameTile(name: f.title, art: f.cover, width: width, height: tall ? width * 1.5 : nil, source: from, names: !f.hidesTitle || f.cover == nil) }
                    .buttonStyle(.sinks)
            }
        }
    }
}
