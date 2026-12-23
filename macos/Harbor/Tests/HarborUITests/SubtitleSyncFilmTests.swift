import Foundation
import HarborEngine
import HarborKit
import Testing
@testable import HarborUI

/// The sync over a real film, with the real helper and ffmpeg. HARBOR_SYNC_FILM names a folder with one
/// .mkv and subtitles beside it, the seconds each must move by in its name: "film.-2.70.srt", or with
/// the rate, "film.0.00x0.9590.srt".
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["HARBOR_SYNC_FILM"] != nil && Engine.isBuilt))
struct SubtitleSyncFilmTests {
    private static let folder = URL(filePath: ProcessInfo.processInfo.environment["HARBOR_SYNC_FILM"] ?? "/")

    @Test func aShiftedSubtitleIsMovedBack() async throws {
        let all = try FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)
        let film = try #require(all.first { $0.pathExtension == "mkv" })
        let home = FileManager.default.temporaryDirectory.appending(path: "harbor-sync-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        var c = Engine.Configuration(dataDirectory: home.appending(path: "data"), cacheDirectory: home.appending(path: "cache"), downloadDirectory: home.appending(path: "down"))
        c.isolated = true; c.torrentsEnabled = false
        try Engine.shared.start(c)
        let helper = SyncHelper(Engine.shared.subtitleSync)
        for sub in all.filter({ $0.pathExtension == "srt" }).sorted(by: { $0.path < $1.path }) {
            guard let m = sub.lastPathComponent.firstMatch(of: /\.(-?\d+\.\d+)(?:x(\d\.\d+))?\.srt$/), let offset = Double(m.1) else { continue }
            let ratio = m.2.flatMap { Double($0) } ?? 1
            let read = SubtitleFile.opened(try Data(contentsOf: sub), name: sub.path, codec: "subrip", lang: "en")
            var ask = SyncRequest(url: film.path, kind: .local, duration: 600, cues: read.cues)
            ask.audioMap = "0:a:0"; ask.audioLang = "en"; ask.subtitleLang = "en"; ask.languages = ["en"]; ask.format = read.format; ask.session = UUID().uuidString
            let o = await SyncRun.whole(ask, engine: helper, outside: nil, speechLang: "auto", pivot: false, tryHarder: true, mayApply: true)
            let lead = o.candidate?.lead
            // Judged in the middle of the film, where an offset and a rate can't make up for each other.
            let moved = lead.map { $0.offset + 300 * $0.ratio } ?? 300, wanted = offset + 300 * ratio
            #expect(abs(moved - wanted) < 0.35, "\(sub.lastPathComponent) moved by \(moved - 300), not \(wanted - 300)")
        }
        await Engine.shared.stop()
    }
}
