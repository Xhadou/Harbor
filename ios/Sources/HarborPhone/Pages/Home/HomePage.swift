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
        let parts = app.homeParts, art = parts.first == .hero, all = HomePart.seeAllAfter(parts), bare = !parts.contains { $0 != .hero && $0 != .again && $0 != .episodes }
        ScrollView {
            // The big picture isn't among the lazy rows: made again on the way back up, it cost a frame.
            VStack(alignment: .leading, spacing: Theme.rows) {
                if art { part(.hero, all) }
                LazyVStack(alignment: .leading, spacing: Theme.rows) {
                    ForEach(art ? Array(parts.dropFirst()) : parts) { part($0, all) }
                    if bare { if app.homeLoading && !app.loadsQuietly || app.homeAwaited || app.browse == nil { waiting } else { nothing(alone: parts.isEmpty) } }
                }
            }
            .padding(.top, 8).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(alignment: .top) { SearchGlow(colour: app.active?.color).ignoresSafeArea() }
        .background(Theme.canvas)
        .navigationTitle(Place.home.title).toolbarTitleDisplayMode(.inlineLarge)
        .pulls(art: false) { await app.homeAgain() }.holdsStill()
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

    @ViewBuilder private func part(_ p: HomePart, _ all: String?) -> some View {
        switch p {
        case .hero: HeroPager(titles: app.shownHero, height: heroHeight(height), inset: true)
        case .again: ContinueLead(kind: .titles)
        case .episodes: EpisodesShelf()
        case .series: SagaShelf()
        case .folders(let r): FoldersShelf(row: r)
        case .row(let r):
            let desk = app.extras.homeMore, page = desk.page(r) ?? (r.id.hasPrefix("collection-") ? .collection(String(r.id.dropFirst("collection-".count))) : .list(.home(r.id, title: r.title)))
            if r.id == Because.key { BecauseShelf(row: r) { app.open(page) } } else {
                VStack(spacing: 14) {
                    TitleShelf(id: r.id, title: r.title, note: r.addon, items: desk.items(r), ranked: r.ranked == true, more: { app.open(page) }, goesOn: { desk.more(r) },
                               deck: DeckSource(row: r.id, titles: { desk.items(r) }, goesOn: { desk.more(r) }))
                    if r.id == all { SeeAllButton(title: r.title) { app.open(page) } }
                }
            }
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

/// Most of the page: what comes after it is seen to be there.
func heroHeight(_ page: CGFloat) -> CGFloat { max(500, (page * 0.72).rounded()) }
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
            Shelf(tr("Collections"), items: sagas.front, least: (width * 0.62).rounded(), more: { Way.shared.open(.collections) }) { SagaCover(item: $0, sagas: sagas, width: width) }
        }
    }
}

/// A film series as a cover of up to three of its pictures.
private struct SagaCover: View {
    let item: SagaItem
    let sagas: SagasModel
    let width: CGFloat
    @Environment(AppModel.self) private var app
    @Environment(\.zoom) private var zoom
    @State private var facts: SagasModel.Facts?

    var body: some View {
        let source = "series|\(item.id)", height = (width * 0.62).rounded(), side = (width * 0.34).rounded()
        var pictures: [String] = []
        for p in [facts?.backdrop ?? sagas.art(item.saga), facts?.poster] + (facts?.stills ?? []) { if let p, !pictures.contains(p) { pictures.append(p) } }
        let more = Array(pictures.dropFirst().prefix(2))
        return Button { Way.shared.open(.saga(item.saga), from: source) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 2) {
                    Art(url: pictures.first, side: width).frame(width: more.isEmpty ? width : width - side - 2, height: height).clipped()
                    if !more.isEmpty {
                        VStack(spacing: 2) {
                            ForEach(more, id: \.self) { Art(url: $0, side: side).frame(width: side, height: more.count == 1 ? height : (height - 2) / 2).clipped() }
                        }
                    }
                }
                .clipShape(.rect(cornerRadius: Theme.card)).growsPage(source, zoom)
                Text(verbatim: item.saga.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(verbatim: (facts?.count ?? sagas.count(item.saga)).map { tr("{n} films", ["n": $0]) } ?? " ").font(.caption).foregroundStyle(Theme.inkMuted)
            }
            .frame(width: width, alignment: .leading)
        }
        .buttonStyle(.sinks)
        .task(id: item.id) {
            let found = await sagas.ask(item.saga, poster: true)
            withAnimation(Motion.quick) { facts = found }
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
