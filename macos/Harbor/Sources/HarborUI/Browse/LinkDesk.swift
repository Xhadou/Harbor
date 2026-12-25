import HarborKit
import Observation
import SwiftUI

/// A link pasted into the search box: what it is, and playing it (magnet-card.tsx, url-card.tsx).
@MainActor
@Observable
final class LinkDesk {
    enum Phase: Equatable { case idle, starting, picking([TorrentSource.File]), failed(String) }

    private(set) var link: PastedLink?
    private(set) var phase = Phase.idle
    private(set) var match: MagnetMatch?
    private(set) var episodeName: String?
    @ObservationIgnored let nav = CardNav()
    /// Weakly, as `SearchModel` has it: the field may outlast the session.
    @ObservationIgnored private weak var session: BrowseSession?
    @ObservationIgnored private var naming: Task<Void, Never>?
    @ObservationIgnored private var starting: Task<Void, Never>?
    /// The torrent that was asked for what it holds.
    @ObservationIgnored private var listed: String?
    static let row = "link"

    init(_ session: BrowseSession?) { self.session = session }

    private var app: AppModel? { session?.app }

    func take(_ new: PastedLink?) {
        guard new != link else { return }
        naming?.cancel()
        starting?.cancel()
        letGo()
        link = new; phase = .idle; match = nil; episodeName = nil
        guard case .magnet(let m?)? = new, let session else { return }
        naming = Task { [weak self, browsing = session.browsing] in
            guard (try? await Task.sleep(for: .milliseconds(150))) != nil, let hit = await browsing.title(of: m), !Task.isCancelled else { return }
            withAnimation(Motion.quick) { self?.match = hit }
            guard let s = hit.season, let e = hit.episode, let meta = try? await self?.app?.meta(TitleRef(hit.meta)), !Task.isCancelled,
                  let v = meta.videos.first(where: { $0.season == s && $0.episode == e }), let name = v.name, !name.isEmpty else { return }
            withAnimation(Motion.quick) { self?.episodeName = name }
        }
    }

    var lines: [CardNav.Line] {
        if case .picking(let files) = phase { return [.init(row: Self.row, items: files.map { String($0.index) }, columns: 1)] }
        return link == nil || link == .magnet(nil) ? [] : [.init(row: Self.row, items: ["play"])]
    }

    /// Back to the link from the list of its files. False: there is nothing to go back from.
    func stepBack() -> Bool {
        switch phase {
        case .picking, .starting: starting?.cancel(); letGo(); withAnimation(Motion.quick) { phase = .idle }; return true
        case .idle, .failed: return false
        }
    }

    // MARK: Playing

    func play() {
        switch link {
        case .video(let address)?: app?.start(PlaybackRequest(cloud: own(PastedLink.fileName(address) ?? tr("Direct stream")), url: address, addon: tr("Direct link"), file: PastedLink.fileName(address) ?? "", startMs: nil))
        case .magnet(let m?)?: play(m)
        default: break
        }
    }

    private func play(_ m: MagnetLink) {
        guard phase != .starting, let app else { return }
        let source = StreamParser.parse(m.stream(file: nil)), debrids = app.extras.debrids
        if let code = PickTrouble.code(source.stream, services: !debrids.desk.services.isEmpty, peers: debrids.torrents.enabled) { return fail(tr(PickTrouble.key(code))) }
        // A service is only told the torrent; it picks the file itself.
        guard debrids.torrents.enabled else { return start(m, nil) }
        app.asking(source) { [weak self] in self?.list(m) }
    }

    private func list(_ m: MagnetLink) {
        guard let app else { return }
        withAnimation(Motion.quick) { phase = .starting }
        starting?.cancel()
        starting = Task { [weak self, opener = app.extras.opener] in
            do {
                let (hash, files) = try await opener.files(of: m.stream(file: nil))
                guard let self, !Task.isCancelled else { return await opener.finished(hash) }
                listed = hash
                let videos = TorrentSource.videos(files)
                switch videos.count {
                case 0: letGo(); fail(tr("No playable video file was found in this torrent."))
                case 1: start(m, videos[0])
                default: withAnimation(Motion.quick) { self.phase = .picking(videos) }; nav.set(nil)
                }
            } catch {
                guard let self, !Task.isCancelled else { return }
                fail(Self.words(error))
            }
        }
    }

    func play(_ file: TorrentSource.File) { if case .magnet(let m?)? = link { start(m, file) } }

    private func start(_ m: MagnetLink, _ file: TorrentSource.File?) {
        guard let app else { return }
        let stream = StreamParser.parse(m.stream(file: file))
        if let listed, app.extras.debrids.torrents.enabled { self.listed = nil; watch(listed) }
        withAnimation(Motion.quick) { phase = match == nil ? .idle : .starting }
        guard let match else {
            app.start(PlaybackRequest(title: own(m.shown), meta: nil, videoId: "", source: stream, startMs: nil))
            return
        }
        let title = TitleRef(match.meta)
        // The file's own name knows better which episode it is than the name of the whole.
        let read = file.map { MagnetLink.episode(ofFile: $0.path) }
        let season = read?.season ?? match.season, episode = read?.episode ?? match.episode
        starting = Task { [weak self, app] in
            let meta = try? await app.meta(title)
            guard let self, !Task.isCancelled else { return }
            withAnimation(Motion.quick) { self.phase = .idle }
            let video = title.isMovie ? title.id : meta?.videos.first { $0.season == season && $0.episode == episode }?.id ?? season.flatMap { s in episode.map { "\(title.id):\(s):\($0)" } } ?? title.id
            app.start(PlaybackRequest(title: title, meta: meta, videoId: video, source: stream, startMs: app.resumeMs(title, videoId: video)))
        }
    }

    /// Something nobody knows the title of.
    private func own(_ name: String) -> TitleRef { TitleRef(id: link?.ownId ?? "", type: "movie", name: name) }

    private func fail(_ words: String) { withAnimation(Motion.quick) { phase = .failed(words) } }

    private static func words(_ e: Error) -> String {
        if (e as? OpenFailure)?.code == "engine-not-ready" { return tr("The streaming engine is still starting up. Give it a moment and press Play again.") }
        let said = String(describing: e).lowercased()
        return ["peer", "timed out", "timeout"].contains(where: said.contains)
            ? tr("Could not find any peers for this torrent yet. It may be dead or very low on seeders.") : tr("Could not start this torrent.")
    }

    private func letGo() {
        guard let hash = listed else { return }
        listed = nil
        guard let app else { return }
        Task { [opener = app.extras.opener] in await opener.finished(hash) }
    }

    /// The player takes the torrent over, and lets go of it itself. Where a service plays it instead,
    /// nobody does: it goes once the film is closed.
    private func watch(_ hash: String) {
        guard let app else { return }
        Task { [weak app, opener = app.extras.opener] in
            repeat {
                try? await Task.sleep(for: .milliseconds(700))
                if opener.holds(hash) { return }
            } while app?.playback != nil
            await opener.finished(hash)
        }
    }
}

extension MagnetLink {
    /// "Dune · 2021 · 1080p"
    var shown: String {
        guard let r = reading else { return plainName ?? tr("Magnet stream") }
        let at = r.season.flatMap { s in r.episode.map { tr("S{season} · E{episode}", ["season": s, "episode": $0]) } } ?? r.year.map(String.init)
        return [r.title, at, r.resolution].compactMap { $0 }.joined(separator: " · ")
    }
}
