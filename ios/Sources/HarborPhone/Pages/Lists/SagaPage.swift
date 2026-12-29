import HarborKit
import SwiftUI

/// A film series: its picture and Play, then its films in the order they came out.
struct SagaPage: View {
    let saga: Saga
    @Environment(AppModel.self) private var app

    var body: some View {
        // Home leads here too, whatever is held.
        if app.heldPlaces.contains(.movies) {
            Nothing(symbol: "lock", title: tr("Locked by this profile's PIN")).frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.canvas).navigationTitle(saga.name).navigationBarTitleDisplayMode(.inline)
        } else { Films(saga: saga) }
    }
}

private struct Films: View {
    let saga: Saga
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var width
    @State private var found: TmdbCollection?
    @State private var failure: BrowseFailure?
    @State private var nothing = false
    /// The first picture there was: that of the tile it was opened from. One that comes to be known later would be a jump.
    @State private var first: String?

    private var films: [TitleRef] { found?.parts.map(TitleRef.init) ?? [] }
    private var tall: CGFloat { min(480, width * 1.05) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                head.padding(.bottom, 4)
                if let o = found?.overview?.nilIfBlank { StoryPart(words: o).transition(.opacity) }
                if let failure { ListFailure(why: failure) { Task { await load() } } }
                else if nothing { Nothing(symbol: "rectangle.stack", title: tr("Nothing here yet."), action: tr("Collections")) { Way.shared.open(.collections) } }
                else if found == nil { ForEach(0..<4, id: \.self) { _ in FilmLineWaiting() } }
                else { ForEach(found?.parts ?? [], id: \.id) { SagaLine(film: $0, row: "saga \(saga.id)") } }
            }
            .padding(.bottom, 40)
        }
        .artPage(saga.name, until: tall - 210)
        .toolbar {
            if let b = app.browse, !b.isKid, !films.isEmpty, !b.mine.contains(where: { $0.name == saga.name }) {
                ToolbarItem(placement: .topBarTrailing) { Button(tr("Add to my collections"), systemImage: "plus") { keep(b) } }
            }
        }
        .task { await load() }
    }

    private var art: String? {
        let usual = app.browse?.sagas.art(saga) ?? found?.backdrop
        return Portraits.shared.wide(Portraits.id(saga), or: usual, app.browse) ?? usual
    }

    private var head: some View {
        Banner(url: first ?? art, or: art, height: tall) {
            VStack(spacing: 10) {
                Text(saga.name).font(.largeTitle.bold()).foregroundStyle(Theme.ink).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                Text((found?.parts.count ?? app.browse?.sagas.count(saga)).map { tr("{count} films", ["count": $0]) } ?? " ").font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.72)).contentTransition(.opacity)
                if let b = app.browse, let next = films.first(where: { !b.isWatched($0) }) ?? films.first {
                    MainButton(tr("Play {name}", ["name": next.name]), symbol: "play.fill") { app.playTitle(next) }.padding(.top, 4).transition(.opacity)
                }
            }
            .padding(.horizontal, Theme.inset).frame(maxWidth: 520)
        }
        .onChange(of: art, initial: true) { if first == nil { first = $1 } }
    }

    /// A collection of the profile's own out of these films.
    private func keep(_ b: BrowseSession) {
        do throws(MyCollections.Failure) {
            _ = try b.collections.create(saga.name, items: films.map(TitleCollection.Item.init(ref:)))
            withAnimation(Motion.quick) { b.reloadCollections() }
            app.collectionsOnHome()
            app.say(tr("Saved to your collections."), "rectangle.stack")
        } catch { app.say(CollectionWords.why(error), "exclamationmark.triangle") }
    }

    private func load() async {
        guard found == nil, let b = app.browse else { return }
        withAnimation(Motion.quick) { failure = nil }
        do {
            let c = try await b.browsing.saga(saga.id, name: saga.name)
            withAnimation(Motion.quick) { found = c; nothing = c?.parts.isEmpty != false }
        } catch is CancellationError {} catch { withAnimation(Motion.quick) { failure = (error as? BrowseFailure) ?? .unreachable } }
    }
}

private struct SagaLine: View {
    let film: Meta
    let row: String
    @Environment(AppModel.self) private var app
    @Environment(\.zoom) private var zoom
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let ref = TitleRef(film), from = "\(row)|\(film.id)"
        Button { Way.shared.open(ref, from: from) } label: {
            HStack(alignment: .center, spacing: 14) {
                PosterArt(title: ref, side: 135).frame(width: 90, height: 135).clipShape(.rect(cornerRadius: Theme.poster)).growsPage(from, zoom)
                VStack(alignment: .leading, spacing: 4) {
                    Text(film.name).font(.headline).foregroundStyle(Theme.ink)
                    Text(TitleLine.joined([film.releaseInfo, app.browse?.isWatched(ref) == true ? tr("Watched") : nil])).font(.subheadline).foregroundStyle(Theme.inkMuted)
                    if let d = film.description?.nilIfBlank, !size.isAccessibilitySize { Text(d).font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(3) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.sinks).contextMenu { TitleMenu(title: ref) }.padding(.horizontal, Theme.inset).accessibilityElement(children: .combine)
    }
}

private struct FilmLineWaiting: View {
    var body: some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: Theme.poster).fill(Theme.surface).frame(width: 90, height: 135)
            VStack(alignment: .leading, spacing: 9) { ForEach([170.0, 60, 210], id: \.self) { RoundedRectangle(cornerRadius: 4).fill(Theme.surface).frame(width: $0, height: 12) } }
        }
        .padding(.horizontal, Theme.inset).accessibilityHidden(true)
    }
}
