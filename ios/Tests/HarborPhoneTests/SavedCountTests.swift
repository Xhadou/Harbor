import Foundation
@testable import HarborKit
import Testing
@testable import HarborPhone

/// What the phone's own way of fetching counts, and what goes of its downloads by itself.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
final class SavedCountTests {
    private let app = AppModel()
    private let folder = FileManager.default.temporaryDirectory.appending(path: "counted-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let file = FileManager.default.temporaryDirectory.appending(path: "usage-\(UUID().uuidString).json")

    private func center(_ meter: Meter) -> DownloadCenter {
        let f = PhoneFetcher(folder, way: { .wifi }) { _ in .ephemeral }, extras = app.extras
        extras.usage.leave(); extras.storage.leave()
        extras.usage = UsageDesk(app: app, meter: meter, file: file)
        extras.downloads = DownloadCenter(extras: extras, host: DownloadHost(extras: extras, place: DownloadPlace(folder: folder), fetcher: f, net: DownloadNet(.wifi)))
        return extras.downloads
    }

    private func add(_ c: DownloadCenter, _ film: SlowFilm, _ title: String) throws -> String {
        var s = AddonStream(addonId: "a", addonName: "Ember")
        s.url = film.address; s.title = "Film 1080p"
        return try #require(c.add(TitleRef(id: title, type: "movie", name: "Film"), video: nil, videoId: title, source: StreamParser.parse(s)))
    }

    private func enter(_ id: String) async throws {
        app.active = Profile(syncId: id, name: id, color: "#888888", isPrimary: true, kid: false)
        app.go(.main)
        try await until { app.phase == .main }
    }

    private func until(_ done: () -> Bool) async throws {
        for _ in 0..<1200 where !done() { try await Task.sleep(for: .milliseconds(25)) }
        #expect(done())
    }

    @Test func aFilmCountsWhatCameOfItAlsoAfterAPause() async throws {
        let size = 8 << 20, film = try await SlowFilm(.init(size: size)), c = center(Meter(home: true)), usage = app.extras.usage
        try await enter("p1")
        let id = try add(c, film, "tt1")
        try await until { (c[id]?.received ?? 0) > 1 << 20 }
        c.pause(id)
        try await until { !c.isRunning(id) }
        await usage.gather()
        let first = usage.sum(.today).kinds[.download] ?? 0
        #expect(first == c[id]?.received)
        c.resume(id)
        try await until { c[id]?.status == .done }
        await usage.gather()
        #expect(usage.sum(.today).kinds[.download] == Int64(size) && usage.titles(.today).first?.id == "tt1" && c[id]?.savedBy == "p1")
    }

    @Test func oneFromThisDeviceCostsNothing() async throws {
        let film = try await SlowFilm(.init(pause: .zero)), c = center(Meter())
        try await enter("p1")
        let id = try add(c, film, "tt1")
        try await until { c[id]?.status == .done }
        await app.extras.usage.gather()
        #expect(app.extras.usage.sum(.today).total == 0 && c[id]?.atHome == true)
    }

    @Test func aWatchedOneGoesByItselfAndAnotherProfilesStays() async throws {
        let c = center(Meter()), desk = app.extras.storage
        try await enter("p2")
        let film = try await SlowFilm(.init(pause: .zero)), theirs = try add(c, film, "tt1")
        try await until { c[theirs]?.status == .done }
        try await enter("p1")
        let mine = try add(c, film, "tt1"), other = try add(c, film, "tt2")
        try await until { c[mine]?.status == .done && c[other]?.status == .done }
        let d = try #require(c[mine])
        #expect(desk.titles.map(\.id).sorted() == ["tt1", "tt2"] && desk.titles.allSatisfy { $0.count == 1 })
        #expect(desk.setDeletesWatched(.now))
        desk.reachedEnd(PlaybackRequest(download: d, meta: nil, startMs: nil))
        await desk.sweep()
        #expect(c[mine] == nil && c[other] != nil && c[theirs] != nil && !FileManager.default.fileExists(atPath: d.path))
        await desk.measure()
        #expect(desk.parts.first { $0.id == .downloads }?.goes ?? 0 > 4_000_000)
        #expect(await desk.clear([.downloads]))
        #expect(c.all.map(\.id) == [theirs])
        #expect(desk.setDeletesWatched(.never))
    }
}
