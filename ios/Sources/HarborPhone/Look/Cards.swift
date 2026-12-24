import HarborKit
import SwiftUI

/// A title's poster, which opens its page; held, it has what can be done with the title.
struct PosterCard: View {
    let title: TitleRef
    /// The row it stands in: the page grows out of this very card, not of the title's other ones.
    let row: String
    /// Nil where the place around it says how wide.
    var width: CGFloat?
    @Environment(AppModel.self) private var app
    @Environment(\.zoom) private var zoom
    @Environment(\.cardLook) private var look

    private var source: String { "\(row)|\(title.id)" }

    var body: some View {
        Button { Way.shared.open(title, from: source) } label: {
            VStack(alignment: .leading, spacing: 6) {
                PosterArt(title: title, side: (width ?? 130) * 1.5)
                    .aspectRatio(2 / 3, contentMode: .fit).frame(width: width)
                    .clipShape(.rect(cornerRadius: Theme.poster)).contentShape(.contextMenuPreview, .rect(cornerRadius: Theme.poster))
                    .growsPage(source, zoom)
                if look.tick, app.browse?.isWatched(title) == true { Text(tr("Watched")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1) }
            }
        }
        .buttonStyle(.sinks)
        .contextMenu { TitleMenu(title: title) }
        .accessibilityLabel(title.name)
    }
}

/// The poster in the language Settings ask artwork in, or the title's own.
struct PosterArt: View {
    let title: TitleRef
    let side: CGFloat
    @Environment(AppModel.self) private var app
    @State private var own: String?

    var body: some View {
        let known = app.browse?.localArt?.known[title.id] ?? nil
        Art(url: own ?? known ?? title.poster, or: title.poster, side: side, without: title.name)
            .task(id: title.id) {
                guard known == nil, let art = app.browse?.localArt, LocalArt.covers(title.id), art.known[title.id] == nil else { return }
                own = await art.poster(title)
            }
    }
}

/// One of the ten most watched, with its number before it.
struct RankedCard: View {
    let title: TitleRef
    let place: Int
    let row: String
    let width: CGFloat

    var body: some View {
        HStack(alignment: .bottom, spacing: -width * 0.13) {
            Text(verbatim: "\(place)").font(.system(size: width * 0.8, weight: .black)).tracking(-width * 0.05).monospacedDigit()
                .foregroundStyle(LinearGradient(colors: [.white.opacity(0.8), .white.opacity(0.16)], startPoint: .top, endPoint: .bottom))
                .frame(height: width * 0.62).accessibilityHidden(true)
            PosterCard(title: title, row: row, width: width)
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .combine)
    }
}

/// A Continue Watching card: goes on with the film; its page is in the menu.
struct ContinueCard: View {
    let item: ContinueItem
    let width: CGFloat
    @Environment(AppModel.self) private var app
    @Environment(\.zoom) private var zoom

    private var source: String { "continue|\(item.title.id)" }

    var body: some View {
        let fact = app.extras.continued.fact(item)
        Button { app.resume(item) } label: {
            Art(url: picture, or: item.title.backdrop, side: width)
                .overlay { LinearGradient(stops: [.init(color: .black.opacity(0.12), location: 0), .init(color: .black.opacity(0.2), location: 0.5), .init(color: .black.opacity(0.78), location: 1)], startPoint: .top, endPoint: .bottom) }
                .overlay { TitleMark(item.title, logo: fact?.logo, width: width * 0.56, height: width * 0.2, font: .headline, side: .center) }
                .overlay(alignment: .bottomLeading) { TimelineView(.everyMinute) { foot(fact, $0.date) } }
                .frame(width: width, height: width * 9 / 16)
                .clipShape(.rect(cornerRadius: Theme.card)).contentShape(.contextMenuPreview, .rect(cornerRadius: Theme.card))
                .growsPage(source, zoom)
        }
        .buttonStyle(.sinks)
        .contextMenu {
            Button(item.progress > 0 && item.upNext != true ? tr("Resume") : tr("Play"), systemImage: "play") { app.resume(item) }
            Button(tr("View details"), systemImage: "info.circle") { Way.shared.open(item.title, from: source) }
            Divider()
            TitleMenu(title: item.title, plays: false)
        }
        .accessibilityLabel(item.title.name).accessibilityValue(item.line(episode: fact?.episode, now: .now))
    }

    private var picture: String? { item.title.backdrop }

    private func foot(_ fact: ContinueFacts.Fact?, _ now: Date) -> some View {
        HStack(spacing: 8) {
            Image(systemName: item.airs == nil ? "play.fill" : "clock").font(.footnote)
            if item.progress > 0, item.upNext != true, item.airs == nil {
                Capsule().fill(.white.opacity(0.3)).frame(width: 54, height: 4)
                    .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: 54 * item.progress) }.clipShape(.capsule)
            }
            Text(item.line(episode: item.upNext == true ? nil : fact?.episode, now: now)).font(.footnote.weight(.semibold)).lineLimit(1)
        }
        .foregroundStyle(.white).padding(12)
    }
}

/// What can be done with a title, wherever its card stands.
struct TitleMenu: View {
    let title: TitleRef
    var plays = true
    @Environment(AppModel.self) private var app

    var body: some View {
        if plays { Button(app.playWord(title), systemImage: "play") { app.playTitle(title) } }
        if let b = app.browse, !b.isKid {
            let saved = b.isSaved(title)
            Button(saved ? tr("Remove from watchlist") : tr("Add to watchlist"), systemImage: saved ? "bookmark.slash" : "bookmark") { app.save(title, !saved) }
            if title.isMovie {
                let seen = b.isWatched(title)
                Button(seen ? tr("Mark as unwatched") : tr("Mark as watched"), systemImage: seen ? "eye.slash" : "eye") { app.markFilm(title, !seen) }
            } else {
                let _ = app.askSeen(title)
                let seen = b.showsSeen[title.id] ?? false
                Button(seen ? tr("Mark released episodes as unwatched") : tr("Mark released episodes as watched"), systemImage: seen ? "eye.slash" : "eye") { app.markShow(title, !seen) }
            }
            Menu(tr("Add to collection"), systemImage: "rectangle.stack.badge.plus") {
                Button(tr("New collection"), systemImage: "plus") { app.make(adding: title) }
                ForEach(b.mine) { c in
                    let there = c.contains(title.id)
                    Toggle(c.name, isOn: Binding { there } set: { app.put(title, in: c, $0) })
                }
            }
            ShareLink(item: SharedTitle(type: title.type, id: title.id).address) { Label(tr("Share"), systemImage: "square.and.arrow.up") }
        }
    }
}

extension View {
    /// The page this card opens grows out of it, and shrinks back into it.
    @ViewBuilder func growsPage(_ id: String, _ zoom: Namespace.ID?) -> some View {
        if let zoom { matchedTransitionSource(id: id, in: zoom) } else { self }
    }
}
