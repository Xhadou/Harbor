import HarborKit
import SwiftUI

/// A season saved from one torrent that holds it, or an episode at a time where there is none
/// (season-download.ts, play-picker.tsx).
@MainActor
@Observable
final class SeasonDownload {
    @ObservationIgnored private let app: AppModel
    @ObservationIgnored let request: SourcesRequest
    private(set) var packs: [ScoredStream]?
    /// There were sources, but of single episodes only.
    private(set) var others = false
    private(set) var loading = false
    /// The pack being taken apart, and those that were.
    private(set) var working: ParsedStream?
    private(set) var taken: Set<ParsedStream> = []
    private(set) var note: String?
    private(set) var each = false
    @ObservationIgnored private var work: Task<Void, Never>?

    init(app: AppModel, request: SourcesRequest) { self.app = app; self.request = request }

    var number: Int? { request.season.first?.season }

    func load() async {
        guard !loading else { return }
        withAnimation(Motion.quick) { loading = true }
        let all = await app.sources(request)
        guard !Task.isCancelled else { loading = false; return }
        withAnimation(Motion.quick) {
            loading = false
            packs = all.filter { SeasonPack.isPack($0.parsed, season: number) }
            others = !all.isEmpty
        }
    }

    func stop() { work?.cancel() }

    private func say(_ s: String?) { withAnimation(Motion.quick) { note = s } }

    private var left: [Video] {
        SeasonPack.pending(request.season, title: request.title.id, in: app.extras.downloads.items) { FileManager.default.fileExists(atPath: $0.path) }
    }

    func take(_ s: ParsedStream) {
        guard working == nil, !each, !taken.contains(s) else { return }
        let episodes = left
        guard !episodes.isEmpty else { return say(tr("These episodes are already downloading.")) }
        withAnimation(Motion.quick) { working = s; note = nil }
        work = Task {
            let r = await fetch(s, episodes)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.quick) {
                working = nil
                if r.queued > 0 { taken.insert(s) }
                note = r.queued == 0 ? tr("No downloadable episode files were found in this season package. Pick another package.")
                    : r.failed > 0 ? tr("Queued {queued} of {total} episodes. Harbor could not match every episode in this package.", ["queued": r.queued, "total": r.total])
                    : tr("Queued {queued} of {total} episodes.", ["queued": r.queued, "total": r.total])
            }
        }
    }

    private func fetch(_ s: ParsedStream, _ episodes: [Video]) async -> SeasonResult {
        var r = SeasonResult(total: episodes.count)
        let desk = await app.extras.debrids.current(), torrents = app.extras.debrids.torrents, center = app.extras.downloads, opener = app.extras.opener
        // What a service has comes from there, as with a single episode; else from peers, all by one torrent.
        if !SourceRoute.isHeld(s, by: desk.slugs), torrents.allows(s), let found = try? await opener.files(of: s.stream) {
            let files = SeasonPack.files(found.files, for: episodes)
            for f in files where !Task.isCancelled {
                if center.add(request.title, video: f.video, videoId: f.video.id, source: SeasonPack.source(s, file: f.file)) != nil { r.queued += 1 }
            }
            if r.queued == 0 { await opener.finished(found.hash) }
            r.failed = r.total - r.queued
            if r.queued > 0 || desk.isEmpty { return r }
        }
        guard !desk.isEmpty else { r.failed = r.total; return r }
        let pack = SeasonPack.source(s)
        var queued = 0
        await inPairs(episodes) { [request] v in
            guard let link = try? await desk.link(pack, episode: EpisodeHint(season: v.season, episode: v.episode)).link, !Task.isCancelled,
                  SeasonPack.matches(link.filename, v), center.add(request.title, video: v, videoId: v.id, source: pack) != nil else { return }
            queued += 1
        }
        r.queued = queued
        r.failed = r.total - queued
        return r
    }

    /// No pack: each episode's own best source.
    func takeEach() {
        guard working == nil, !each else { return }
        let episodes = left
        guard !episodes.isEmpty else { return say(tr("These episodes are already downloading.")) }
        withAnimation(Motion.quick) { each = true; note = tr("Checking {total} episodes for sources.", ["total": episodes.count]) }
        work = Task {
            var done = 0, queued = 0
            await inPairs(episodes) { [self] v in
                if let s = await app.bestDownload(request.title, v, peers: app.extras.debrids.torrents.enabled), !Task.isCancelled,
                   app.extras.downloads.add(request.title, video: v, videoId: v.id, source: s.parsed, label: BestDownload.label(s.parsed)) != nil { queued += 1 }
                done += 1
                if !Task.isCancelled { say(tr("Checked {done} of {total} episodes.", ["done": done, "total": episodes.count])) }
            }
            guard !Task.isCancelled else { return }
            withAnimation(Motion.quick) { each = false }
            say(queued == 0 ? tr("No source was found for any of these episodes. Try refreshing or another addon.") : tr("Queued {queued} of {total} episodes.", ["queued": queued, "total": episodes.count]))
        }
    }
}

extension SourceOpener {
    /// What a torrent holds. It is there afterwards, at rest until something of it is asked for.
    func files(of stream: AddonStream) async throws -> (hash: String, files: [TorrentSource.File]) {
        guard let t = TorrentSource(stream) else { throw OpenFailure.failed("not a torrent") }
        let added = try await extras.torrents().add(magnet: t.magnet, trackers: t.trackers, file: nil)
        await chooseFiles(of: added.infoHash)
        return (added.infoHash, added.files.map { .init(index: $0.index, path: $0.path, length: $0.length) })
    }
}

extension AppModel {
    /// The season's episodes that aren't saved yet, to be saved together.
    func downloadSeason(_ title: TitleRef, _ episodes: [Video]) {
        let left = SeasonPack.pending(episodes, title: title.id, in: extras.downloads.items) { FileManager.default.fileExists(atPath: $0.path) }
        guard canDownload, let first = left.first else { return }
        showSources(SourcesRequest(title: title, videoId: first.id, episode: first, download: true, season: left))
    }
}

/// The season's packages, best first. Up and Down move, Return saves, Escape leaves.
struct SeasonDownloadView: View {
    let model: AppModel
    let request: SourcesRequest
    let active: Bool
    @State private var season: SeasonDownload
    @State private var focus = 0
    @State private var hovered: Int?
    @FocusState private var focused: Bool

    init(model: AppModel, request: SourcesRequest, active: Bool) {
        self.model = model; self.request = request; self.active = active
        _season = State(initialValue: SeasonDownload(app: model, request: request))
    }

    private var name: String { season.number.map { tr("Season {n}", ["n": $0]) } ?? tr("this season") }

    var body: some View {
        ZStack(alignment: .top) {
            RemoteImage(request.title.backdrop, width: 1600, height: 900)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .blur(radius: 60).opacity(0.35).clipped()
            Theme.canvas.opacity(0.72)
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(tr("Download")).font(Typeface.small.weight(.semibold)).foregroundStyle(Theme.inkSubtle).textCase(.uppercase)
                            Text(request.title.name).font(.system(size: 30, weight: .bold)).foregroundStyle(Theme.ink)
                            Text("\(name) · \(tr("{n} episodes", ["n": request.season.count]))").font(Typeface.lead).foregroundStyle(Theme.inkMuted)
                        }
                        .padding(.bottom, 16)
                        content
                    }
                    .frame(maxWidth: 900, alignment: .leading)
                    .padding(.horizontal, Theme.pageInset).padding(.top, 104).padding(.bottom, 64)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: focus) { _, f in withAnimation(Motion.quick) { proxy.scrollTo(f, anchor: .center) } }
            }
        }
        .background(Theme.canvas)
        .overlay(alignment: .topLeading) { BackButton(action: model.back) }
        .holdsKeys($focused, when: active, model: model)
        .onKeyPress(.escape) { model.back(); return .handled }
        .onKeyPress(.upArrow) { focus = max(focus - 1, 0); return .handled }
        .onKeyPress(.downArrow) { focus = min(focus + 1, max((season.packs?.count ?? 0) - 1, 0)); return .handled }
        .onKeyPress(.return) {
            guard let packs = season.packs else { return .handled }
            if packs.indices.contains(focus) { season.take(packs[focus].parsed) } else if packs.isEmpty { season.takeEach() }
            return .handled
        }
        .task { await season.load() }
        .onDisappear { season.stop() }
    }

    @ViewBuilder private var content: some View {
        if let packs = season.packs {
            if packs.isEmpty { none.transition(.opacity) } else {
                Text(tr("Choose one season package. Harbor will match and download every available episode from it."))
                    .font(Typeface.body).foregroundStyle(Theme.inkMuted).padding(.bottom, 4)
                if let note = season.note { said(note).padding(.bottom, 4) }
                ForEach(Array(packs.enumerated()), id: \.offset) { i, s in row(s.parsed, i).id(i) }
            }
        } else {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(tr("Searching sources…")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
            }
            .padding(.top, 24).transition(.opacity)
        }
    }

    private func said(_ s: String) -> some View {
        Text(s).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).contentTransition(.opacity).transition(.opacity)
    }

    private func row(_ s: ParsedStream, _ i: Int) -> some View {
        let facts = SourceDescription.facts(s), lit = (i == focus && active) || hovered == i
        let line = (facts.facts + sourceNotes(s, model.extras.debrids) + [s.stream.addonName]).filter { !$0.isEmpty }.joined(separator: " · ")
        let taken = season.taken.contains(s)
        return Button { focus = i; season.take(s) } label: {
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(facts.quality).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(line).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(1)
                    if let words = (s.stream.title ?? s.stream.behaviorHints?.filename)?.split(separator: "\n").first {
                        Text(words).font(Typeface.caption).foregroundStyle(Theme.inkSubtle).lineLimit(1).truncationMode(.middle).padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Group {
                    if season.working == s { ProgressView().controlSize(.small).tint(lit ? .black : .white) }
                    else { Label(taken ? tr("Queued") : tr("Download"), systemImage: taken ? "checkmark" : "arrow.down.to.line") }
                }
                .font(.system(size: 13, weight: .semibold)).padding(.horizontal, 14).frame(height: 32)
                .foregroundStyle(lit ? .black : Theme.ink)
                .background(Capsule().fill(lit ? AnyShapeStyle(.white) : AnyShapeStyle(Theme.fill)))
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.raised.opacity(lit ? 1 : 0.7)))
            .contentShape(Rectangle())
            .compositingGroup()
            .lift(lit, width: 900)
        }
        .buttonStyle(.plain)
        .contextMenu { SourceMenuItems(model: model, source: s) }
        .onHover { hovered = $0 ? i : (hovered == i ? nil : hovered) }
    }

    private var none: some View {
        VStack(spacing: 20) {
            Image(systemName: "shippingbox").font(.system(size: 22, weight: .medium)).foregroundStyle(Theme.inkMuted)
                .frame(width: 56, height: 56).background(Circle().fill(Theme.fillWell))
            VStack(spacing: 8) {
                Text(tr("No season package found")).font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.ink)
                Text(season.others ? tr("Harbor found episode sources for {season}, but none of them is a single downloadable package. It can still fetch the episodes one at a time.", ["season": name])
                        : tr("None of your addons returned a downloadable package for {season}. Harbor can still fetch the episodes one at a time, or you can refresh the sources.", ["season": name]))
                    .font(Typeface.body).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center).lineSpacing(3).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 480)
            }
            HStack(spacing: 10) {
                Button { season.takeEach() } label: {
                    HStack(spacing: 8) { if season.each { ProgressView().controlSize(.mini).transition(.opacity) }; Text(tr("Download episode by episode")) }
                }
                .buttonStyle(.settingMain).disabled(season.each)
                Button(tr("Refresh sources")) { Task { await season.load() } }.buttonStyle(.setting).disabled(season.loading)
                Button(tr("Source settings")) { model.openSettings(page: "sources") }.buttonStyle(.setting)
            }
            if let note = season.note { said(note) }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 60)
    }
}

/// Over a season's episodes: all of them at once, and whether new ones come by themselves
/// (episode-downloads-menu.tsx).
struct SeasonDownloadButton: View {
    let model: AppModel
    let title: TitleRef
    let episodes: [Video]
    var size: CGFloat = 34

    var body: some View {
        if model.canDownload {
            let desk = model.extras.autoDownloads, on = desk[title.id] != nil
            let left = SeasonPack.pending(episodes, title: title.id, in: model.extras.downloads.items).count
            Menu {
                Button { model.downloadSeason(title, episodes) } label: {
                    Label(left > 0 ? tr("Download this season") : tr("Season saved offline"), systemImage: left > 0 ? "arrow.down.to.line" : "checkmark")
                    if left > 0 { Text(tr("{n} episodes", ["n": left])) }
                }
                .disabled(left == 0)
                Divider()
                Toggle(isOn: Binding(get: { on }, set: { _ in desk.toggle(title) })) {
                    Text(tr("Auto-download new episodes"))
                    Text(on ? tr("Enabled for newly released episodes") : tr("Grab each new episode as it airs"))
                }
                if on { Button(tr("Schedule & options"), systemImage: "slider.horizontal.3") { model.backToPlace(.downloads); model.desk.ask { close in AutoDownloadDialog(model: model, close: close) } } }
            } label: {
                Image(systemName: on ? "arrow.down.circle.fill" : "arrow.down.to.line").font(.system(size: size * 0.4, weight: .semibold)).contentTransition(.symbolEffect(.replace))
                    .frame(width: size, height: size).background(Circle().fill(Theme.fillWell)).contentShape(Circle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().foregroundStyle(Theme.ink)
            .help(on ? tr("Automatic downloads enabled") : tr("Download")).accessibilityLabel(tr("Download"))
        }
    }
}
