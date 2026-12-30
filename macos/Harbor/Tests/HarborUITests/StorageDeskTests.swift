import Foundation
import HarborEngine
@testable import HarborKit
@testable import HarborUI
import Testing

/// Stands in for the engine: what it brings is what a test says, and it deletes only what lies in the tests' folder.
@MainActor
final class StandFetcher: FetchesFiles {
    var asked: [Downloads.Request] = [], steps: [AsyncThrowingStream<Downloads.Progress, any Error>.Continuation] = []

    func start(_ r: Downloads.Request) -> AsyncThrowingStream<Downloads.Progress, any Error> {
        asked.append(r)
        let (stream, step) = AsyncThrowingStream<Downloads.Progress, any Error>.makeStream()
        steps.append(step)
        return stream
    }
    func resume(_ id: String, _ file: URL, if wanted: @escaping @MainActor () -> Bool) async -> AsyncThrowingStream<Downloads.Progress, any Error>? { nil }
    func stop(_ id: String) { steps.last?.finish() }
    func info(_ file: URL) async throws -> Downloads.FileInfo {
        let there = FileManager.default.fileExists(atPath: file.path)
        return .init(exists: there, isFile: there, canonicalPath: file.path)
    }
    func delete(_ file: URL, playing: URL?, inUse: [URL], expected: Downloads.FileInfo?) async throws {
        guard let folder = AppPaths.testFolder, file.path.hasPrefix(folder.path) else { throw CocoaError(.fileWriteNoPermission) }
        try FileManager.default.removeItem(at: file)
    }
}

extension Households {
    /// What takes room, what goes of it, and above all what stays.
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(3)))
    struct StorageDeskTests {
        private let house = Household()

        private func harbor(on p: Profile) async throws -> (AppModel, StorageDesk, Loopback) {
            try? FileManager.default.removeItem(at: AppPaths.support.appending(path: "downloads.json"))
            let web = try await house.serve(), app = try await house.app(web, on: p)
            app.extras.downloads.host.stand = StandFetcher()
            // Only when a test says so.
            app.extras.storage.leave()
            return (app, app.extras.storage, web)
        }

        private func saved(_ id: String, _ bytes: Int, by who: String?, episode: Int? = nil) throws -> DownloadItem {
            let folder = try #require(AppPaths.testFolder).appending(path: "films", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appending(path: "\(id)-\(UUID().uuidString).mkv")
            try Data(count: bytes).write(to: file)
            var s = AddonStream(addonId: "a", addonName: "Ember"); s.url = "https://example.com/\(id).mkv"
            let show = episode != nil
            var d = DownloadItem(id: UUID().uuidString, titleId: id, type: show ? "series" : "movie", name: id, videoId: episode.map { "\(id):1:\($0)" } ?? id, source: DownloadSource(s), path: file.path, startedAt: 1)
            d.status = .done; d.received = Int64(bytes); d.total = Int64(bytes); d.savedBy = who
            if let episode { d.season = 1; d.episode = episode }
            return d
        }

        private func film(_ id: String) -> Meta { Meta(id: id, type: "movie", name: id) }
        private func there(_ d: DownloadItem) -> Bool { FileManager.default.fileExists(atPath: d.path) }

        @Test func onlyWhatThisProfileSavedAndWatchedGoesByItself() async throws {
            let me = house.me, (app, desk, web) = try await harbor(on: me), center = app.extras.downloads
            defer { _ = web }
            let mine = try saved("tt101", 100_000, by: me.syncId), unseen = try saved("tt102", 100_000, by: me.syncId)
            let theirs = try saved("tt103", 100_000, by: house.other.syncId), old = try saved("tt104", 100_000, by: nil), plays = try saved("tt105", 100_000, by: me.syncId)
            center.take([mine, unseen, theirs, old, plays])
            await desk.look()
            for id in ["tt101", "tt103", "tt104", "tt105"] { #expect(await app.setWatched(film(id), video: nil, on: true)) }
            app.playback = PlaybackRequest(download: plays, meta: nil, startMs: nil)
            await desk.look()
            #expect(center[mine.id]?.watchedAt != nil && center[theirs.id]?.watchedAt == nil && center[old.id]?.watchedAt == nil && center[unseen.id]?.watchedAt == nil)
            #expect(desk.titles.first { $0.id == "tt103" }?.watched == 1 && desk.titles.first { $0.id == "tt102" }?.watched == 0)

            // Nothing goes before the very amount was agreed to.
            let now = desk.goesNow(under: .now)
            #expect(now == .init(count: 1, bytes: 100_000))
            #expect(!desk.setDeletesWatched(.now) && !desk.setDeletesWatched(.now, agreedTo: .init(count: 2, bytes: 200_000)) && desk.deletesWatched == .never)
            await desk.sweep()
            #expect(there(mine))
            #expect(desk.setDeletesWatched(.now, agreedTo: now) && desk.deletesWatched == .now)
            try await house.until { center[mine.id] == nil }
            await desk.sweep()
            #expect(!there(mine) && [unseen, theirs, old, plays].allSatisfy(there))
            #expect(Set(center.all.map(\.id)) == Set([unseen, theirs, old, plays].map(\.id)))

            // Out of the player, that one is due as well.
            app.playback = nil
            await desk.sweep()
            #expect(!there(plays) && [unseen, theirs, old].allSatisfy(there))
        }

        /// Another profile chose it; nobody asked this one, so what it had watched by then stays, and what it watches from now on goes.
        @Test func whatWasWatchedBeforeAProfileMetTheRuleStays() async throws {
            let me = house.me, (app, desk, web) = try await harbor(on: me), center = app.extras.downloads
            defer { _ = web }
            #expect(desk.setDeletesWatched(.now))
            let lea = house.other
            app.enter(lea)
            try await house.until { app.phase == .main && app.libraryIsOurs && !app.homeLoading && app.active == lea }
            var before = try saved("tt201", 50_000, by: lea.syncId)
            before.seenBefore = false; before.watchedAt = nowMs() - 5_000
            let after = try saved("tt202", 50_000, by: lea.syncId)
            #expect(await app.setWatched(film("tt201"), video: nil, on: true))
            center.take([before, after])
            await desk.sweep()
            #expect(there(before) && center[before.id]?.watchedAt != nil)
            #expect(await app.setWatched(film("tt202"), video: nil, on: true))
            await desk.sweep()
            #expect(there(before) && !there(after))
            // Off again, and every profile is asked anew.
            #expect(desk.setDeletesWatched(.never) && desk.setDeletesWatched(.week) && desk.deletesWatched == .week)
            await desk.sweep()
            #expect(there(before))
        }

        /// The page is open before the marks are looked up.
        @Test func aRowThatWasDrawnBeforeHearsOfItsMark() async throws {
            let (app, desk, web) = try await harbor(on: house.me)
            defer { _ = web }
            let d = try saved("tt105", 40_000, by: house.me.syncId)
            app.extras.downloads.take([d])
            #expect(await app.setWatched(film("tt105"), video: nil, on: true))
            let told = Locked(false)
            withObservationTracking { #expect(!desk.isWatched(d)) } onChange: { told.withLock { $0 = true } }
            await desk.look()
            #expect(desk.isWatched(d) && told.withLock(\.self))
        }

        /// Saved to be watched once more: that it was watched long ago says nothing.
        @Test func oneWatchedBeforeItWasSavedWaitsForItsNextEnd() async throws {
            let me = house.me, (app, desk, web) = try await harbor(on: me), center = app.extras.downloads
            defer { _ = web }
            #expect(await app.setWatched(film("tt301"), video: nil, on: true))
            #expect(desk.setDeletesWatched(.now))
            let again = try saved("tt301", 50_000, by: me.syncId)
            center.take([again])
            await desk.sweep(); await desk.sweep()
            #expect(there(again) && desk.isWatched(again) && center[again.id]?.seenBefore == true)
            #expect(desk.watchedAmount == .init(count: 1, bytes: 50_000))
            app.saveProgress(PlaybackRequest(download: again, meta: nil, startMs: nil), offsetMs: 5_950_000, durationMs: 6_000_000)
            #expect(center[again.id]?.watchedAt != nil)
            await desk.sweep()
            #expect(!there(again))
        }

        /// Its mark taken back, a film is wanted again.
        @Test func anUnmarkedFilmStays() async throws {
            let me = house.me, (app, desk, web) = try await harbor(on: me), center = app.extras.downloads
            defer { _ = web }
            let d = try saved("tt401", 50_000, by: me.syncId)
            center.take([d])
            await desk.look()
            #expect(await app.setWatched(film("tt401"), video: nil, on: true))
            #expect(desk.setDeletesWatched(.day))
            await desk.sweep()
            #expect(there(d) && center[d.id]?.watchedAt != nil)
            #expect(await app.setWatched(film("tt401"), video: nil, on: false))
            await desk.sweep()
            #expect(center[d.id]?.watchedAt == nil)
            center.change(d.id) { $0.watchedAt = nowMs() - 90_000_000 }
            await desk.sweep()
            #expect(there(d))
            // A day after it was watched it goes.
            #expect(await app.setWatched(film("tt401"), video: nil, on: true))
            await desk.look()
            center.change(d.id) { $0.watchedAt = nowMs() - 90_000_000 }
            await desk.sweep()
            #expect(!there(d))
        }

        @Test func aShowsEpisodesAreEachTheirOwn() async throws {
            let me = house.me
            house.cloud.withLock { $0.videos = (1...3).map { ["id": .string("tt701:1:\($0)"), "season": 1, "episode": JSON($0), "released": "2020-01-01T00:00:00.000Z"] } }
            let (app, desk, web) = try await harbor(on: me), center = app.extras.downloads
            defer { _ = web }
            let all = try (1...3).map { try saved("tt701", 10_000 * $0, by: me.syncId, episode: $0) }, big = try saved("tt501", 90_000, by: me.syncId)
            center.take(all + [big])
            await desk.look()
            let show = try await app.meta(TitleRef(id: "tt701", type: "series", name: "tt701"))
            #expect(await app.setWatched(show, video: show.videos.first { $0.episode == 2 }, on: true))
            await desk.look()
            #expect(desk.titles.map(\.id) == ["tt501", "tt701"])
            let t = try #require(desk.titles.last)
            #expect(t.count == 3 && t.watched == 1 && t.bytes == 60_000)
            #expect(await desk.deleteWatched())
            #expect(all.map(there) == [true, false, true])
            #expect(await desk.delete(t.items))
            #expect(!all.contains(where: there) && there(big))
        }

        @Test func aChildSeesNothingAndDeletesNothing() async throws {
            let child = house.child, (app, desk, web) = try await harbor(on: child), center = app.extras.downloads
            defer { _ = web }
            var d = try saved("tt601", 50_000, by: child.syncId)
            d.seenBefore = false; d.watchedAt = 1
            center.take([d])
            #expect(!desk.mayBeSeen && !app.extras.usage.mayBeSeen && desk.titles.isEmpty && desk.watchedAmount.count == 0)
            #expect(!desk.setDeletesWatched(.now, agreedTo: desk.goesNow(under: .now)) && desk.deletesWatched == .never)
            app.store.set("now", for: "storage.deleteWatched")
            await StorageDesk(app: app).sweep()
            #expect(await !desk.clear([.downloads]))
            #expect(await desk.delete([d.id]))
            #expect(there(d))
        }

        @Test func partsAreMeasuredAndCleared() async throws {
            let me = house.me, (app, desk, web) = try await harbor(on: me), center = app.extras.downloads
            defer { _ = web }
            let a = try saved("tt801", 400_000, by: me.syncId), plays = try saved("tt802", 200_000, by: me.syncId)
            center.take([a, plays])
            app.playback = PlaybackRequest(download: plays, meta: nil, startMs: nil)
            let caches = AppPaths.caches
            for (f, n) in [("images/x", 300_000), ("guides/y", 100_000), ("subtitles/z", 60_000), ("tvdb/w", 50_000), ("engine/engine/film", 80_000), ("engine/music/helper", 70_000)] {
                let file = caches.appending(path: f)
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(count: n).write(to: file)
            }
            await desk.measure()
            func part(_ id: StorageDesk.Part.ID) -> StorageDesk.Part? { desk.parts.first { $0.id == id } }
            #expect(desk.free > 0)
            let saved = try #require(part(.downloads)), lists = try #require(part(.lists)), settings = try #require(part(.settings))
            #expect(saved.bytes >= 600_000 && saved.goes >= 400_000 && saved.goes < 600_000 && !saved.isCache)
            #expect(lists.bytes >= 210_000 && lists.isCache && (part(.pictures)?.bytes ?? 0) >= 300_000)
            #expect(!settings.canGo && settings.goes == 0)
            // The engine's helpers are no streams: clearing leaves them.
            #expect((80_000..<150_000).contains(part(.streams)?.bytes ?? 0) && settings.bytes >= 70_000)
            #expect(desk.parts.map(\.bytes) == desk.parts.map(\.bytes).sorted(by: >))

            #expect(await desk.clear([.pictures, .lists]))
            #expect((part(.pictures)?.bytes ?? 0) < 300_000 && there(a))
            #expect(!["images/x", "guides/y", "subtitles/z", "tvdb/w"].contains { FileManager.default.fileExists(atPath: caches.appending(path: $0).path) })
            // The settings are kept whatever is asked, and so is what plays.
            let before = try Data(contentsOf: AppPaths.support.appending(path: "downloads.json"))
            #expect(await desk.clear([.settings]))
            #expect(try Data(contentsOf: AppPaths.support.appending(path: "downloads.json")) == before)
            #expect(await desk.clear([.downloads]))
            #expect(!there(a) && there(plays) && center.all.map(\.id) == [plays.id])
        }

        @Test func theLimitHoldsBackOnlyWhatStartsByItself() async throws {
            let me = house.me, (app, desk, web) = try await harbor(on: me), center = app.extras.downloads
            defer { _ = web }
            #expect(desk.downloadsLimit == nil && desk.fits(900_000_000_000) && desk.fits(nil as Int64?))
            var a = try saved("tt901", 10, by: me.syncId), b = try saved("tt902", 10, by: house.other.syncId), c = try saved("tt903", 10, by: me.syncId)
            a.total = 6_000_000_000; b.total = 3_000_000_000
            c.status = .error; c.received = 500_000_000; c.total = 8_000_000_000
            center.take([a, b, c])
            desk.downloadsLimit = 10
            #expect(desk.downloaded == 9_500_000_000 && desk.fits(500_000_000) && !desk.fits(500_000_001) && desk.fits(nil as Int64?))
            desk.downloadsLimit = 9
            #expect(!desk.fits(nil as Int64?))
            #expect(StorageDesk(app: app).downloadsLimit == 9)
            // By hand it is the viewer's own doing.
            var s = AddonStream(addonId: "a", addonName: "Ember"); s.url = "http://127.0.0.1:9/f.mkv"; s.infoHash = nil
            #expect(center.add(TitleRef(id: "tt904", type: "movie", name: "x"), video: nil, videoId: "tt904", source: StreamParser.parse(s)) != nil)
            // Two that begin at once: the second knows of the first, whose server hasn't said its size yet.
            desk.downloadsLimit = 12
            s.url = "http://127.0.0.1:9/g.mkv"; s.behaviorHints = .init(); s.behaviorHints?.videoSize = 2_000_000_000
            let next = StreamParser.parse(s)
            #expect(desk.fits(next))
            desk.began(try #require(center.add(TitleRef(id: "tt905", type: "movie", name: "x"), video: nil, videoId: "tt905", source: next)), next)
            #expect(desk.downloaded == 11_500_000_000 && !desk.fits(next))
            desk.downloadsLimit = 0
            #expect(desk.downloadsLimit == nil && app.store.string("storage.downloadsLimitGb") == nil)
            await center.stopAll()
        }
    }
}
