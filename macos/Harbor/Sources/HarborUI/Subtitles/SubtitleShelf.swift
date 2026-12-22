import CryptoKit
import Foundation
import HarborKit
import HarborPlayer
import Observation

/// The subtitles of the film from outside it, for a player's menu: listed as each source answers, fetched
/// only when one is picked.
@MainActor
@Observable
final class SubtitleShelf {
    private(set) var found: [OnlineSubtitle] = []
    private(set) var searching = false
    /// Being fetched now, by address.
    private(set) var fetching: String?
    @ObservationIgnored private var files: [String: String] = [:]
    @ObservationIgnored private var film: String?
    @ObservationIgnored private var work: Task<Void, Never>?

    func begin(_ f: SyncFilm, app: AppModel) {
        guard film != f.key else { return }
        film = f.key
        work?.cancel()
        found = []; files = [:]; searching = true
        let all = app.onlineSubtitles.run(app.subtitleQuery(f, langs: app.subtitleLangs), addons: app.subtitleAddons, film: ReleaseTags(f.release))
        work = Task {
            for await some in all { found = some }
            if !Task.isCancelled { searching = false }
        }
    }

    /// Our own file and not mpv's download: that would send the film's headers along, which can hold a sign-in.
    func file(_ s: OnlineSubtitle, app: AppModel) async -> String? {
        if let have = files[s.found.url] { return have }
        fetching = s.found.url
        defer { if fetching == s.found.url { fetching = nil } }
        let hints = SubtitleHints(lang: s.found.lang, release: s.found.release)
        guard let ready = try? await app.subtitleDownload.fetch(s.found.url, hints, trusted: s.localTrusted == true) else { return nil }
        let folder = AppPaths.caches.appending(path: "subtitles", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = SHA256.hash(data: Data(s.found.url.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
        let file = folder.appending(path: "\(name).\(ready.format.rawValue)").path(percentEncoded: false)
        guard (try? ready.text.write(toFile: file, atomically: true, encoding: .utf8)) != nil else { return nil }
        files[s.found.url] = file
        return file
    }

    func close() { work?.cancel() }
}
