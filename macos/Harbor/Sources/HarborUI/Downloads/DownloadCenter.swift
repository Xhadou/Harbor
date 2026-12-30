import Foundation
import HarborEngine
import HarborKit
import SwiftUI

/// Every download of this device, running and finished (downloads-store.ts). What the app it runs in does its
/// own way, the fetching itself above all, is its `DownloadHost`'s. The sources' headers stay in memory.
@MainActor
@Observable
final class DownloadCenter {
    /// Everybody's, newest first.
    private(set) var all: [DownloadItem] = []
    /// Those the profile that is on may see: a Mac's list is one for all profiles, as in the released app.
    var items: [DownloadItem] { host.isShared ? all : all.filter { $0.owner != nil && $0.owner == host.owner } }
    /// Bytes a second, by download.
    private(set) var speeds: [String: Double] = [:]
    /// Being deleted: its buttons rest.
    private(set) var removing: Set<String> = []

    @ObservationIgnored private unowned let extras: Extras
    @ObservationIgnored private var running: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var headers: [String: [String: String]] = [:]
    @ObservationIgnored private var torrents: [String: OpenTorrent] = [:]
    /// How much of each that runs is in the usage book.
    @ObservationIgnored private var counted: [String: Int64] = [:]
    @ObservationIgnored private var keeping: Task<Void, Never>?
    /// The film that was asked for last, on its way to the player.
    @ObservationIgnored private(set) var opening: Task<Void, Never>?
    @ObservationIgnored let host: DownloadHost
    /// The app is quitting, or nobody is signed in: nothing may begin.
    @ObservationIgnored var resting = false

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

    init(extras: Extras, host: DownloadHost? = nil) {
        self.extras = extras
        self.host = host ?? DownloadHost(extras: extras)
        all = self.host.kept().sorted { $0.startedAt > $1.startedAt }
    }

    var activeCount: Int { items.count(where: \.active) }
    var desk: HomeDesk { extras.app.desk }
    var settings: DownloadSettings { DownloadSettings(settings: extras.app.settings) }
    var folder: URL { host.folder }

    subscript(id: String) -> DownloadItem? { all.first { $0.id == id } }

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
        guard from.url != nil || from.infoHash != nil, host.isShared || host.owner != nil else { return nil }
        if let same = items.first(where: { $0.active && $0.videoId == videoId && $0.source.key == from.key }) { return same.id }
        let label = said ?? SourceDescription.facts(source).quality
        let numbers = video.map { ($0.season, $0.episode) } ?? (title.isMovie ? nil : seasonEpisode(title.id, videoId).map { ($0.season, $0.episode) })
        var dir = folder
        if host.folderPerTitle { dir.append(path: DownloadName.clean(title.name).isEmpty ? "download" : DownloadName.clean(title.name), directoryHint: .isDirectory) }
        let name = DownloadName.file(title: title.name, releaseInfo: title.releaseInfo, season: numbers?.0, episode: numbers?.1, label: label, ext: DownloadName.ext(of: from))
        let file = place ?? DownloadName.free(dir.appending(path: name)) { f in
            // The part of one that isn't known any more is another download's, not the beginning of this one.
            all.contains { $0.path == f.path } || [f.path, f.path + ".part"].contains { FileManager.default.fileExists(atPath: $0) }
        }
        var d = DownloadItem(id: UUID().uuidString, titleId: title.id, type: title.type, name: title.name, videoId: videoId, source: from, path: file.path, startedAt: nowMs())
        d.poster = title.poster; d.background = title.backdrop; d.logo = title.logoArt; d.releaseInfo = title.releaseInfo; d.genres = title.genres
        d.season = numbers?.0; d.episode = numbers?.1
        d.episodeName = video?.label; d.thumbnail = video?.thumbnail
        d.label = label
        d.release = ReleaseMark(source)
        d.owner = host.owner
        d.savedBy = extras.app.active?.syncId
        if from.needsHeaders { headers[d.id] = StreamSetup.headers(of: source.stream) }
        all.insert(d, at: 0)
        keep()
        begin(d.id)
        return d.id
    }

    func isRunning(_ id: String) -> Bool { running[id] != nil }

    /// What was asked for still stands: nobody stopped it meanwhile, and nobody else is in.
    private func goes(_ id: String) -> Bool {
        guard wanted(id), let d = self[id] else { return false }
        return host.isShared || d.owner != nil && d.owner == host.owner
    }
    private func wanted(_ id: String) -> Bool { !resting && self[id]?.status == .downloading }

    func begin(_ id: String) {
        guard running[id] == nil, !resting else { return }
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
        guard let d = self[id], let fetcher = host.fetcher else { return change(id) { $0.status = .error; $0.error = tr("Download is unavailable.") } }
        do {
            try? FileManager.default.createDirectory(at: d.file.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let going = await fetcher.resume(id, d.file, if: { [weak self] in self?.wanted(id) == true }) { return try await follow(id, going) }
            guard goes(id), try await host.mayAsk(d), goes(id) else { return }
            // Its headers were in memory only.
            if host.renews, d.source.needsHeaders, headers[id] == nil { throw AddressGone(status: 0) }
            try await fetch(id, d, by: fetcher)
        } catch let gone as AddressGone {
            // It was given for a while only.
            do {
                guard host.renews else { throw gone }
                guard goes(id), try await host.mayAsk(d), goes(id) else { return }
                let found = try await host.renewed(d)
                guard goes(id) else { return }
                guard let now = found else { throw gone }
                change(id) { $0.source = now.source }
                headers[id] = now.headers
                guard let d = self[id], let fetcher = host.fetcher else { return }
                try await fetch(id, d, by: fetcher)
            } catch { failed(id, error) }
        } catch { failed(id, error) }
    }

    private func fetch(_ id: String, _ d: DownloadItem, by fetcher: any FetchesFiles) async throws {
        let from: (link: String, headers: [String: String])
        // Whoever came in meanwhile has other services: what those say is no word on this one.
        do { from = try await address(id, d) } catch { if goes(id) { throw error }; return }
        guard goes(id) else { return }
        // A torrent's bytes are the engine's to tell.
        if let t = torrents[id] { extras.usage.saves(t.infoHash, for: d) }
        let home = torrents[id] != nil || !extras.usage.meter.takes(URL(string: from.link))
        change(id) { $0.atHome = home }
        try await follow(id, fetcher.start(.init(id: id, url: from.link, destination: d.file, headers: from.headers)))
    }

    private func address(_ id: String, _ d: DownloadItem) async throws -> (link: String, headers: [String: String]) {
        let asked = headers[id] ?? [:]
        if let address = d.source.url, ServerCopy.isAddress(address) {
            let file = try await extras.app.servers.file(at: address)
            return (file.url, file.headers)
        }
        if TorrentSource(d.source.stream) != nil, let held = try await extras.debrids.link(d) { return (held, asked) }
        if TorrentSource(d.source.stream) != nil {
            let numbers = d.season.flatMap { s in d.episode.map { EpisodeHint(season: s, episode: $0) } }
            let (torrent, url) = try await extras.opener.download(d.source.stream, episode: numbers)
            if let torrent {
                torrents[id] = torrent
                await extras.opener.chooseFiles(of: torrent.infoHash)
            }
            return (url, asked)
        }
        guard let url = d.source.url else { throw Trouble.noSource }
        return (url, asked)
    }

    private func follow(_ id: String, _ steps: AsyncThrowingStream<Downloads.Progress, any Error>) async throws {
        var mark = (bytes: self[id]?.received ?? 0, at: ContinuousClock.now)
        var shown = ContinuousClock.now - .seconds(1)
        for try await step in steps {
            switch step {
            case .started(let resumed, let total):
                // Less than there was: it is fetched from its beginning again. More: that came while nobody looked.
                counted[id] = min(resumed, counted[id] ?? self[id]?.received ?? 0)
                count(id, upTo: resumed)
                mark = (resumed, .now)
                change(id) { $0.received = resumed; $0.total = total ?? $0.total }
            case .received(let got, let total):
                count(id, upTo: got)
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
                count(id, upTo: got)
                counted[id] = nil
                change(id) { $0.status = .done; $0.received = got; $0.total = got; $0.error = nil }
                headers[id] = nil
            case .cancelled(let got):
                count(id, upTo: got)
                change(id) { $0.received = got; if $0.status == .downloading { $0.status = host.stopped } }
            case .failed: break
            }
        }
    }

    private func count(_ id: String, upTo got: Int64) {
        guard let d = self[id] else { return }
        let had = counted[id] ?? d.received
        guard got > had else { return }
        counted[id] = got
        if d.atHome != true { extras.usage.meter.add(.download, received: got - had, mobile: host.fetcher?.cameOverMobile(id), for: extras.usage.label(d).use) }
    }

    /// The list says what the usage book has counted before that is written: read again after a sudden end, neither
    /// counts it once more.
    func keepCounted() {
        for (id, got) in counted where self[id]?.status == .downloading { change(id, soon: true) { $0.received = got } }
        if keeping != nil { keep() }
    }

    private func failed(_ id: String, _ error: any Error) {
        guard self[id]?.status == .downloading else { return }
        let why = host.words(error)
        log.warning("download failed: \(why, privacy: .public)")
        change(id) { $0.status = .error; $0.error = tr(why) }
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
        let headed = host.renews || !d.source.needsHeaders || headers[d.id] != nil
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

    @discardableResult func goOn(_ id: String, if allowed: @escaping (Can) -> Bool) -> Task<Void, Never> {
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

    func stop(_ id: String) {
        guard running[id] != nil else { return }
        host.running?.stop(id)
    }

    /// The file, what is there of it, and its line in the list.
    func delete(_ id: String) async throws {
        guard let d = self[id], !removing.contains(id) else { return }
        removing.insert(id)
        defer { removing.remove(id) }
        if d.active { change(id) { $0.status = .canceled }; stop(id) }
        await running[id]?.value
        await letGo(id)
        let others = all.filter { $0.id != id }.flatMap { [$0.file, URL(filePath: $0.partPath)] }
        if let fetcher = host.fetcher {
            for file in [d.file, URL(filePath: d.partPath)] {
                let info = try await fetcher.info(file)
                guard info.exists else { continue }
                guard info.isFile else { throw Trouble.folder }
                let playing = extras.app.playback.flatMap { $0.isRemote ? nil : URL(filePath: $0.url) }
                guard playing?.path != file.path, !others.contains(where: { $0.path == file.path }) else { throw Trouble.shared }
                try await fetcher.delete(file, playing: playing, inUse: others, expected: info)
            }
        }
        headers[id] = nil; counted[id] = nil
        withAnimation(Motion.pick(Motion.quick, reduce: extras.app.reduceMotion)) { all.removeAll { $0.id == id } }
        keep()
    }

    /// What these profiles saved goes with them; a Mac's downloads are nobody's in particular.
    func forget(_ owners: Set<String>) async {
        for d in all where d.owner.map(owners.contains) == true { try? await delete(d.id) }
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

    // MARK: Playing

    /// Plays the saved file, online or not.
    func play(_ d: DownloadItem, fromStart: Bool = false) {
        guard FileManager.default.fileExists(atPath: d.path) else { return complain(Trouble.missing) }
        let app = extras.app, who = app.active?.syncId
        opening = Task {
            let request = await request(d, fromStart: fromStart)
            // Somebody else may be at it by now.
            guard app.isStillIn(who) else { return }
            app.start(request)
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

    /// Those that couldn't be read when the app started.
    func take(_ late: [DownloadItem]) {
        all = (all + late.filter { self[$0.id] == nil }).sorted { $0.startedAt > $1.startedAt }
        keep()
    }

    func change(_ id: String, soon: Bool = false, _ edit: (inout DownloadItem) -> Void) {
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        var d = all[i]
        edit(&d)
        guard d != all[i] else { return }
        let moved = d.status != all[i].status
        if moved { withAnimation(Motion.pick(Motion.quick, reduce: extras.app.reduceMotion)) { all[i] = d } } else { all[i] = d }
        host.show(DownloadProgress.of(all))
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
        host.keep(all)
    }

    /// Before quitting: what is there of each is kept for the next time.
    func stopAll() async {
        resting = true
        for d in all where d.status == .downloading { stop(d.id) }
        for task in running.values { await task.value }
        keep()
        host.show(nil)
    }
}
