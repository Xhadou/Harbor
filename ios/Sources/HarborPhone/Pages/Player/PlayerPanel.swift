import HarborKit
import HarborPlayer
import SwiftUI

/// What was asked for beside the running film: subtitles, sound, episodes or sources.
struct PlayerPanel: View {
    static let width: CGFloat = 380
    let model: PlayerModel
    let app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .trailing) {
            if let p = model.panel {
                VStack(spacing: 0) {
                    switch p {
                    case .subtitles: SubtitleList(model: model)
                    case .audio: SoundList(model: model)
                    case .episodes: EpisodeList(model: model, app: app)
                    case .sources: SourceRows(model: model, app: app)
                    }
                }
                .environment(\.layoutDirection, PanelWords.direction)
                .frame(width: Self.width).frame(maxHeight: .infinity)
                .clipShape(.rect(cornerRadius: 30))
                .glassEffect(.regular.tint(.black.opacity(0.45)), in: .rect(cornerRadius: 30))
                .padding(.vertical, 14).padding(.trailing, 44)
                .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                .id(p)
                .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal).accessibilityAction(.escape) { model.closePanels() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
    }
}

/// A panel's name, what belongs beside it, and its way out.
struct PanelTop<More: View>: View {
    let title: String
    let close: () -> Void
    @ViewBuilder var more: More

    var body: some View {
        HStack(spacing: 4) {
            Text(title).font(.headline).lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            more
            Button(action: close) { Image(systemName: "xmark").font(.subheadline.weight(.bold)).foregroundStyle(Theme.inkMuted).frame(width: 44, height: 44).contentShape(.rect) }
                .buttonStyle(.plain).accessibilityLabel(tr("Close"))
        }
        .padding(.leading, 20).padding(.trailing, 8).frame(minHeight: 54)
    }
}

/// A line that can be chosen; the one that is on has the tick.
struct PanelLine<More: View>: View {
    let title: String
    var detail: String?
    var on = false
    var lines = 1
    let go: () -> Void
    @ViewBuilder var more: More

    var body: some View {
        Button(action: go) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark").font(.subheadline.weight(.bold)).opacity(on ? 1 : 0).frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(on ? .semibold : .regular)).lineLimit(lines).truncationMode(lines > 1 ? .tail : .middle)
                    if let detail, !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(2) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                more
            }
            .padding(.horizontal, 18).padding(.vertical, 8).frame(minHeight: 48).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}
extension PanelLine where More == EmptyView {
    init(title: String, detail: String? = nil, on: Bool = false, lines: Int = 1, go: @escaping () -> Void) { self.init(title: title, detail: detail, on: on, lines: lines, go: go) { EmptyView() } }
}

/// A quiet line that does something: as easy to hit as the others.
private struct PanelMore: View {
    let title: String
    let go: () -> Void
    var body: some View {
        Button(action: go) {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.leading)
                .padding(.leading, 48).padding(.trailing, 18).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct PanelWords: View {
    /// Words read their own way, though the player around them never turns.
    static var direction: LayoutDirection { Words.current.language == "ar" ? .rightToLeft : .leftToRight }
    let text: String
    var busy = false
    var body: some View {
        HStack(spacing: 12) { if busy { ProgressView().tint(.white) }; Text(text).font(.subheadline).foregroundStyle(Theme.inkMuted) }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 14)
    }
}

/// Moves something in time by tenths of a second.
private struct Shift: View {
    let label: String
    let now: Double
    let to: (Double) -> Void

    var body: some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.subheadline).lineLimit(1).minimumScaleFactor(0.8)
                if now != 0 { Text(tr("Reset to 0")).font(.footnote.weight(.medium)).foregroundStyle(Theme.inkMuted).transition(.opacity) }
            }
            .frame(minHeight: 60).contentShape(.rect).onTapGesture { if now != 0 { to(0) } }
            Spacer(minLength: 6)
            step("minus", -0.1)
            Text(delayText(now)).font(.body.weight(.semibold).monospacedDigit()).frame(minWidth: 62).contentTransition(.numericText())
            step("plus", 0.1)
        }
        .padding(.leading, 20).padding(.trailing, 10).frame(minHeight: 60)
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.12)).frame(height: 0.5) }
        .animation(Motion.quick, value: now)
        .accessibilityElement().accessibilityLabel(label).accessibilityValue(delayText(now))
        .accessibilityAdjustableAction { to(now + ($0 == .increment ? 0.1 : -0.1)) }
    }

    private func step(_ symbol: String, _ by: Double) -> some View {
        Button { to(now + by) } label: { Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 44, height: 44).background(.white.opacity(0.12), in: .circle).contentShape(.circle) }
            .buttonStyle(.plain).buttonRepeatBehavior(.enabled)
    }
}

// MARK: Subtitles

/// Off, the languages asked for with all there is of them, and the others folded.
private struct SubtitleList: View {
    let model: PlayerModel
    @State private var unfolded: Set<String> = []

    var body: some View {
        let finder = model.subtitles, tracks = model.state.subtitleTracks
        let all = model.kid ? SubtitleLine.all(tracks, finder).filter { $0.track != nil } : SubtitleLine.all(tracks, finder)
        let on = tracks.first(where: \.selected), by = Dictionary(grouping: all.filter { !$0.offer }, by: \.lang)
        let shown = all.first { $0.track?.selected == true }?.lang, wanted = model.textLanguages
        let first = ([shown].compactMap(\.self) + wanted).reduce(into: [String]()) { if by[$1] != nil, !$0.contains($1) { $0.append($1) } }
        let rest = by.keys.filter { !first.contains($0) }.sorted { spokenLanguage($0) < spokenLanguage($1) }
        PanelTop(title: tr("Subtitles"), close: model.closePanels) {
            if finder.searching { ProgressView().tint(.white).padding(.trailing, 6).accessibilityLabel(tr("Looking for subtitles…")) }
        }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                PanelLine(title: tr("Off"), on: on == nil) { model.pickSubtitle(nil) }
                if let better = SubtitleLine.better(all) { line(better, over: tr("Better match")) }
                ForEach(first, id: \.self) { l in
                    head(spokenLanguage(l))
                    lines(by[l] ?? [], l)
                }
                if !rest.isEmpty {
                    head(tr("All languages"))
                    ForEach(rest, id: \.self) { l in
                        let open = unfolded.contains(l)
                        Button { withAnimation(Motion.quick) { if open { unfolded.remove(l) } else { unfolded.insert(l) } } } label: {
                            HStack { Text(spokenLanguage(l)).font(.body); Spacer(); Text("\(by[l]?.count ?? 0)").foregroundStyle(Theme.inkMuted).monospacedDigit()
                                Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted).rotationEffect(.degrees(open ? 180 : 0)) }
                                .padding(.leading, 48).padding(.trailing, 20).frame(minHeight: 48).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        if open { lines(by[l] ?? [], l) }
                    }
                }
                if all.isEmpty { PanelWords(text: finder.searching ? tr("Looking for subtitles…") : tr("No subtitles"), busy: finder.searching) }
                if !model.kid, !finder.searching { PanelMore(title: tr("Search all sources again")) { finder.again() } }
            }
            .padding(.bottom, 10)
        }
        .scrollBounceBehavior(.basedOnSize)
        if on != nil, !model.kid { Shift(label: tr("Subtitle sync"), now: model.state.subtitleDelay) { model.moveSubtitles(to: $0) } }
    }

    private func head(_ words: String) -> some View {
        Text(words).font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted).padding(.leading, 48).padding(.top, 14).padding(.bottom, 2).accessibilityAddTraits(.isHeader)
    }

    /// A handful at once; a language can have hundreds.
    private func lines(_ of: [SubtitleLine], _ l: String) -> some View {
        let many = unfolded.contains(l + "+") ? of.count : 6
        return Group {
            ForEach(of.prefix(many)) { line($0) }
            if of.count > many { PanelMore(title: tr("Load more")) { withAnimation(Motion.quick) { _ = unfolded.insert(l + "+") } } }
        }
    }

    private func line(_ l: SubtitleLine, over: String? = nil) -> some View {
        let finder = model.subtitles, url = l.found?.url
        let busy = url.map { finder.fetching == $0 || finder.translating.contains($0) } ?? false
        return PanelLine(title: over ?? l.title, detail: ([over == nil ? l.detail : l.title] + l.tags).joined(separator: " · "), on: l.track?.selected == true) {
            if let t = l.track { model.pickSubtitle(t) } else if let f = l.found { model.use(f) }
        } more: { if busy { ProgressView().tint(.white) } }
    }
}

// MARK: Sound

private struct SoundList: View {
    let model: PlayerModel
    var body: some View {
        let all = model.state.audioTracks
        PanelTop(title: tr("Audio"), close: model.closePanels) {}
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(all) { t in
                    let w = TrackWords.audio(t)
                    PanelLine(title: w.title, detail: w.detail, on: t.selected) { model.pickAudio(t) }
                }
                if all.count == 1 { PanelWords(text: tr("This file has one audio track.")).padding(.leading, 28) }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        if !model.kid { Shift(label: tr("Sync Offset"), now: model.state.audioDelay) { model.moveAudio(to: $0) } }
    }
}

// MARK: Episodes

private struct EpisodeList: View {
    let model: PlayerModel
    let app: AppModel
    @State private var browser: EpisodeBrowser?

    var body: some View {
        VStack(spacing: 0) {
            PanelTop(title: tr("Episodes"), close: model.closePanels) { if let browser { seasons(browser) } }
            if let browser { list(browser) } else { Spacer() }
        }
        .task(id: model.request.videoId) {
            if let browser { return await browser.follow() }
            let b = EpisodeBrowser(model)
            browser = b
            await b.load()
        }
    }

    @ViewBuilder private func seasons(_ b: EpisodeBrowser) -> some View {
        if b.parts.count > 1 || b.seasons.count > 1 {
            Menu {
                if b.parts.count > 1 { ForEach(b.parts, id: \.id) { p in Button(b.name(p)) { b.show(part: p) } } }
                else { ForEach(b.seasons, id: \.self) { n in Button(EpisodeBrowser.name(n)) { b.show(season: n) } } }
            } label: {
                HStack(spacing: 5) { Text(b.heading).lineLimit(1); Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold)) }
                    .font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink).frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    private func list(_ b: EpisodeBrowser) -> some View {
        let items = b.items, playing = items.firstIndex { $0.id == model.request.videoId }
        return ScrollViewReader { at in
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, e in
                        EpisodeLine(model: model, app: app, browser: b, item: e, next: playing.map { i == $0 + 1 } ?? false).id(e.id)
                    }
                }
                .padding(.horizontal, 10).padding(.bottom, 12)
            }
            .onAppear { at.scrollTo(model.request.videoId, anchor: .center) }
        }
    }
}

private struct EpisodeLine: View {
    let model: PlayerModel
    let app: AppModel
    let browser: EpisodeBrowser
    let item: EpisodeItem
    let next: Bool

    var body: some View {
        let v = item.video, clock = app.browse?.browsing.clock ?? BrowseClock(), later = EpisodeDates.isUpcoming(v.released, clock)
        let now = v.id == model.request.videoId, seen = !later && browser.watched.contains(v.key), mask = app.mask(watched: now || seen, next: next)
        Button {
            if browser.isHome { model.play(episode: v) } else { model.sleep.startedAnother(); model.start(browser.title, v, queued: nil) }
        } label: {
            HStack(spacing: 12) {
                Art(url: v.thumbnail ?? browser.title.backdrop, side: 128).blur(radius: mask.still ? 14 : 0).frame(width: 122, height: 69)
                    .overlay { if model.starting == v.id { Color.black.opacity(0.5); ProgressView().tint(.white) } }
                    .clipShape(.rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 3) {
                    Text([tr("S{s} E{e}", ["s": v.season, "e": v.episode]), now ? tr("Now Playing") : seen ? tr("Watched") : later ? EpisodeText.date(v.released) : item.runtime.map { tr("{n} min", ["n": $0]) }].compactMap(\.self).joined(separator: " · "))
                        .font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(1)
                    Text(mask.title ? tr("Episode {n}", ["n": v.episode]) : v.label).font(.subheadline.weight(.semibold)).lineLimit(2)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(8).background(.white.opacity(now ? 0.14 : 0), in: .rect(cornerRadius: 16)).contentShape(.rect)
        }
        .buttonStyle(.sinks).disabled(later).opacity(later ? 0.5 : 1).accessibilityAddTraits(now ? .isSelected : [])
    }
}

// MARK: Sources

private struct SourceRows: View {
    let model: PlayerModel
    let app: AppModel
    @State private var shown = 40

    var body: some View {
        let list = model.sourceList
        VStack(spacing: 0) {
            PanelTop(title: tr("Switch stream"), close: model.closePanels) { if list.busy { ProgressView().tint(.white).padding(.trailing, 6) } }
            if list.rows.isEmpty {
                PanelWords(text: list.busy ? tr("Searching sources…") : tr("No sources found"), busy: list.busy)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(list.rows.prefix(shown)) { r in row(r) }
                        if list.rows.count > shown { ProgressView().tint(.white).padding().onAppear { shown += 40 } }
                    }
                    .padding(.bottom, 10)
                }
                .onScrollPhaseChange { _, p in list.holding = p.isScrolling }
            }
        }
        .onAppear { list.load(model.sourcesRequest); arrange(true) }
        .onChange(of: list.desk.found.raw) { arrange(false) }
        .onChange(of: model.request.url) { arrange(true) }
        .onDisappear { list.holding = false }
    }

    private func arrange(_ asked: Bool) { withAnimation(Motion.quick) { model.sourceList.arrange(playing: model.request.url, host: nil, asked: asked) } }

    private func row(_ r: SourceSwitch.Row) -> some View {
        let opening = model.connecting.now?.key == r.id
        return Button {
            guard !r.isPlaying, !opening else { return }
            model.swap(to: r.source, key: r.id)
        } label: {
            HStack(spacing: 10) {
                SourceLines(source: r.source.parsed, note: r.isPlaying ? tr("Now Playing") : nil)
                if opening { Spacer(minLength: 0); ProgressView().tint(.white) }
            }
            .padding(.horizontal, 12).padding(.vertical, 11).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(r.isPlaying ? 0.13 : 0), in: .rect(cornerRadius: 14)).contentShape(.rect).padding(.horizontal, 8)
        }
        .buttonStyle(.plain).accessibilityAddTraits(r.isPlaying ? .isSelected : [])
        .disabled(model.connecting.now != nil && !opening)
    }
}
