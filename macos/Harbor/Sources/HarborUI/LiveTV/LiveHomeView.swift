import HarborKit
import HarborPlayer
import SwiftUI

/// Live TV's first page: what is put forward, what is on now, the viewer's own channels, then the
/// playlist by theme or country (live-home.tsx).
struct LiveHomeView: View {
    let model: AppModel
    let live: LiveModel
    let nav: CardNav
    let width: CGFloat
    let active: Bool
    var focused: FocusState<Bool>.Binding
    let details: (LiveChannel) -> Void
    @Environment(\.windowWidth) private var windowWidth
    @Environment(\.layoutDirection) private var direction

    /// Sports, once its notice was agreed to: nothing is asked of its sources before.
    private var matches: SportsModel? { model.extras.sports.isOffered && model.extras.sports.consent == .accepted ? model.extras.sports.model : nil }

    var body: some View {
        let front = live.front
        let cell = RowFit.fit(available: max(width - Theme.pageInset, 300), min: 200, windowWidth: windowWidth).cell
        let height = ChannelCard.height(cell, follows: live.guide != nil), slot = height + 22 + CardSizes.headGap
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 34) {
                    if !front.spotlight.isEmpty {
                        LiveHero(live: live, channels: front.spotlight, width: width - Theme.pageInset * 2, still: !active).padding(.horizontal, Theme.pageInset)
                    }
                    if let matches { LiveSportsRow(model: model, sports: matches, nav: nav, cell: CardSizes(width: width, windowWidth: windowWidth).wide, front: active && !model.covered).transition(.opacity) }
                    else if model.extras.sports.isOffered, model.extras.sports.consent == .unknown { LiveSportsInvite(model: model).transition(.opacity) }
                    if !front.onNow.isEmpty { row("onnow", tr("On now"), front.onNow, cell, height, slot, first: true, programmeFirst: true) }
                    let own = front.rails.prefix { ["recent", "fav"].contains($0.id) || live.prefs.pinned.contains($0.group ?? "") }
                    ForEach(own) { rail($0, cell, height, slot, first: true) }
                    if let countries = live.home?.countries, countries.count > 1 { CountryBar(live: live, countries: countries) }
                    ForEach(front.rails.dropFirst(own.count)) { rail($0, cell, height, slot, first: false) }
                    if front.ready, front.rails.isEmpty, front.spotlight.isEmpty { PageNote(symbol: "tv", title: tr("Playlist contained no channels"), text: "") }
                }
                .padding(.top, 10).padding(.bottom, 72)
                .background(alignment: .top) { KeyScroller(nav: nav, proxy: proxy) }
                .animation(Motion.quick, value: front.rails.map(\.id))
            }
            .quiets(nav)
        }
        .cardKeys(nav, focused: focused, when: active, model: model)
        .onKeyPress(.space) {
            guard let id = nav.focus?.item, let ch = live.home?.channel(id) else { return .ignored }
            details(ch)
            return .handled
        }
        .onAppear {
            nav.set(nil)
            nav.lines = {
                (matches?.ahead).map { [CardNav.Line(row: LiveSportsRow.row, items: $0.map(\.id))] } ?? []
                    + (live.front.onNow.isEmpty ? [] : [CardNav.Line(row: "onnow", items: live.front.onNow.map(\.id))]) + live.front.rails.map { .init(row: $0.id, items: $0.channels.map(\.id)) }
            }
        }
    }

    private func rail(_ r: ChannelRail, _ cell: CGFloat, _ height: CGFloat, _ slot: CGFloat, first: Bool) -> some View {
        // The app's own names are translated; a playlist's are what they are.
        let title = r.group == nil ? tr(r.title) : r.title
        return row(r.id, r.country.flatMap { c in live.home?.countries.first { $0.country.code == c }?.country.flag }.map { "\($0)  \(title)" } ?? title, r.channels, cell, height, slot, first: first,
                   all: r.group.map { g in { live.page.mode = .grid; live.page.pick = .group(g) } })
    }

    private func row(_ id: String, _ title: String, _ channels: [LiveChannel], _ cell: CGFloat, _ height: CGFloat, _ slot: CGFloat, first: Bool, programmeFirst: Bool = false, all: (() -> Void)? = nil) -> some View {
        let inset = Theme.pageInset
        return RowSlot(id: id, height: slot, first: first) {
            VStack(alignment: .leading, spacing: CardSizes.headGap) {
                RowHeading(title: title, all: all, over: (nav, id))
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: Theme.rowGap) {
                        ForEach(channels) { ch in
                            LiveCell(live: live, nav: nav, row: id, channel: ch, on: live.guide?.now(ch, live.now), width: cell, programmeFirst: programmeFirst, onFirstPage: true, details: details)
                        }
                    }
                    .padding(.vertical, 18)
                    .background(alignment: .topLeading) { RowHook() }
                }
                .contentMargins(.horizontal, Theme.pageInset, for: .scrollContent)
                .scrollIndicators(.never)
                .scrollClipDisabled()
                .quiets(nav)
                .onScrollGeometryChange(for: Int.self) { max(0, Int((($0.scrolled(direction, inset: inset) + cell * 0.3) / (cell + Theme.rowGap)).rounded(.down))) } action: { _, f in nav.first[id] = f }
                .frame(height: height + 36)
                .modifier(HandledRow(stride: cell + Theme.rowGap, words: CardSizes.words) { nav.set(nil) })
                .padding(.vertical, -18)
            }
        }
    }
}

/// One channel large, changing every nine seconds unless it is looked at (live-hero.tsx).
struct LiveHero: View {
    let live: LiveModel
    let channels: [LiveChannel]
    let width: CGFloat
    /// Something is over the page.
    let still: Bool
    @State private var at = 0
    @State private var over = false
    @State private var preview = ChannelPreview()
    @State private var front = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var height: CGFloat { min(max(width * 0.3, 260), 400) }
    /// The channel plays only while it is looked at, and never beside the player or four others.
    private var running: Bool { !still && front && !reduceMotion && live.app.playback == nil }

    var body: some View {
        let i = min(at, channels.count - 1), ch = channels[i], on = live.guide?.now(ch, live.now).current
        Button { live.play(ch) } label: {
            ZStack(alignment: .bottomLeading) {
                Theme.surface
                LiveTitled(live: live, channel: ch, programme: on?.title) { LiveHeroArt(channel: ch, on: on, title: $0, width: width, height: height) }.id(ch.id).transition(.opacity)
                if let p = preview.player { PlayerVideoView(player: p).frame(width: width, height: height).opacity(preview.playing ? 1 : 0).allowsHitTesting(false).accessibilityHidden(true) }
                LinearGradient(colors: [.black.opacity(0.75), .black.opacity(0.1), .clear], startPoint: .bottom, endPoint: .top)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        LiveBadge()
                        if let left = on.flatMap({ LiveWords.left($0.endMs, live.now) }) { Text(verbatim: left).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink) }
                    }
                    Text(verbatim: on?.title ?? ch.name).font(.system(size: 34, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2)
                    Text(verbatim: [on == nil ? nil : ch.name, ch.group].compactMap { $0 }.joined(separator: " · ")).font(Typeface.lead).foregroundStyle(Theme.inkMuted).lineLimit(1)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: width * 0.62, alignment: .leading)
                .padding(28)
                .id(ch.id)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8)))
                if let on { OnBar(done: on.progress(live.now), height: 4) }
            }
            .frame(width: width, height: height)
            .clipShape(.rect(cornerRadius: Theme.panelRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("Play {name}", ["name": ch.name]))
        .overlay(alignment: .topTrailing) {
            if channels.count > 1 {
                HStack(spacing: 6) {
                    ForEach(channels.indices, id: \.self) { n in
                        Button { go(n) } label: { Capsule().fill(n == i ? Theme.ink : Theme.ink.opacity(0.35)).frame(width: n == i ? 28 : 14, height: 5).padding(.vertical, 8).contentShape(Rectangle()) }
                            .buttonStyle(.plain).accessibilityLabel(tr("Spotlight {n}", ["n": "\(n + 1)"]))
                    }
                }
                .padding(18)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            LiveTitled(live: live, channel: ch, programme: on?.title) { t in
                if let t {
                    Button { live.app.open(TitleRef(t.meta)) } label: {
                        Image(systemName: "info").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).frame(width: 38, height: 38).background(.black.opacity(0.5), in: .circle).contentShape(Circle())
                    }
                    .buttonStyle(.plain).help(tr("View program details")).accessibilityLabel(tr("View program details"))
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
                }
            }
            .id(ch.id)
            .padding(20)
        }
        .onHover { over = $0 }
        .panelMenu { ChannelMenu(live: live, channel: ch) }
        .onChange(of: running ? ch.id : nil, initial: true) { _, id in preview.show(id == nil ? nil : ch) }
        .onDisappear { preview.close() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { n in
            if let w = n.object as? NSWindow, w === PlayerModel.window { front = w.occlusionState.contains(.visible) }
        }
        .task(id: "\(over)\(still)\(channels.count)\(preview.playing)") {
            // One that runs is left running.
            while !over, !still, !preview.playing, channels.count > 1, (try? await Task.sleep(for: .seconds(9))) != nil { go((min(at, channels.count - 1) + 1) % channels.count) }
        }
        .onChange(of: channels.first?.id) { at = 0 }
    }

    private func go(_ n: Int) { withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { at = n } }
}

private struct LiveHeroArt: View {
    let channel: LiveChannel
    let on: Programme?
    let title: LiveTitle?
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack {
            if let art = title?.background {
                RemoteImage(art, width: width, height: height).frame(width: width, height: height).clipped().transition(.opacity)
            } else if let art = on?.icon.flatMap({ LiveAddress.isWeb($0) ? $0 : nil }) {
                RemoteImage(art, width: width, height: height).frame(width: width, height: height).clipped()
            } else {
                // Its own mark, out of focus, gives the panel the channel's colours.
                if let art = channel.art { RemoteImage(art, width: 160, height: 160, contentMode: .fit).scaleEffect(2.6).blur(radius: 60).opacity(0.35).frame(width: width, height: height).clipped() }
                ChannelLogo(channel: channel, width: width * 0.26, height: height * 0.42).frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, width * 0.08)
            }
        }
        .frame(width: width, height: height)
    }
}

/// Which countries' channels the rows below are made of (country-bar.tsx).
private struct CountryBar: View {
    let live: LiveModel
    let countries: [(country: ChannelCountry, count: Int)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            RowHeading(title: tr("Browse by country"))
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    Button(tr("All")) { live.toggleCountry(nil) }.buttonStyle(PillButton(on: live.countries.isEmpty))
                    ForEach(countries, id: \.country.code) { c in
                        Button { live.toggleCountry(c.country.code) } label: {
                            HStack(spacing: 6) {
                                if let f = c.country.flag { Text(verbatim: f) }
                                Text(verbatim: c.country.name)
                                Text(verbatim: c.count.formatted()).monospacedDigit().opacity(0.55)
                            }
                        }
                        .buttonStyle(PillButton(on: live.countries.contains(c.country.code)))
                    }
                }
                .padding(.horizontal, Theme.pageInset)
            }
            .scrollIndicators(.never)
            .frame(height: 30)
        }
    }
}
