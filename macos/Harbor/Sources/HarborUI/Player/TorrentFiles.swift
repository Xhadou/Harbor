import HarborEngine
import HarborKit

extension SourceOpener {
    /// What a torrent holds. It is there afterwards, at rest until something of it is asked for.
    func files(of stream: AddonStream) async throws -> (hash: String, files: [TorrentSource.File]) {
        guard let t = TorrentSource(stream) else { throw OpenFailure.failed("not a torrent") }
        if let server = RemoteServer(settings: extras.app.settings) {
            if let files = try? await server.files(of: t, episode: nil, http: extras.app.outside) { return (t.infoHash, files) }
            guard TorrentRules(settings: extras.app.settings).local else { throw OpenFailure.failed(server.code(.unreachable)) }
        }
        let added = try await extras.torrents().add(magnet: t.magnet, trackers: t.trackers, file: nil)
        await chooseFiles(of: added.infoHash)
        return (added.infoHash, added.files.map { .init(index: $0.index, path: $0.path, length: $0.length) })
    }
}
