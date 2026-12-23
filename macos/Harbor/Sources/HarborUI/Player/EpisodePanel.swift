import HarborKit
import SwiftUI

/// The show's episodes, or what the viewer lined up to play next, beside the film (episode-panel/).
struct EpisodePanel: View {
    let model: PlayerModel
    @State private var season: Int?
    @State private var choosing: Video?
    @State private var list: SourceList?

    var body: some View {
        VStack(spacing: 0) {
            header
            if !queueShown, choosing == nil { NextAheadRow(model: model).transition(.opacity) }
            if let choosing, let list { sources(choosing, list) } else if queueShown { queue } else { episodes }
        }
        .foregroundStyle(Theme.ink)
        .frame(width: 400)
        .frame(maxHeight: .infinity, alignment: .top)
        .darkGlass(in: .rect(cornerRadius: 18))
        .contentShape(Rectangle())
        .onTapGesture {}
        .onAppear { if season == nil { season = model.request.numbers?.season ?? model.seasons.first } }
        .onChange(of: model.request.videoId) { choosing = nil; season = model.request.numbers?.season }
    }

    /// What was pressed here, else the queue when it leads and holds something.
    @State private var onQueue: Bool?
    private var queueShown: Bool { !model.hasShow || !model.kid && (onQueue ?? (model.extras.queueLeads && !model.queued.isEmpty)) }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(queueShown ? tr("Up Next") : model.request.title.name).font(.system(size: 17, weight: .bold)).lineLimit(1)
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
                if !queueShown, model.seasons.count > 1, choosing == nil {
                    Menu {
                        ForEach(model.seasons, id: \.self) { n in Toggle(seasonName(n), isOn: Binding(get: { n == season }, set: { _ in withAnimation(Motion.quick) { season = n } })) }
                    } label: {
                        HStack(spacing: 5) { Text(seasonName(season ?? 1)); Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)) }
                            .font(.system(size: 12, weight: .medium)).padding(.horizontal, 11).frame(height: 27)
                            .background(Capsule().fill(.white.opacity(0.11)))
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                }
            }
        }
        .padding(16)
    }

    private func turn(queue: Bool) {
        withAnimation(Motion.quick) { onQueue = queue }
        model.remember("queueDrivesNav", .bool(queue))
    }

    private func seasonName(_ n: Int) -> String { n == 0 ? tr("Specials") : tr("Season {n}", ["n": n]) }

    private var episodes: some View {
        let all = model.videos.filter { $0.season == season }.sorted { $0.episode < $1.episode }
        return ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: 4) {
                    if all.isEmpty { PanelNote(text: tr("No episodes found for this season.")) }
                    ForEach(all, id: \.id) { v in
                        EpisodeRow(model: model, video: v, now: v.id == model.request.videoId, starting: model.starting == v.id,
                                   play: { model.play(episode: v) }, choose: { choose(v) }).id(v.id)
                    }
                }
                .padding(.horizontal, 10).padding(.bottom, 12)
                .id(season)
                .transition(.opacity)
            }
            .onAppear { proxy.scrollTo(model.request.videoId, anchor: .center) }
        }
    }

    private func choose(_ v: Video) {
        guard let app = model.appModel else { return }
        let l = SourceList(app: app)
        l.load(SourcesRequest(title: model.request.title, videoId: v.id, episode: v))
        list = l
        withAnimation(Motion.quick) { choosing = v }
    }

    private func sources(_ v: Video, _ list: SourceList) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelRow(icon: "chevron.backward", title: tr("S{s} E{e}", ["s": v.season, "e": v.episode]) + " · \(v.label)", ticks: false) { withAnimation(Motion.quick) { choosing = nil } }
                .padding(.horizontal, 8).padding(.bottom, 6)
            SourceRows(app: model.app, list: list, playing: v.id == model.request.videoId ? model.request.url : nil, notes: model.notes) { s in
                model.app?.asking(s.parsed) { choosing = nil; model.play(s, episode: v) }
            }
        }
        .transition(.opacity)
    }

    // MARK: Queue

    private var queue: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 4) {
                if model.queued.isEmpty { PanelNote(text: tr("Your queue is empty. Add an item or switch to This show.")) }
                ForEach(model.queued) { item in
                    QueueRow(model: model, item: item)
                        .draggable(item.id)
                        .dropDestination(for: String.self) { ids, _ in
                            guard let id = ids.first else { return false }
                            withAnimation(Motion.quick) { model.changeQueue { $0.move(id, onto: item.id) } }
                            return true
                        }
                }
            }
            .padding(.horizontal, 10).padding(.bottom, 12)
        }
    }
}

private struct EpisodeRow: View {
    let model: PlayerModel
    let video: Video
    let now: Bool
    let starting: Bool
    let play: () -> Void
    let choose: () -> Void
    @State private var over = false
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button(action: play) {
                    ZStack {
                        RemoteImage(video.thumbnail ?? model.request.title.backdrop, width: 128, height: 72)
                            .frame(width: 128, height: 72).background(.white.opacity(0.08))
                        Rectangle().fill(.black.opacity(over || starting ? 0.45 : 0))
                        if starting { ProgressView().controlSize(.small) } else {
                            Image(systemName: now ? "arrow.counterclockwise" : "play.fill").font(.system(size: 20)).opacity(over ? 1 : 0)
                        }
                    }
                    .frame(width: 128, height: 72)
                    .clipShape(.rect(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .help(now ? tr("Restart") : tr("Play"))
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("S{s} E{e}", ["s": video.season, "e": video.episode])).font(Typeface.caption).foregroundStyle(.white.opacity(0.6))
                    Text(video.label).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                    if now { Text(tr("Now Playing")).font(Typeface.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.8)) }
                    else if let when = ReleaseDay.coming(video.released) { Text(when).font(Typeface.caption).foregroundStyle(.white.opacity(0.6)) }
                }
                Spacer(minLength: 0)
                if over || open {
                    HStack(spacing: 4) {
                        IconChip(icon: "list.bullet", label: tr("Sources"), action: choose)
                        if !model.kid { IconChip(icon: "text.badge.plus", label: tr("Add to queue")) { model.enqueue(video) } }
                        if video.overview?.isEmpty == false { IconChip(icon: open ? "chevron.up" : "chevron.down", label: open ? tr("Hide details") : tr("Show details")) { withAnimation(Motion.quick) { open.toggle() } } }
                    }
                    .transition(.opacity)
                }
            }
            if open, let text = video.overview {
                Text(text).font(Typeface.small).foregroundStyle(.white.opacity(0.7)).fixedSize(horizontal: false, vertical: true).transition(.opacity)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(now ? 0.12 : over ? 0.08 : 0)))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { over = h } }
    }
}

private struct QueueRow: View {
    let model: PlayerModel
    let item: WatchQueue.Item
    @State private var over = false

    var body: some View {
        HStack(spacing: 12) {
            Button { model.play(queued: item) } label: {
                ZStack {
                    RemoteImage(item.video?.thumbnail ?? item.background ?? item.poster, width: 128, height: 72).frame(width: 128, height: 72).background(.white.opacity(0.08))
                    Rectangle().fill(.black.opacity(over ? 0.45 : 0))
                    if model.starting == item.id { ProgressView().controlSize(.small) } else { Image(systemName: "play.fill").font(.system(size: 20)).opacity(over ? 1 : 0) }
                }
                .frame(width: 128, height: 72)
                .clipShape(.rect(cornerRadius: 9))
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                if let v = item.video { Text(tr("S{s} E{e}", ["s": v.season, "e": v.episode]) + " · \(v.label)").font(Typeface.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1) }
            }
            Spacer(minLength: 0)
            if over { IconChip(icon: "xmark", label: tr("Remove from queue")) { withAnimation(Motion.quick) { model.changeQueue { $0.remove(item.id) } } }.transition(.opacity) }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(over ? 0.08 : 0)))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { over = h } }
    }
}

/// "12 January 2027" for an episode that isn't out yet.
enum ReleaseDay {
    @MainActor static func coming(_ released: String?) -> String? {
        guard let released, let day = try? Date(String(released.prefix(10)), strategy: .iso8601.year().month().day()), day > Date() else { return nil }
        return day.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: Words.current.language)))
    }
}
