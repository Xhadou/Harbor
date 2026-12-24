import AppKit
import HarborEngine
import HarborKit
import SwiftUI

/// Every download of this Mac, running and finished (downloads-store.ts). The list is one for all
/// profiles, as in the released app, and is kept beside the app's other files; the sources'
/// headers stay in memory.
@MainActor
@Observable
final class DownloadCenter {
    /// Newest first.
    private(set) var items: [DownloadItem] = []
    /// Bytes a second, by download.
    private(set) var speeds: [String: Double] = [:]
    /// Being deleted: its buttons rest.
    private(set) var removing: Set<String> = []

    @ObservationIgnored private unowned let extras: Extras
    @ObservationIgnored private var running: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var headers: [String: [String: String]] = [:]
    @ObservationIgnored private var torrents: [String: OpenTorrent] = [:]
    @ObservationIgnored private var keeping: Task<Void, Never>?
    @ObservationIgnored private let dock = DockProgress()

    enum Trouble: LocalizedError {
        case missing, shared, folder, noSource, settled
        var errorDescription: String? {
            switch self {
            case .missing: tr("The downloaded file is missing or no longer exists.")
            case .shared: tr("This file is shared with another download or is in use by the player.")
            case .folder: tr("The download path is not a regular file; folders cannot be deleted here.")
            case .noSource: tr("Choose a download source again; this item's source cannot be recovered.")
            case .settled: tr("The download finished or failed before this action completed.")
            }
        }
    }

    init(extras: Extras) {
        self.extras = extras
        if let data = try? Data(contentsOf: Self.file), let kept = try? JSONDecoder().decode([DownloadItem].self, from: data) {
            items = kept.map(\.afterRestart).sorted { $0.startedAt > $1.startedAt }
        }
    }

    var activeCount: Int { items.count(where: \.active) }
    var desk: HomeDesk { extras.app.desk }
    var settings: DownloadSettings { DownloadSettings(settings: extras.app.settings) }
    var folder: URL { settings.folder.map { URL(filePath: $0, directoryHint: .isDirectory) } ?? AppPaths.downloads }

    subscript(id: String) -> DownloadItem? { items.first { $0.id == id } }

    /// What stands for this video: one under way before one that is there, before one that failed.
    func item(title: String, video: String) -> DownloadItem? {
        let all = items.filter { $0.titleId == title && $0.videoId == video && $0.status != .canceled }
        return all.first(where: \.active) ?? all.first { $0.status == .done } ?? all.first
    }

    /// A finished download of this video whose file is still there.
    func saved(title: String, video: String) -> DownloadItem? {
        items.first { $0.titleId == title && $0.videoId == video && $0.status == .done && FileManager.default.fileExists(atPath: $0.path) }
    }

    // MARK: Starting

    /// `to` is a place the viewer named; else the downloads folder, under a name nothing has yet.
    @discardableResult
    func add(_ title: TitleRef, video: Video?, videoId: String, source: ParsedStream, label said: String? = nil, to place: URL? = nil) -> String? {
        var from = DownloadSource(source.stream)
        if source.cached.values.contains(true) || source.inLibrary.values.contains(true) { from.held = true }
        guard from.url != nil || from.infoHash != nil else { return nil }
        if let same = items.first(where: { $0.active && $0.videoId == videoId && $0.source.key == from.key }) { return same.id }
        let label = said ?? SourceDescription.facts(source).quality
        let numbers = video.map { ($0.season, $0.episode) } ?? (title.isMovie ? nil : seasonEpisode(title.id, videoId).map { ($0.season, $0.episode) })
        var dir = folder
        if settings.folderPerTitle { dir.append(path: DownloadName.clean(title.name).isEmpty ? "download" : DownloadName.clean(title.name), directoryHint: .isDirectory) }
        let name = DownloadName.file(title: title.name, releaseInfo: title.releaseInfo, season: numbers?.0, episode: numbers?.1, label: label, ext: DownloadName.ext(of: from))
        let file = place ?? DownloadName.free(dir.appending(path: name)) { f in
            items.contains { $0.path == f.path } || FileManager.default.fileExists(atPath: f.path)
        }
        var d = DownloadItem(id: UUID().uuidString, titleId: title.id, type: title.type, name: title.name, videoId: videoId, source: from, path: file.path, startedAt: nowMs())
        d.poster = title.poster; d.background = title.backdrop; d.logo = title.logoArt; d.releaseInfo = title.releaseInfo; d.genres = title.genres
        d.season = numbers?.0; d.episode = numbers?.1
        d.episodeName = video?.label; d.thumbnail = video?.thumbnail
        d.label = label
        d.release = ReleaseMark(source)
        if from.needsHeaders { headers[d.id] = StreamSetup.headers(of: source.stream) }
        items.insert(d, at: 0)
        begin(d.id)
        return d.id
    }

    private func begin(_ id: String) {
        guard running[id] == nil else { return }
        change(id) { $0.status = .downloading; $0.error = nil }
        running[id] = Task { [weak self] in
            await self?.run(id)
            guard let self else { return }
            running[id] = nil
            speeds[id] = nil
            await letGo(id)
        }
    }

    private func run(_ id: String) async {
        guard let d = self[id], let engine = extras.engine() else { return change(id) { $0.status = .error; $0.error = tr("Download is unavailable.") } }
        do {
            try? FileManager.default.createDirectory(at: d.file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let link: String
            var asked = headers[id] ?? [:]
            if let address = d.source.url, ServerCopy.isAddress(address) {
                let file = try await extras.app.servers.file(at: address)
                (link, asked) = (file.url, file.headers)
            } else if TorrentSource(d.source.stream) != nil, let held = try await extras.debrids.link(d) {
                link = held
            } else if TorrentSource(d.source.stream) != nil {
                let numbers = d.season.flatMap { s in d.episode.map { EpisodeHint(season: s, episode: $0) } }
                let (torrent, url) = try await extras.opener.download(d.source.stream, episode: numbers)
                if let torrent {
                    torrents[id] = torrent
                    await extras.opener.chooseFiles(of: torrent.infoHash)
                }
                link = url
            } else if let url = d.source.url {
                link = url
            } else { throw Trouble.noSource }
            // Stopped while the source was being asked.
            guard self[id]?.status == .downloading else { return }
            var mark = (bytes: d.received, at: ContinuousClock.now)
            var shown = ContinuousClock.now - .seconds(1)
            for try await step in engine.downloads.start(.init(id: id, url: link, destination: d.file, headers: asked)) {
                switch step {
                case .started(let resumed, let total):
                    mark = (resumed, .now)
                    change(id) { $0.received = resumed; $0.total = total ?? $0.total }
                case .received(let got, let total):
                    let now = ContinuousClock.now
                    guard now - shown >= .milliseconds(250) else { continue }
                    shown = now
                    if now - mark.at >= .milliseconds(750) {
                        let gap = now - mark.at
                        speeds[id] = Double(got - mark.bytes) / (Double(gap.components.seconds) + Double(gap.components.attoseconds) / 1e18)
                        mark = (got, now)
                    }
                    change(id, soon: true) { $0.received = got; $0.total = total ?? $0.total }
                case .finished(let got):
                    change(id) { $0.status = .done; $0.received = got; $0.total = got; $0.error = nil }
                    headers[id] = nil
                case .cancelled(let got):
                    change(id) { $0.received = got; if $0.status == .downloading { $0.status = .interrupted } }
                case .failed: break
                }
            }
        } catch {
            guard self[id]?.status == .downloading else { return }
            let why = (error as? OpenFailure).map { _ in tr("No sources found") } ?? (error as? ServerError)?.text ?? error.localizedDescription
            log.warning("download failed: \(why, privacy: .public)")
            change(id) { $0.status = .error; $0.error = tr(why) }
        }
    }

    /// The torrent goes once its last download is done; the file that was saved is the one to keep.
    private func letGo(_ id: String) async {
        guard let t = torrents[id] else { return }
        if self[id]?.status == .paused { return await extras.opener.chooseFiles(of: t.infoHash) }
        torrents[id] = nil
        await extras.opener.finished(t.infoHash)
    }

    /// The files of a torrent that still have to come.
    func files(of infoHash: String) -> [Int] {
        torrents.filter { $0.value.infoHash == infoHash && self[$0.key]?.status == .downloading }.map(\.value.file)
    }

    func keeps(_ infoHash: String) -> Bool { torrents.contains { $0.value.infoHash == infoHash } }

    // MARK: What can be asked of one

    struct Can: Equatable { var play = false, pause = false, resume = false, cancel = false, retry = false, delete = false }

    func can(_ d: DownloadItem) -> Can {
        guard !removing.contains(d.id) else { return Can() }
        let again = d.source.url != nil || d.source.infoHash != nil
        let headed = !d.source.needsHeaders || headers[d.id] != nil
        return Can(play: d.status == .done, pause: d.status == .downloading, resume: d.status == .paused, cancel: d.active,
                   retry: [.error, .interrupted, .canceled].contains(d.status) && again && headed, delete: true)
    }

    func pause(_ id: String) {
        guard let d = self[id], can(d).pause else { return }
        change(id) { $0.status = .paused }
        stop(id)
    }

    func resume(_ id: String) { goOn(id) { $0.resume } }
    func retry(_ id: String) { goOn(id) { $0.retry } }

    @discardableResult private func goOn(_ id: String, if allowed: @escaping (Can) -> Bool) -> Task<Void, Never> {
        Task {
            // The writer before has to have let go of the file.
            await running[id]?.value
            guard let d = self[id], allowed(can(d)) else { return }
            begin(id)
        }
    }

    func cancel(_ id: String) {
        guard let d = self[id], can(d).cancel else { return }
        let paused = d.status == .paused
        change(id) { $0.status = .canceled; $0.canceledAt = nowMs() }
        stop(id)
        if paused { Task { await letGo(id) } }
    }

    private func stop(_ id: String) {
        guard running[id] != nil, Engine.shared.isRunning else { return }
        Task { try? await Engine.shared.downloads.cancel(id) }
    }

    /// The file, what is there of it, and its line in the list.
    func delete(_ id: String) async throws {
        guard let d = self[id], !removing.contains(id) else { return }
        removing.insert(id)
        defer { removing.remove(id) }
        if d.active { change(id) { $0.status = .canceled }; stop(id) }
        await running[id]?.value
        await letGo(id)
        let others = items.filter { $0.id != id }.flatMap { [$0.file, URL(filePath: $0.partPath)] }
        if let engine = extras.engine() {
            for file in [d.file, URL(filePath: d.partPath)] {
                let info = try await engine.downloads.info(file)
                guard info.exists else { continue }
                guard info.isFile else { throw Trouble.folder }
                let playing = extras.app.playback.flatMap { $0.isRemote ? nil : URL(filePath: $0.url) }
                guard playing?.path != file.path, !others.contains(where: { $0.path == file.path }) else { throw Trouble.shared }
                try await engine.downloads.delete(file, playing: playing, inUse: others, expected: info)
            }
        }
        headers[id] = nil
        withAnimation(Motion.pick(Motion.quick, reduce: extras.app.reduceMotion)) { items.removeAll { $0.id == id } }
        keep()
    }

    enum Act { case pause, resume, cancel, retry, delete }

    /// The same for several, one after the other, and what came of it (runDownloadBatch).
    func each(_ ids: [String], _ act: Act) async -> DownloadBatch {
        var out = DownloadBatch()
        for id in ids {
            guard let d = self[id] else { out.skipped += 1; continue }
            let can = can(d)
            do {
                switch act {
                case .pause where can.pause, .cancel where can.cancel:
                    act == .pause ? pause(id) : cancel(id)
                    await running[id]?.value
                    guard self[id]?.status == (act == .pause ? .paused : .canceled) else { throw Trouble.settled }
                case .resume where can.resume: await goOn(id) { $0.resume }.value
                case .retry where can.retry: await goOn(id) { $0.retry }.value
                case .delete where can.delete: try await delete(id)
                default: out.skipped += 1; continue
                }
                out.done += 1
            } catch { out.failed.append(.init(name: d.name, why: error.localizedDescription)) }
        }
        return out
    }

    /// Does it, and says what of it didn't work.
    func run(_ act: Act, on items: [DownloadItem]) {
        Task { [desk] in
            guard let said = await each(items.map(\.id), act).message else { return }
            desk.ask { close in ToldDialog(title: tr("Downloads"), text: said, close: close) }
        }
    }

    func reveal(_ d: DownloadItem) {
        guard FileManager.default.fileExists(atPath: d.path) else { return complain(Trouble.missing) }
        NSWorkspace.shared.activateFileViewerSelecting([d.file])
    }

    // MARK: Playing

    /// Plays the saved file, online or not.
    func play(_ d: DownloadItem, fromStart: Bool = false) {
        guard FileManager.default.fileExists(atPath: d.path) else { return complain(Trouble.missing) }
        Task {
            let request = await request(d, fromStart: fromStart)
            extras.app.start(request)
        }
    }

    func request(_ d: DownloadItem, meta known: Meta? = nil, fromStart: Bool = false) async -> PlaybackRequest {
        let app = extras.app, title = TitleRef(d)
        let meta: Meta? = if let known { known } else { await details(title) }
        return PlaybackRequest(download: d, meta: meta ?? offlineMeta(d), startMs: fromStart ? nil : app.resumeMs(title, videoId: d.videoId))
    }

    /// The title's own details, when they come at once; without a network the film doesn't wait.
    private func details(_ title: TitleRef) async -> Meta? {
        let app = extras.app
        return await withTaskGroup(of: Meta?.self) { group in
            group.addTask { try? await app.meta(title) }
            group.addTask { try? await Task.sleep(for: .milliseconds(1500)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// What the downloads alone know of a title: a show's saved episodes follow one another offline.
    private func offlineMeta(_ d: DownloadItem) -> Meta {
        let saved = items.filter { $0.titleId == d.titleId && $0.status == .done && $0.season != nil }
        var seen = Set<String>()
        return Meta(id: d.titleId, type: d.type, name: d.name, poster: d.poster, background: d.background, logo: d.logo, releaseInfo: d.releaseInfo, genres: d.genres,
                    videos: saved.filter { seen.insert($0.videoId).inserted }.map { Video(id: $0.videoId, title: $0.episodeName, season: $0.season ?? 0, episode: $0.episode ?? 0, thumbnail: $0.thumbnail) })
    }

    // MARK: Keeping

    private func change(_ id: String, soon: Bool = false, _ edit: (inout DownloadItem) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        var d = items[i]
        edit(&d)
        guard d != items[i] else { return }
        let moved = d.status != items[i].status
        if moved { withAnimation(Motion.pick(Motion.quick, reduce: extras.app.reduceMotion)) { items[i] = d } } else { items[i] = d }
        dock.show(DownloadProgress.of(items))
        soon ? keepSoon() : keep()
    }

    private func keepSoon() {
        guard keeping == nil else { return }
        keeping = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.keep()
        }
    }

    private func keep() {
        keeping?.cancel()
        keeping = nil
        guard let data = try? JSONEncoder().encode(items) else { return }
        // Links to sources can be private: for this user's eyes only.
        try? data.write(to: Self.file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.file.path)
    }

    /// Before quitting: what is there of each is kept for the next time.
    func stopAll() async {
        for d in items where d.status == .downloading { stop(d.id) }
        for task in running.values { await task.value }
        keep()
        dock.show(nil)
    }

    private static var file: URL { AppPaths.support.appending(path: "downloads.json") }

    func complain(_ error: any Error) {
        let alert = NSAlert()
        alert.messageText = tr("Downloads")
        alert.informativeText = error.localizedDescription
        if let window = PlayerModel.window { alert.beginSheetModal(for: window) } else { alert.runModal() }
    }
}

extension TitleRef {
    init(_ d: DownloadItem) {
        self.init(id: d.titleId, type: d.type, name: d.name, poster: d.poster, background: d.background, logo: d.logo, releaseInfo: d.releaseInfo, genres: d.genres)
    }
}

/// A bar over the Dock icon while something downloads.
@MainActor
final class DockProgress {
    private var shown: DownloadProgress?
    private var view: Bar?

    func show(_ p: DownloadProgress?) {
        guard p != shown, let app = NSApp else { return }
        shown = p
        if let p {
            let bar = view ?? Bar(frame: NSRect(origin: .zero, size: app.dockTile.size))
            view = bar
            bar.progress = p
            app.dockTile.contentView = bar
        } else {
            view = nil
            app.dockTile.contentView = nil
        }
        app.dockTile.display()
    }

    private final class Bar: NSView {
        var progress = DownloadProgress(paused: false, ratio: nil)
        override func draw(_ dirty: NSRect) {
            NSApp.applicationIconImage.draw(in: bounds)
            let track = NSRect(x: bounds.width * 0.12, y: bounds.height * 0.13, width: bounds.width * 0.76, height: bounds.height * 0.075)
            NSColor.black.withAlphaComponent(0.65).setFill()
            NSBezierPath(roundedRect: track.insetBy(dx: -1.5, dy: -1.5), xRadius: track.height, yRadius: track.height).fill()
            var full = track
            full.size.width = max(track.height, track.width * (progress.ratio ?? 0))
            NSColor.white.withAlphaComponent(progress.paused ? 0.5 : 1).setFill()
            NSBezierPath(roundedRect: full, xRadius: track.height / 2, yRadius: track.height / 2).fill()
        }
    }
}
