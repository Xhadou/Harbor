import HarborKit
import SwiftUI

/// Continue Watching as one large card and the two before it small.
struct ContinueSplit {
    var lead: ContinueItem?
    var tiles: [ContinueItem]
    init(_ items: [ContinueItem]) { lead = items.first; tiles = Array(items.dropFirst().prefix(2)) }
}

struct ContinueLead: View {
    let kind: ContinueKind
    var title = tr("Continue Watching")
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var page

    var body: some View {
        let items = app.continueWatching(kind), split = ContinueSplit(items)
        VStack(alignment: .leading, spacing: 12) {
            ShelfHead(title: title, more: items.count > 1 ? { app.open(.list(.home(OwnList.again(kind), title: title))) } : nil)
            VStack(spacing: Theme.gap) {
                if let lead = split.lead { ContinueCard(item: lead, width: page - Theme.inset * 2, ratio: 0.54).id(lead.videoId).transition(.opacity) }
                if !split.tiles.isEmpty {
                    HStack(spacing: Theme.gap) {
                        ForEach(split.tiles, id: \.videoId) { ContinueTile(item: $0) }
                        if split.tiles.count == 1 { Color.clear.frame(maxWidth: .infinity, maxHeight: 0) }
                    }
                }
            }
            .padding(.horizontal, Theme.inset)
        }
        .animation(Motion.open, value: items.prefix(3).map(\.videoId))
        .holdsStill(row: items.first?.id)
    }
}

private struct ContinueTile: View {
    let item: ContinueItem
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let may = app.mayPlay(item), own = app.continuePicture(item)
        Button { if may { app.resume(item) } else { app.openContinued(item) } } label: {
            HStack(spacing: 8) {
                if !size.isAccessibilitySize {
                    Art(url: own ?? Portraits.shared.wide(item.title, app.browse), or: item.title.backdrop, side: 96)
                        .frame(width: 52, height: 52).clipShape(.rect(cornerRadius: 10))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: item.title.name).font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    TimelineView(.everyMinute) { Text(verbatim: item.line(episode: nil, now: $0.date)).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1).minimumScaleFactor(0.8) }
                }
                Spacer(minLength: 0)
            }
            .padding(6).frame(maxWidth: .infinity, minHeight: 64).background(Theme.surface, in: .rect(cornerRadius: Theme.card))
        }
        .buttonStyle(.sinks)
        .contextMenu { ContinueDeeds(item: item) }
        .accessibilityElement(children: .ignore).accessibilityLabel(item.title.name).accessibilityValue(item.line(episode: nil, now: .now)).accessibilityAddTraits(.isButton)
        .seeksArt(of: own == nil ? item.title : nil)
    }
}

/// All of the row above, where its name isn't where somebody looks for it.
struct SeeAllButton: View {
    let title: String
    let go: () -> Void

    var body: some View {
        Button(action: go) {
            HStack(spacing: 6) {
                Text(verbatim: tr("See all {name}", ["name": title])).lineLimit(1)
                Image(systemName: "chevron.forward").font(.footnote.bold())
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 46)
            .background(Theme.surface, in: .rect(cornerRadius: Theme.card)).contentShape(.rect)
        }
        .buttonStyle(.sinks).padding(.horizontal, Theme.inset)
    }
}

/// One title shown large: its picture, what it is, and the two things to do with it.
struct FeatureCard: View {
    let title: TitleRef
    /// Where it stands, for the page to grow out of this very card.
    var row = "feature"
    var deck: DeckSource?
    @Environment(AppModel.self) private var app
    @Environment(\.zoom) private var zoom
    @Environment(\.pageWidth) private var page
    @Environment(\.dynamicTypeSize) private var size

    private var source: String { "\(row)|\(title.id)" }

    var body: some View {
        let width = page - Theme.inset * 2, shape = RoundedRectangle(cornerRadius: 20)
        VStack(alignment: .leading, spacing: 0) {
            Button { if let deck, Way.shared.deals(deck, at: title.id) { return }; Way.shared.open(title, from: source) } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Art(url: Portraits.shared.wide(title, app.browse), or: title.backdrop, side: width, without: title.name)
                        .frame(width: width, height: (width * 0.56).rounded()).clipped()
                        .opensCard(title, from: deck, wide: true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: title.name).font(.title3.bold()).foregroundStyle(Theme.ink).lineLimit(2)
                        Text(verbatim: facts).font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(1)
                        if !size.isAccessibilitySize, let d = title.description, !d.isEmpty { Text(d).font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(2).multilineTextAlignment(.leading) }
                    }
                    .padding(.horizontal, 14).padding(.top, 12)
                }
            }
            .buttonStyle(.sinks).contextMenu { TitleMenu(title: title) }
            HStack(spacing: 8) {
                MainButton(app.playWord(title), symbol: "play.fill", wide: false) { app.playTitle(title) }
                if let b = app.browse, !b.isKid {
                    let saved = b.isSaved(title)
                    RoundButton(saved ? "checkmark" : "plus", saved ? tr("Remove from watchlist") : tr("Add to watchlist")) { app.save(title, !saved) }
                        .sensoryFeedback(.impact(weight: .light), trigger: saved)
                }
            }
            .padding(14)
        }
        .frame(width: width).background(Theme.surface).clipShape(shape).growsPage(source, zoom).padding(.horizontal, Theme.inset)
        .seeksArt(of: title)
    }

    private var facts: String {
        [title.isMovie ? tr("Movie") : tr("TV show"), title.releaseInfo.map(LineWords.years), title.genres.first.map(GenreNames.shown), title.imdbRating.map { "★ \($0)" }]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

/// Home's row about what was watched last: its first title large, the rest as posters.
struct BecauseShelf: View {
    let row: ShelfRow
    let more: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ShelfHead(title: row.title, more: more)
            let items = row.items, deck = DeckSource(row: row.id, titles: { items })
            if let first = items.first { FeatureCard(title: first, row: row.id, deck: deck).id(first.id).transition(.opacity) }
            if items.count > 1 { TitleShelf(id: "\(row.id)-rest", title: row.title, items: Array(items.dropFirst()), headless: true, deck: deck) }
        }
    }
}
