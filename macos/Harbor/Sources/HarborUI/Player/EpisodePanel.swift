import HarborKit
import SwiftUI

/// The show's episodes, or what the viewer lined up to play next, beside the film (episode-panel/).
struct EpisodePanel: View {
    let model: PlayerModel
    @State private var browser: EpisodeBrowser
    @State private var choosing: Choice?
    @State private var list: SourceList?
    /// What was pressed here, else the queue when it leads and holds something.
    @State private var onQueue: Bool?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Choice: Equatable { var video: Video; var saving: Bool }

    init(model: PlayerModel) {
        self.model = model
        _browser = State(initialValue: EpisodeBrowser(model))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if !queueShown, choosing == nil { NextAheadRow(model: model).transition(.opacity) }
            if let choosing, let list {
                EpisodeSources(model: model, list: list, video: choosing.video, title: browser.title, meta: browser.meta, saving: choosing.saving) { leave() }.transition(.opacity)
            } else if queueShown { PanelQueue(model: model).transition(.opacity) } else { episodes }
        }
        .foregroundStyle(Theme.ink)
        .frame(maxWidth: 440)
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay { if let step = model.waitsFor { ConnectCover(step: step) { model.cancelWaiting() }.transition(.opacity) } }
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: model.waitsFor)
        .clipShape(.rect(cornerRadius: 18))
        .darkGlass(in: .rect(cornerRadius: 18))
        .contentShape(Rectangle())
        .onTapGesture {}
        .task { await browser.load() }
        .onChange(of: model.request.videoId) { choosing = nil; Task { await browser.follow() } }
    }

    private var queueShown: Bool { !model.hasShow || !model.kid && (onQueue ?? (model.extras.queueLeads && !model.queued.isEmpty)) }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(queueShown ? tr("Up Next") : browser.title.name).font(.system(size: 17, weight: .bold)).lineLimit(1)
                    if let v = model.request.episode {
                        Text(tr("Now playing: {label}", ["label": tr("S{s} E{e}", ["s": v.season, "e": v.episode]) + " · \(v.label)"]))
                            .font(Typeface.small).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                IconChip(icon: "xmark", label: tr("Close")) { model.tools.set { model.tools.episodes = false } }
            }
            HStack(spacing: 6) {
                if model.hasShow, !model.kid {
                    Chip(title: tr("Queue"), on: queueShown, count: model.queued.isEmpty ? nil : model.queued.count) { turn(queue: true) }
                    Chip(title: tr("This show"), on: !queueShown) { turn(queue: false) }
                }
                Spacer(minLength: 0)
                if !queueShown, browser.seasons.count > 1 || browser.parts.count > 1, choosing == nil { menu.transition(.opacity) }
            }
        }
        .padding(16)
    }

    /// The seasons or, where those are titles of their own, all of them.
    private var menu: some View {
        PanelMenu {
            if browser.parts.count > 1 {
                ForEach(browser.parts) { p in Toggle(browser.name(p), isOn: Binding(get: { p.id == browser.part && browser.season != 0 }, set: { _ in browser.show(part: p) })) }
                if browser.seasons.contains(0) { Toggle(EpisodeBrowser.name(0), isOn: Binding(get: { browser.season == 0 }, set: { _ in browser.show(season: 0) })) }
            } else {
                ForEach(browser.seasons, id: \.self) { n in Toggle(EpisodeBrowser.name(n), isOn: Binding(get: { n == browser.season }, set: { _ in browser.show(season: n) })) }
            }
        } label: {
            HStack(spacing: 5) { Text(browser.heading).lineLimit(1).truncationMode(.middle).contentTransition(.opacity); Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)) }
                .font(.system(size: 12, weight: .medium)).padding(.horizontal, 11).frame(height: 27).frame(maxWidth: 210).fixedSize(horizontal: true, vertical: false)
                .background(Capsule().fill(.white.opacity(0.11)))
        }
        .buttonStyle(.plain)
    }

    private func turn(queue: Bool) {
        withAnimation(Motion.quick) { onQueue = queue; if queue { choosing = nil } }
        model.remember("queueDrivesNav", .bool(queue))
    }

    private var episodes: some View {
        let all = browser.items, next = model.appModel?.nextEpisode(after: model.request)?.id, list = "\(browser.title.id) \(browser.season)"
        return ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: 4) {
                    if all.isEmpty { PanelNote(text: tr("No episodes found for this season.")) }
                    ForEach(all) { e in
                        PanelEpisodeRow(model: model, browser: browser, item: e, next: e.id == next) { saving in choose(e.video, saving: saving) }.id(e.id)
                    }
                    jumps
                }
                .padding(.horizontal, 10).padding(.bottom, 12)
                .id(list)
                .transition(.opacity)
            }
            .onAppear { proxy.scrollTo(model.request.videoId, anchor: .center) }
            .onChange(of: list) {
                let playing = all.contains { $0.id == model.request.videoId }
                proxy.scrollTo(playing ? model.request.videoId : all.first?.id, anchor: playing ? .center : .top)
            }
        }
        .transition(.opacity)
    }

    /// At the end of the list: to the season or the part before, and after.
    @ViewBuilder private var jumps: some View {
        let before = browser.jump(-1), after = browser.jump(1)
        if before != nil || after != nil {
            HStack(spacing: 8) {
                if let before { JumpButton(jump: before, back: true) }
                if let after { JumpButton(jump: after, back: false) }
            }
            .padding(.top, 8)
        }
    }

    private func choose(_ v: Video, saving: Bool) {
        guard let app = model.appModel else { return }
        let l = SourceList(app: app)
        l.load(SourcesRequest(title: browser.title, videoId: v.id, episode: v, download: saving))
        list = l
        withAnimation(Motion.quick) { choosing = .init(video: v, saving: saving) }
    }

    private func leave() { withAnimation(Motion.quick) { choosing = nil } }
}

private struct JumpButton: View {
    let jump: EpisodeBrowser.Jump
    let back: Bool
    @State private var over = false

    var body: some View {
        Button(action: jump.go) {
            HStack(spacing: 7) {
                if back { Image(systemName: "chevron.backward").font(.system(size: 11, weight: .bold)) }
                Text(jump.label).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                if !back { Image(systemName: "chevron.forward").font(.system(size: 11, weight: .bold)) }
            }
            .padding(.horizontal, 14).frame(maxWidth: .infinity).frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(over ? 0.18 : 0.1))).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(jump.label)
        .onHover { over = $0 }.animation(.easeOut(duration: 0.14), value: over)
    }
}

/// "12 January 2027" for an episode that isn't out yet.
enum ReleaseDay {
    @MainActor static func coming(_ released: String?, _ clock: BrowseClock = BrowseClock()) -> String? {
        guard let released, EpisodeDates.isUpcoming(released, clock), let day = try? Date(String(released.prefix(10)), strategy: .iso8601.year().month().day()) else { return nil }
        return day.formatted(Date.FormatStyle(locale: Locale(identifier: Words.current.language), timeZone: .gmt).day().month(.wide).year())
    }
}
