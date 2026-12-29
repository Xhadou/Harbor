import HarborKit
import SwiftUI

/// A show's episodes: the season in its heading, which is a menu, and its episodes as wide cards beside each other.
struct EpisodesPart: View {
    let desk: TitleDesk
    @Binding var sheet: TitleSheet?
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var width

    private var title: TitleModel { desk.title }
    private var list: EpisodesModel { desk.episodes }
    private var kid: Bool { app.active?.kid == true }

    var body: some View {
        Group {
            if title.seasons.isEmpty {
                if title.arrived { none } else if !title.failed { waiting }
            } else {
                let items = list.items(title)
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        SeasonMenu(desk: desk)
                        Spacer(minLength: 0)
                        Button { sheet = .episodes } label: { Image(systemName: "magnifyingglass").font(.body.weight(.semibold)).dynamicTypeSize(...DynamicTypeSize.accessibility1).frame(width: 44, height: 44).contentShape(.rect) }
                            .buttonStyle(.sinks).foregroundStyle(Theme.ink).accessibilityLabel(tr("Search episodes"))
                    }
                    .padding(.leading, Theme.inset).padding(.trailing, 8)
                    if let next = title.anime?.next, next.at > nowMs() { Text(airs(next)).font(.footnote).foregroundStyle(Theme.inkMuted).padding(.horizontal, Theme.inset).transition(.opacity) }
                    if items.isEmpty { Text(tr("No episodes found for this season.")).font(.subheadline).foregroundStyle(Theme.inkMuted).padding(.horizontal, Theme.inset) }
                    EpisodeStrip(desk: desk, items: items, sheet: $sheet).id(list.group(title)).transition(.opacity)
                }
                .transition(.opacity)
                .task(id: title.season) { if !kid { list.need(season: title.season, of: title); if title.seasonPicked { await title.readLists(app) } } }
            }
        }
    }

    private var none: some View {
        Nothing(symbol: "rectangle.stack", title: tr("No episodes found."), action: tr("Try again")) { Task { await title.askAgain(app) } }.transition(.opacity)
    }

    private var waiting: some View {
        let w = CardSize.wide(width)
        return ShelfWaiting(title: nil, card: CGSize(width: w, height: w * 9 / 16)).transition(.opacity)
    }

    private func airs(_ next: AnimeDetails.Airing) -> String {
        let when = Date(timeIntervalSince1970: Double(next.at) / 1000).formatted(Date.FormatStyle(locale: Locale(identifier: Words.current.language)).weekday(.wide).month(.abbreviated).day().hour().minute())
        return tr("Episode {n} airs {when}", ["n": next.episode, "when": when])
    }
}

/// "Season 2", and under it the others, other orders of the same episodes, and what is done with a whole season.
struct SeasonMenu: View {
    let desk: TitleDesk
    @Environment(AppModel.self) private var app

    private var title: TitleModel { desk.title }
    private var list: EpisodesModel { desk.episodes }

    var body: some View {
        let all = list.groups(title), now = all.first { $0.group == list.group(title) }
        Menu {
            Section {
                ForEach(all) { g in
                    Toggle(isOn: Binding { g.group == now?.group } set: { _ in list.pick(g.group, title) }) { Text(g.name); Text(TitleLine.joined([g.tag, g.pill, g.note])) }
                }
            }
            if app.active?.kid != true { more }
        } label: {
            HStack(spacing: 6) {
                Text(now?.name ?? tr("Episodes")).font(.title3.bold()).lineLimit(1).contentTransition(.opacity)
                Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted)
            }
            .foregroundStyle(Theme.ink).frame(minHeight: 44).contentShape(.rect)
        }
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var more: some View {
        if !list.arcs.isEmpty { Toggle(tr("Arcs"), isOn: Binding { list.byArc } set: { on in withAnimation(Motion.quick) { list.byArc = on } }) }
        if !list.kinds.isEmpty, !list.byArc {
            Picker(tr("Episode order"), selection: Binding { list.kinds.first { list.isPicked($0.kind, app) }?.kind } set: { list.pick($0, title, app) }) {
                ForEach(list.kinds, id: \.kind) { Text(name($0.kind)).tag(TvdbOrder.Kind?.some($0.kind)) }
                if app.browse?.hasKey == true { Text(verbatim: "TMDB").tag(TvdbOrder.Kind?.none) }
            }
            .pickerStyle(.menu)
        }
        let out = list.out(title), seen = !out.isEmpty && out.allSatisfy { title.watched.contains("\($0.season):\($0.episode)") }
        if !out.isEmpty, !list.isReordered {
            Button(seen ? tr("Mark season as unwatched") : tr("Mark season as watched"), systemImage: seen ? "eye.slash" : "eye") { list.mark(out, !seen, title, app) }
        }
        if !list.hidden.isEmpty {
            Button(list.showsHidden ? tr("Hide hidden episodes") : tr("Show hidden episodes"), systemImage: list.showsHidden ? "eye.slash" : "eye") { withAnimation(Motion.quick) { list.showsHidden.toggle() } }
        }
    }

    private func name(_ k: TvdbOrder.Kind) -> String {
        switch k {
        case .aired: tr("Aired Order")
        case .dvd: tr("DVD Order")
        case .absolute: tr("Absolute Order")
        case .tvdbabsolute: tr("TVDB Absolute Order")
        case .alternate: tr("Alternate Order")
        case .regional: tr("Regional Order")
        }
    }
}

/// A season's cards. It begins at the episode the show is at.
private struct EpisodeStrip: View {
    let desk: TitleDesk
    let items: [EpisodeItem]
    @Binding var sheet: TitleSheet?
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var width
    @State private var at = ScrollPosition(idType: String.self)
    @State private var stood = false

    var body: some View {
        let title = desk.title, next = items.first { !title.watched.contains($0.video.key) }?.id, card = CardSize.wide(width)
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: Theme.gap) {
                ForEach(items) { e in
                    EpisodeCard(facts: EpisodeFacts(e, in: title, next: e.id == next, app), width: card, grows: desk.card(of: e.video), play: { desk.press(e.video, app, from: desk.card(of: e.video)) }) {
                        EpisodeDeedsMenu(desk: desk, item: e, sheet: $sheet, from: desk.card(of: e.video))
                    }
                        .onAppear { if app.active?.kid != true { desk.episodes.need(e.video) } }
                }
            }
            .scrollTargetLayout()
        }
        .scrollPosition($at, anchor: .leading)
        .contentMargins(.horizontal, Theme.inset, for: .scrollContent).scrollTargetBehavior(.viewAligned(limitBehavior: .never))
        .scrollIndicators(.hidden).scrollClipDisabled()
        .onChange(of: title.arrived, initial: true) { _, on in
            guard on, !stood, !items.isEmpty else { return }
            stood = true
            let i = landingIn(items.map(\.video), start: title.opening?.episode, watched: title.watched, now: nowMs())
            if i > 0 { at.scrollTo(id: items[i].id, anchor: .leading) }
        }
    }
}

/// What can be done with an episode besides playing it.
struct EpisodeDeedsMenu: View {
    let desk: TitleDesk
    let item: EpisodeItem
    @Binding var sheet: TitleSheet?
    /// The card its page grows out of.
    var from: String?
    /// Closes the sheet it stands in, before something opens that would lie under it.
    var leave: () -> Void = {}
    @Environment(AppModel.self) private var app

    var body: some View {
        let title = desk.title, v = item.video, own = SeasonEpisode(season: v.season, episode: v.episode)
        Button(tr("Sources"), systemImage: "list.bullet") { leave(); desk.play(v, app, list: true) }
        if app.active?.kid != true {
            Button(tr("Episode details"), systemImage: "info.circle") { if let p = desk.page(of: v) { leave(); Way.shared.open(p, from: from) } }
            if imdb != nil { Button(tr("Episode reviews"), systemImage: "text.bubble") { Task { await reviews() } } }
            let press = DownloadPress(model: app, title: title.ref, videoId: v.id, video: v)
            if let d = press.item { DownloadDeeds(item: d, press: press, leave: leave) } else { Button(tr("Download"), systemImage: "arrow.down") { leave(); press.press() } }
            Divider()
            if title.watched.contains(v.key) { Button(tr("Mark episode as unwatched"), systemImage: "eye.slash") { desk.episodes.mark([own], false, title, app) } } else {
                Button(tr("Mark episode as watched"), systemImage: "eye") { desk.episodes.mark([own], true, title, app) }
                let upTo = desk.out.upTo(v, in: title.meta?.videos ?? [], now: nowMs())
                if upTo.count > 1 { Button(tr("Mark {count} episodes up to here", ["count": upTo.count]), systemImage: "checklist") { desk.episodes.mark(Array(upTo), true, title, app) } }
                // One only begun starts from the beginning again.
                if title.part(item) != nil { Button(tr("Mark episode as unwatched"), systemImage: "eye.slash") { desk.episodes.mark([own], false, title, app) } }
            }
            if desk.episodes.hidesSome {
                let on = desk.episodes.hidden.contains(v.key)
                Button(on ? tr("Show episode") : tr("Hide episode"), systemImage: on ? "eye" : "eye.slash") { desk.episodes.hide(v, of: title, !on) }
            }
        }
    }

    private var imdb: String? { [desk.title.meta?.imdbId, desk.title.meta?.id].compactMap { $0 }.first { $0.hasPrefix("tt") }.map { String($0.prefix { $0 != ":" }) } }

    private func reviews() async {
        guard let imdb, let b = app.browse, let m = desk.title.meta, let at = item.video.place else { return }
        var ids = desk.title.trackedIds
        if ids == nil { ids = await b.browsing.trackedIds(of: m, facts: desk.title.extras?.facts) }
        guard let work = EpisodeReviews(app.outside, trakt: ids.flatMap { b.lists.lists.traktComments($0, episode: at) }, show: imdb, at: at) else { return }
        sheet = .reviews(ReviewsModel(work), "\(EpisodeWords.number(item.video)) · \(item.video.label)")
    }
}
