import Foundation
import HarborEngine
import HarborKit
import Observation

/// What goes on around playback and outlives one film. Everything here starts when it is first
/// needed: a launch that plays nothing pays for none of it.
@MainActor
@Observable
final class Extras {
    @ObservationIgnored unowned let app: AppModel
    @ObservationIgnored private(set) lazy var opener = SourceOpener(extras: self)
    /// The list of downloads is read when something first asks about it.
    @ObservationIgnored private(set) lazy var downloads = DownloadCenter(extras: self)
    @ObservationIgnored private(set) lazy var trailers = TrailerDesk(app: app)
    @ObservationIgnored private(set) lazy var party = Party(app: app)
    @ObservationIgnored private var torrentsOn: Bool?

    init(app: AppModel) { self.app = app }

    /// The Rust helpers, started on first use; nil in a build without them.
    func engine() -> Engine? {
        let engine = Engine.shared
        if engine.isRunning { return engine }
        guard Engine.isBuilt else { return nil }
        let rules = TorrentRules(settings: app.settings)
        var c = Engine.Configuration(
            dataDirectory: AppPaths.support.appending(path: "engine"),
            cacheDirectory: AppPaths.caches.appending(path: "engine"),
            downloadDirectory: AppPaths.downloads)
        c.torrentsEnabled = rules.enabled
        c.deferTorrents = true
        // Test runs stay on this Mac: no tracker, DHT, port mapping or fetch of the engine's own.
        c.isolated = app.environment["HARBOR_DEV_ISOLATED"] != nil
        do {
            try engine.start(c)
            torrentsOn = rules.enabled
            log.info("engine started")
            return engine
        } catch {
            log.error("engine did not start: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// The torrent engine set as the profile's settings have it now.
    func torrents() async throws -> TorrentEngine {
        guard let engine = engine() else { throw EngineError.notBuilt }
        if torrentsOn != true {
            _ = try await engine.torrents.setEnabled(true)
            torrentsOn = true
        }
        let options = TorrentStore(settings: app.settings)
        _ = try? await engine.torrents.setOptions(.init(directory: options.folder, retentionHours: options.hours, maxGigabytes: options.gigabytes))
        return engine.torrents
    }

    /// A download still fetches from this torrent.
    func keepsTorrent(_ infoHash: String) -> Bool { downloads.keeps(infoHash) }

    /// Before the app quits: nothing the engine started may outlive it.
    func stop() async {
        guard Engine.shared.isRunning else { return }
        await downloads.stopAll()
        try? await Engine.shared.casting.stop()
        await opener.releaseAll()
        await Engine.shared.stop()
    }
}

extension AppPaths {
    static var support: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(bundleId, isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    /// Where downloads go unless the profile's settings name a folder.
    static var downloads: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0].appendingPathComponent("Harbor", isDirectory: true)
    }
}
