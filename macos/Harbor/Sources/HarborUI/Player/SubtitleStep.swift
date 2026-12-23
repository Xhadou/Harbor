import HarborKit
import SwiftUI

/// What the viewer settled before the film began.
enum FirstSubtitle: Hashable { case none, online(OnlineSubtitle) }

extension AppModel {
    /// Whether subtitles are asked for between the source and the film: only for one picked by hand.
    func asksSubtitles(_ r: PlaybackRequest) -> Bool {
        playerExtras.asksSubtitles && !r.auto && !r.isLive && !r.fromPlaylist && extras.party.joined == false && active?.kid != true && playback == nil
    }

    func chooseSubtitles(for r: PlaybackRequest) {
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { choosingSubtitles = r }
    }

    /// `pick`: nil lets the player choose as it always does.
    func start(_ r: PlaybackRequest, with pick: FirstSubtitle?) {
        var next = r
        next.firstSubtitle = pick
        start(next)
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { choosingSubtitles = nil }
    }

    func dropSubtitleStep() { withAnimation(Motion.pick(Motion.close, reduce: reduceMotion)) { choosingSubtitles = nil } }
}

/// "Choose subtitles", over the window before the film starts (play-picker/subtitle-select-step.tsx).
struct SubtitleStep: View {
    let app: AppModel
    let request: PlaybackRequest
    @State private var finder: SubtitleFinder
    @State private var picked: FirstSubtitle?
    /// Touched by the viewer: what is found later doesn't move it.
    @State private var byHand = false
    @State private var lang: String?
    @State private var shown = 60
    @State private var width: CGFloat = 900
    @FocusState private var focused: Bool

    init(app: AppModel, request: PlaybackRequest) {
        self.app = app; self.request = request
        _finder = State(initialValue: SubtitleFinder(app: app))
    }

    private struct Group { var id: String; var items: [RankedSubtitle] }

    private var found: [RankedSubtitle] { finder.found.filter { !SubLang.isOffer($0.subtitle.lang) } }
    private var groups: [Group] {
        var order: [String] = [], by: [String: [RankedSubtitle]] = [:]
        for r in found {
            let k = langKey(r.subtitle.lang)
            if by[k] == nil { order.append(k) }
            by[k, default: []].append(r)
        }
        return order.map { Group(id: $0, items: by[$0]!) }
    }

    var body: some View {
        let groups = groups, best = finder.automatic.first?.url, waiting = finder.searching && found.isEmpty
        ZStack {
            FilmBackdrop(request: request).contentShape(Rectangle()).onTapGesture {}
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("Choose subtitles")).font(.system(size: 26, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(context).font(.system(size: 14)).foregroundStyle(Theme.inkMuted).lineLimit(1)
                }
                HStack(spacing: 0) {
                    languages(groups).frame(width: width < 620 ? 150 : 196)
                    Rectangle().fill(.white.opacity(0.08)).frame(width: 1)
                    tracks(groups, best: best, waiting: waiting)
                }
                .background(.black.opacity(0.35), in: .rect(cornerRadius: 22))
                .clipShape(.rect(cornerRadius: 22))
                HStack {
                    Button(tr("Skip, let Harbor choose")) { app.start(request, with: nil) }
                        .buttonStyle(.plain).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.inkMuted)
                    Spacer(minLength: 12)
                    FilmPill(tr("Start playback"), symbol: "play.fill", prominent: true, action: go).disabled(waiting && picked == nil).opacity(waiting && picked == nil ? 0.5 : 1)
                }
            }
            .frame(maxWidth: 860)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .padding(.horizontal, 32).padding(.top, 84).padding(.bottom, 32)
        }
        .overlay(alignment: .topLeading) { BackButton { app.dropSubtitleStep() } }
        .ignoresSafeArea()
        .animation(Motion.quick, value: lang)
        .animation(Motion.quick, value: picked)
        .animation(Motion.quick, value: finder.found.isEmpty)
        .animation(Motion.quick, value: finder.searching)
        .focusable().focusEffectDisabled().focused($focused)
        .onKeyPress(.escape) { app.dropSubtitleStep(); return .handled }
        .onKeyPress(.return) { go(); return .handled }
        .onKeyPress(.downArrow) { step(1); return .handled }
        .onKeyPress(.upArrow) { step(-1); return .handled }
        .onAppear {
            focused = true
            finder.begin(request.subtitleFilm, langs: app.subtitleLangs.isEmpty ? ["en"] : app.subtitleLangs) {}
        }
        .onChange(of: best) { settle(best) }
        .onChange(of: finder.searched) { settle(best) }
        .onDisappear { finder.stop() }
    }

    /// The best one is picked until the viewer picks; with none in their languages it starts without.
    private func settle(_ best: String?) {
        guard !byHand else { return }
        if let r = found.first(where: { $0.id == best }) { picked = .online(r.subtitle) } else if finder.searched { picked = FirstSubtitle.none }
    }

    private func go() {
        guard picked != nil || !finder.searching else { return }
        app.start(request, with: picked)
    }

    private func pick(_ p: FirstSubtitle) { byHand = true; picked = p }

    private func step(_ by: Int) {
        let all: [FirstSubtitle] = [.none] + visible(groups).prefix(shown).map { .online($0.subtitle) }
        let at = picked.flatMap { all.firstIndex(of: $0) } ?? 0
        pick(all[min(max(at + by, 0), all.count - 1)])
    }

    private var context: String {
        guard let v = request.episode else { return request.title.name }
        return [request.title.name, tr("S{s} E{e}", ["s": v.season, "e": v.episode]), v.label].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func visible(_ groups: [Group]) -> [RankedSubtitle] { lang.flatMap { l in groups.first { $0.id == l }?.items } ?? found }

    private func languages(_ groups: [Group]) -> some View {
        ScrollView(.vertical) {
            VStack(spacing: 2) {
                PanelRow(title: tr("All languages"), chosen: lang == nil, ticks: false) { lang = nil; shown = 60 } trailing: { number(found.count) }
                ForEach(groups, id: \.id) { g in
                    PanelRow(title: spokenLanguage(g.id), chosen: lang == g.id, ticks: false) { lang = g.id; shown = 60 } trailing: { number(g.items.count) }
                }
            }
            .padding(10)
        }
    }

    private func number(_ n: Int) -> some View { Text("\(n)").font(Typeface.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.5)) }

    private func tracks(_ groups: [Group], best: String?, waiting: Bool) -> some View {
        let list = visible(groups)
        return ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: 2) {
                    PanelRow(title: tr("No subtitles"), chosen: picked == FirstSubtitle.none) { pick(.none) }.id("none")
                    ForEach(list.prefix(shown)) { r in
                        let s = r.subtitle
                        PanelRow(title: s.releaseName ?? spokenLanguage(s.lang), detail: [spokenLanguage(s.lang), s.from, s.format?.uppercased()].compactMap { $0 }.joined(separator: " · "), chosen: picked == .online(s)) {
                            pick(.online(s))
                        } trailing: {
                            HStack(spacing: 5) {
                                if s.url == best { SubtitleTag(text: tr("Best match")) }
                                ForEach(SubtitleFlags.short(s), id: \.self) { SubtitleTag(text: $0) }
                                if let p = r.percent, p > 0 { Text("\(p)%").font(Typeface.caption.monospacedDigit()).foregroundStyle(.white.opacity(p >= 75 ? 0.9 : 0.5)) }
                            }
                        }
                        .id(s.url)
                    }
                    if list.count > shown { Chip(title: tr("Load more")) { shown += 60 }.padding(.vertical, 8) }
                    if finder.searching {
                        HStack(spacing: 8) { ProgressView().controlSize(.small); Text(tr("Finding subtitles…")).font(Typeface.small).foregroundStyle(.white.opacity(0.6)); Spacer(minLength: 0) }
                            .padding(.horizontal, 12).padding(.vertical, 10)
                    } else if finder.searched, found.isEmpty {
                        PanelNote(text: tr("No subtitles found. Start anyway, Harbor keeps looking while you watch."))
                    }
                }
                .padding(10)
            }
            .onChange(of: picked) { if byHand { withAnimation(Motion.quick) { proxy.scrollTo(id(picked)) } } }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func id(_ p: FirstSubtitle?) -> String { if case .online(let s)? = p { s.url } else { "none" } }
}
