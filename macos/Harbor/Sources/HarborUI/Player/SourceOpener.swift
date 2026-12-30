import Foundation
import HarborEngine
import HarborKit

/// A source ready for mpv.
struct OpenedSource: Sendable {
    var url: String
    var headers: [String: String] = [:]
    var live = false
    var highBitrate = false
    var networkOnly = false
    var torrent: OpenTorrent?
    var proxy: StreamProxy.Session?

    var opening: StreamOpening { StreamOpening(url: url, headers: headers, live: live, highBitrate: highBitrate, networkOnly: networkOnly) }
}

struct OpenTorrent: Hashable, Sendable {
    var infoHash: String
    var file: Int
}

enum OpenFailure: Error, Equatable {
    /// No file of the torrent is surely the episode asked for.
    case wrongEpisode
    case failed(String)

    /// What `PickTrouble` has words for.
    var code: String {
        switch self {
        case .wrongEpisode: "episode-unconfirmed"
        case .failed(let c): c
        }
    }
}

/// Makes of a picked source what mpv can open (streams/resolve.ts): a link as it is, or where its
/// addon redirects to; a torrent from the engine's server; a YouTube video's own address; and the
/// proxy or ffmpeg where the plain link did not start.
@MainActor
final class SourceOpener {
    unowned let extras: Extras
    private var leaving: [String: Task<Void, Never>] = [:]
    private var held: Set<String> = []
    /// The player has this torrent, and lets go of it itself.
    func holds(_ hash: String) -> Bool { held.contains(hash) }
    var holdsAny: Bool { !held.isEmpty }
    /// The file the player reads, by torrent.
    private var playing: [String: Int] = [:]
    /// Watched to the end while "Delete after I finish watching" is on: their pieces go with them.
    private var seen: Set<String> = []
    /// Their pieces go once nothing plays from them: an episode that was finished takes its torrent
    /// along even where the next one still came from it (preservePendingDelete in local-engine.ts).
    private var going: Set<String> = []
    /// Read whole while they play, as the settings ask.
    private var whole: [String: WholeFile] = [:]

    init(extras: Extras) { self.extras = extras }

    /// The answer where nothing has to be asked first, so an ordinary link starts at once.
    func immediate(_ r: PlaybackRequest, attempt: SourceAttempt) -> OpenedSource? {
        if let home = r.home { return OpenedSource(url: home.playback.url, headers: home.playback.headers) }
        guard attempt == .first || attempt == .again else { return nil }
        guard let source = r.source else { return OpenedSource(url: r.url) }
        guard let url = source.stream.url, !url.isEmpty else { return nil }
        let headers = StreamSetup.headers(of: source.stream)
        if attempt == .first, StreamSetup.isRedirectCandidate(url, headers: headers) { return nil }
        return OpenedSource(url: url, headers: headers, live: r.isLive, highBitrate: StreamSetup.isHighBitrate(source), networkOnly: r.fromPlaylist)
    }

    /// `peers` is told when a torrent is fetched from other viewers, and when it no longer is.
    func open(_ r: PlaybackRequest, attempt: SourceAttempt, peers: @MainActor (Bool) -> Void = { _ in }) async throws -> OpenedSource {
        if let now = immediate(r, attempt: attempt) { return now }
        guard let source = r.source else { return OpenedSource(url: r.url) }
        let stream = source.stream
        let high = StreamSetup.isHighBitrate(source)
        if let url = stream.url, !url.isEmpty {
            let headers = StreamSetup.headers(of: stream)
            var out = OpenedSource(url: url, headers: headers, live: r.isLive, highBitrate: high, networkOnly: r.fromPlaylist)
            guard let engine = extras.engine() else { return out }
            if attempt == .first {
                if let direct = try? await engine.proxy.resolveRedirect(url) { out.url = direct }
                return out
            }
            var ask = StreamProxy.Source(url, headers: headers)
            ask.transcode = attempt == .repacked
            let session = try await proxied(ask, by: engine)
            return OpenedSource(url: session.url, live: r.isLive, highBitrate: high, proxy: session)
        }
        if let torrent = TorrentSource(stream) { return try await open(torrent, source, for: r, attempt: attempt, highBitrate: high, peers: peers) }
        if let id = stream.ytId, let engine = extras.engine() {
            let live: Trailers.Live
            do { live = try await engine.trailers.resolve(id, quality: .p1080) } catch is CancellationError { throw CancellationError() } catch { throw OpenFailure.failed("youtube-only") }
            if live.audioURL == nil && !live.transcode { return OpenedSource(url: live.url, headers: live.headers) }
            var ask = StreamProxy.Source(live.url, headers: live.headers, audioURL: live.audioURL)
            ask.transcode = live.transcode
            let session = try await proxied(ask, by: engine)
            return OpenedSource(url: session.url, proxy: session)
        }
        throw OpenFailure.failed(PickTrouble.code(stream, services: true, peers: true) ?? "no-source")
    }

    private func proxied(_ ask: StreamProxy.Source, by engine: Engine) async throws -> StreamProxy.Session {
        do { return try await engine.proxy.open(ask) } catch is CancellationError { throw CancellationError() } catch { throw OpenFailure.failed("stream-proxy-start-failed") }
    }

    // MARK: Torrents

    /// The rest of the film too, on to its end and while it is paused (torrentFullDownload).
    func readWhole(_ s: OpenedSource) {
        guard let t = s.torrent, whole[t.infoHash] == nil, extras.app.flag("torrentFullDownload"), let url = URL(string: s.url) else { return }
        whole[t.infoHash] = WholeFile(url)
    }

    func stopReadingWhole() { whole.values.forEach { $0.stop() }; whole = [:] }

    /// How far the film is. One gone back in after its end counts as unfinished again.
    func reached(_ t: OpenTorrent, end: Bool) { if end { seen.insert(t.infoHash) } else { seen.remove(t.infoHash) } }

    private func purges(_ hash: String) -> Bool {
        TorrentStore(settings: extras.app.settings).hours == 0 || seen.contains(hash) && extras.app.flag("deleteWatchedDownloads")
    }

    func open(_ t: TorrentSource, for r: PlaybackRequest, highBitrate: Bool) async throws -> OpenedSource {
        let hint = r.numbers.map { EpisodeHint(season: $0.season, episode: $0.episode) }
        var away: OpenFailure?
        switch try await remotely(t, episode: hint, name: r.source?.stream.hintedFilename) {
        case .link(let url): return OpenedSource(url: url, highBitrate: highBitrate)
        case .here(let why): away = why
        }
        do { return try await locally(t, hint, highBitrate: highBitrate) } catch let e as OpenFailure where e != .wrongEpisode { throw away ?? e }
    }

    private enum Elsewhere { case link(String), here(OpenFailure?) }

    /// From the server on another machine, where there is one; with why it couldn't, where this Mac may do it instead.
    private func remotely(_ t: TorrentSource, episode: EpisodeHint?, name: String?) async throws -> Elsewhere {
        let settings = extras.app.settings
        guard let server = RemoteServer(settings: settings) else { return .here(nil) }
        do { return .link(try await server.open(t, episode: episode, name: name, http: extras.app.outside)) } catch let e as RemoteServer.Trouble {
            // The files are the torrent's own: here there would be no surer one.
            guard e != .wrongEpisode else { throw OpenFailure.wrongEpisode }
            let why = OpenFailure.failed(server.code(e))
            guard TorrentRules(settings: settings).local else { throw why }
            return .here(e == .unreachable ? why : nil)
        }
    }

    private func locally(_ t: TorrentSource, _ hint: EpisodeHint?, highBitrate: Bool) async throws -> OpenedSource {
        leaving.removeValue(forKey: t.infoHash)?.cancel()
        let engine: TorrentEngine
        do { engine = try await extras.torrents() } catch is CancellationError { throw CancellationError() } catch let e as OpenFailure { throw e } catch { throw OpenFailure.failed("engine-not-ready") }
        let added = try await engine.add(magnet: t.magnet, trackers: t.trackers, file: t.fileIdx)
        held.insert(added.infoHash)
        let files = added.files.map { TorrentSource.File(index: $0.index, path: $0.path, length: $0.length) }
        guard let file = t.pick(files, episode: hint) else {
            release(OpenTorrent(infoHash: added.infoHash, file: -1))
            throw OpenFailure.wrongEpisode
        }
        try Task.checkCancellation()
        playing[added.infoHash] = file
        await chooseFiles(of: added.infoHash)
        return OpenedSource(url: added.streamURL(for: file), live: false, highBitrate: highBitrate,
                            torrent: OpenTorrent(infoHash: added.infoHash, file: file))
    }

    /// A torrent's file for a download, which the player may be reading from as well.
    func download(_ stream: AddonStream, episode: EpisodeHint?) async throws -> (OpenTorrent?, String) {
        guard let t = TorrentSource(stream) else { throw OpenFailure.failed("not a torrent") }
        if case .link(let url) = try await remotely(t, episode: episode, name: stream.hintedFilename) { return (nil, url) }
        let engine = try await extras.torrents()
        let added = try await engine.add(magnet: t.magnet, trackers: t.trackers, file: t.fileIdx)
        let files = added.files.map { TorrentSource.File(index: $0.index, path: $0.path, length: $0.length) }
        guard let file = t.pick(files, episode: episode) else {
            await finished(added.infoHash)
            throw OpenFailure.wrongEpisode
        }
        return (OpenTorrent(infoHash: added.infoHash, file: file), added.streamURL(for: file))
    }

    /// Fetches exactly what is played and what is downloaded; with neither, the torrent rests.
    func chooseFiles(of infoHash: String) async {
        guard Engine.shared.isRunning else { return }
        let torrents = Engine.shared.torrents, down = extras.downloads.files(of: infoHash)
        if down.isEmpty, let file = playing[infoHash] { try? await torrents.select(file: file, of: infoHash); return }
        try? await torrents.select(files: Array(Set(down + [playing[infoHash]].compactMap(\.self))).sorted(), of: infoHash)
    }

    /// A download let go of its torrent: its pieces go too, unless something else reads them.
    func finished(_ infoHash: String) async {
        guard Engine.shared.isRunning else { return }
        guard !held.contains(infoHash), !extras.keepsTorrent(infoHash) else { return await chooseFiles(of: infoHash) }
        try? await Engine.shared.torrents.remove(infoHash, deleteFiles: true)
    }

    func stats(_ t: OpenTorrent) async -> TorrentEngine.Stats? {
        guard Engine.shared.isRunning else { return nil }
        return try? await Engine.shared.torrents.stats(of: t.infoHash, file: t.file)
    }

    /// Lets go of what opening the source started. A torrent goes a moment later, unless the next
    /// episode comes from it too; its pieces stay for as long as the settings say.
    func release(_ s: OpenedSource) {
        if let p = s.proxy { Task { try? await Engine.shared.proxy.close(p) } }
        if let t = s.torrent { release(t) }
    }

    func release(_ t: OpenTorrent) {
        leaving[t.infoHash]?.cancel()
        whole.removeValue(forKey: t.infoHash)?.stop()
        if purges(t.infoHash) { going.insert(t.infoHash) }
        leaving[t.infoHash] = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled, let self else { return }
            leaving[t.infoHash] = nil
            held.remove(t.infoHash)
            playing[t.infoHash] = nil
            seen.remove(t.infoHash)
            let purge = going.remove(t.infoHash) != nil
            guard Engine.shared.isRunning else { return }
            // Left to fetch the rest; the Downloads tab lists it, and it goes when Harbor quits.
            if !purge, extras.app.flag("keepStreamDownloadsInBackground") { return }
            // A download goes on with its own files only.
            if extras.keepsTorrent(t.infoHash) { return await chooseFiles(of: t.infoHash) }
            try? await Engine.shared.torrents.remove(t.infoHash, deleteFiles: purge)
        }
    }

    func releaseAll() async {
        for task in leaving.values { task.cancel() }
        leaving = [:]
        stopReadingWhole()
        for hash in held where !extras.keepsTorrent(hash) { try? await Engine.shared.torrents.remove(hash, deleteFiles: purges(hash) || going.contains(hash)) }
        held = []
    }
}
