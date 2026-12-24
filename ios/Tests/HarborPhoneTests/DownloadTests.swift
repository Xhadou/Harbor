import Foundation
import HarborEngine
@testable import HarborKit
import Testing
@testable import HarborPhone

/// What is decided about a download before and after the system fetches it.
@MainActor
struct DownloadRuleTests {
    private func folder() -> URL { FileManager.default.temporaryDirectory.appending(path: "downloads-\(UUID().uuidString)", directoryHint: .isDirectory) }

    private func item(_ name: String, in folder: URL, status: DownloadItem.Status = .done, season: Int? = nil, episode: Int? = nil, at: Int = 1, url: String = "https://example.com/key-123/film.mkv") -> DownloadItem {
        var s = AddonStream(addonId: "a", addonName: "Ember")
        s.url = url
        var d = DownloadItem(id: name, titleId: season == nil ? name : "show", type: season == nil ? "movie" : "series", name: season == nil ? name : "Show", videoId: name, source: DownloadSource(s), path: folder.appending(path: "\(name).mkv").path, startedAt: at)
        d.status = status; d.season = season; d.episode = episode; d.owner = "me"
        return d
    }

    @Test func aLineFromTheRightKeepsEachOfItsPartsWhole() {
        #expect(DownloadWords.joined(["1080p", nil, "1:14"], mirrored: false) == "1080p · 1:14")
        #expect(DownloadWords.joined(["1080p", nil, "1:14"], mirrored: true) == "\u{200F}\u{2068}1080p\u{2069} · \u{2068}1:14\u{2069}")
    }

    /// iOS gives the app's folder another path with every update.
    @Test func savedFilesAreFoundInTheFolderAsItIsNow() throws {
        let old = DownloadPlace(folder: folder()), d = item("film", in: old.folder)
        old.keep([d])
        try Data(count: 10).write(to: d.file)
        let now = DownloadPlace(folder: folder())
        try FileManager.default.moveItem(at: old.folder, to: now.folder)
        let kept = try #require(now.kept().first)
        #expect(kept.path == now.folder.appending(path: "film.mkv").path)
        #expect(FileManager.default.fileExists(atPath: kept.path))
        #expect(kept.owner == "me")
    }

    @Test func nothingOfItIsInABackup() throws {
        let p = DownloadPlace(folder: folder())
        p.keep([])
        #expect(try p.folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    /// Somebody else signs in here, then the first one again; at last the account is deleted.
    @Test func savedFilesGoAndComeWithTheirAccount() throws {
        let base = folder(), store = MemoryStore(), secrets = MemoryStore(), owner = DeviceOwner(store: store, secrets: secrets)
        let p = DownloadPlace(folder: base.appending(path: "Downloads", directoryHint: .isDirectory)), d = item("film", in: p.folder)
        func settle() { _ = ParkedAccounts(store: store, secrets: secrets, folder: base).settle() }
        owner.claim("ann")
        p.keep([d])
        try Data(count: 10).write(to: d.file)
        for who in ["bob", "ann"] {
            owner.hold(SignedSession(token: who, refresh: who, id: who, username: who, wrapKey: who))
            settle()
            #expect(p.kept().map(\.id) == (who == "ann" ? ["film"] : []))
            #expect(FileManager.default.fileExists(atPath: d.path) == (who == "ann"))
        }
        #expect(try p.folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        owner.erase("ann")
        settle()
        #expect(p.kept().isEmpty && !FileManager.default.fileExists(atPath: d.path))
    }

    @Test func aFileNoDownloadStandsForIsRemoved() throws {
        let p = DownloadPlace(folder: folder()), d = item("film", in: p.folder), half = item("half", in: p.folder, status: .paused)
        p.keep([d, half])
        for f in ["film.mkv", "half.mkv.part", "left.mkv", "left.mkv.part"] { try Data(count: 10).write(to: p.folder.appending(path: f)) }
        _ = p.kept()
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: p.folder.path)) == ["film.mkv", "half.mkv.part", "list.json"])
    }

    @Test func aListOfPiecesIsRefusedAndSaysWhy() {
        for a in ["https://example.com/a/master.m3u8?key=1", "https://example.com/a.mpd"] { #expect(FetchTrouble.isInPieces(a)) }
        #expect(!FetchTrouble.isInPieces("https://example.com/film.mkv?list=a.m3u8"))
        #expect(FetchTrouble.of(status: 200, kind: "application/vnd.apple.mpegurl", bytes: 900_000, head: Data()) as? FetchTrouble == .pieces)
        #expect(FetchTrouble.of(status: 200, kind: "application/octet-stream", bytes: 900_000, head: Data("#EXTM3U\n".utf8)) as? FetchTrouble == .pieces)
        #expect(FetchTrouble.pieces.words.contains("streamed"))
    }

    @Test func whatAServerSendsInAFilmsPlaceIsNoFilm() {
        #expect(FetchTrouble.of(status: 200, kind: "text/html", bytes: 900_000, head: Data()) as? FetchTrouble == .noFilm)
        #expect(FetchTrouble.of(status: 200, kind: "video/mp4", bytes: 900, head: Data()) as? FetchTrouble == .noFilm)
        #expect(FetchTrouble.of(status: 503, kind: nil, bytes: 0, head: Data()) as? FetchTrouble == .refused(503))
        #expect((FetchTrouble.of(status: 410, kind: nil, bytes: 0, head: Data()) as? AddressGone)?.status == 410)
        #expect(FetchTrouble.of(status: 206, kind: "video/x-matroska", bytes: 900_000, head: Data()) == nil)
    }

    @Test func roomIsLeftToThePhone() {
        let gb: Int64 = 1_000_000_000
        #expect(DownloadRoom.holds(4 * gb, free: 5 * gb))
        #expect(!DownloadRoom.holds(4 * gb, free: 4 * gb + gb / 4))
        // What is on its way needs its room as well, as far as it isn't here yet.
        #expect(!DownloadRoom.holds(4 * gb, free: 5 * gb, coming: gb))
        var d = item("film", in: folder(), status: .downloading)
        d.total = 3 * gb; d.received = gb
        #expect(DownloadRoom.rest(d) == 2 * gb)
        d.status = .paused
        #expect(DownloadRoom.rest(d) == 0)
    }

    @Test func aPhoneOnMobileDataWaitsUnlessItMayUseIt() {
        #expect(DownloadNet.wait(.mobile, mobile: false) == .wifi)
        #expect(DownloadNet.wait(.mobile, mobile: true) == nil)
        #expect(DownloadNet.wait(.wifi, mobile: false) == nil)
        #expect(DownloadNet.wait(.none, mobile: true) == .offline)
        #expect(!DownloadHost.mayUseMobileData(MemoryStore()))
    }

    /// An address that ran out: the addon is asked again, and only the same file will do.
    @Test func theSameFileIsFoundUnderItsNewAddress() {
        func stream(_ url: String, _ file: String? = nil, _ size: Double? = nil, addon: String = "Ember") -> AddonStream {
            var s = AddonStream(addonId: "a", addonName: addon), h = AddonStream.BehaviorHints()
            s.url = url; h.filename = file; h.videoSize = size; s.behaviorHints = h
            return s
        }
        let was = DownloadSource(stream("https://a.example/old/1", "Film.1080p.mkv", 5e9))
        let all = [stream("https://a.example/new/0", "Film.2160p.mkv", 9e9), stream("https://b.example/x", "Film.1080p.mkv", 5e9, addon: "Other"), stream("https://a.example/new/1", "Film.1080p.mkv", 5e9)]
        #expect(DownloadHost.same(was, in: all)?.url == "https://a.example/new/1")
        #expect(DownloadHost.same(was, in: Array(all.prefix(2))) == nil)
        let bare = DownloadSource(stream("https://a.example/old/film.mkv"))
        #expect(DownloadHost.same(bare, in: [stream("https://a.example/new/other.mkv"), stream("https://a.example/new/film.mkv")])?.url == "https://a.example/new/film.mkv")
    }

    @Test func aLinkIsSavedByItselfOnThePhoneAndAListOfPiecesIsNot() {
        func scored(_ url: String, _ score: Double) -> ScoredStream {
            var s = AddonStream(addonId: "a", addonName: "Ember")
            s.url = url; s.title = "Show S01E01 1080p"
            return ScoredStream(parsed: StreamParser.parse(s), score: score, reasons: [], tier: .rough)
        }
        let all = [scored("https://example.com/a.m3u8", 9), scored("https://example.com/a.mkv", 5)]
        #expect(BestDownload.candidates(all, services: [], peers: false, links: true) == [all[1]])
        #expect(BestDownload.candidates(all, services: [], peers: false).isEmpty)
    }

    @Test func thePageHasWhatRunsOnTopThenFilmsThenShows() {
        let f = folder(), l = DownloadsList([item("b", in: f, status: .downloading, at: 5), item("a", in: f, status: .error, at: 2), item("film", in: f), item("e2", in: f, season: 1, episode: 2), item("e1", in: f, season: 1, episode: 1, at: 3), item("gone", in: f, status: .canceled)])
        #expect(l.coming.map(\.id) == ["a", "b"])
        #expect(l.films.map(\.id) == ["film"])
        #expect(l.shows.map { $0.items.map(\.id) } == [["e1", "e2"]])
        #expect(DownloadsList([]).isEmpty)
    }

    @Test func onlyWhatMattersNowIsSaidOnTop() {
        #expect(DownloadsPage.note(waits: .offline, coming: false, free: .max) == .offline)
        #expect(DownloadsPage.note(waits: .wifi, coming: true, free: 0) == .wifi)
        #expect(DownloadsPage.note(waits: .wifi, coming: false, free: .max) == nil)
        #expect(DownloadsPage.note(waits: nil, coming: false, free: 1000) == .full)
    }

    @Test func aSeasonIsSavedAsFarAsItIsOutAndNotHere() {
        let now = 1_700_000_000_000
        let season = [(1, "2023-01-01"), (2, "2023-01-08"), (3, "2023-01-15"), (4, "2030-01-01")].map { Video(id: "show:1:\($0.0)", season: 1, episode: $0.0, released: $0.1) }
        let have = item("e2", in: folder(), season: 1, episode: 2)
        #expect(DownloadButton.left(of: season, title: "show", in: [have], now: now).map(\.episode) == [1, 3])
    }
}

/// The phone's own fetcher against a film that comes slowly. A session that goes on without the app is one of the
/// system's, which a test can't end: that part is tried in the simulator.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
final class PhoneFetcherTests {
    /// The app keeps its one for as long as it runs.
    private var kept: [PhoneFetcher] = []

    private func fetcher(_ folder: URL, free: Int64 = .max) -> PhoneFetcher {
        let f = PhoneFetcher(folder, free: { free }) { mobile in
            let c = URLSessionConfiguration.ephemeral
            c.allowsCellularAccess = mobile
            return c
        }
        kept.append(f)
        return f
    }

    private func place() -> URL {
        let f = FileManager.default.temporaryDirectory.appending(path: "fetch-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        return f
    }

    private func finish(_ s: PhoneFetcher.Steps?) async throws -> Int64? {
        for try await step in try #require(s) { if case .finished(let n) = step { return n } }
        return nil
    }

    /// Until so much is there; then `then`, and how it ended.
    private func until(_ bytes: Int64, _ s: PhoneFetcher.Steps, then: () -> Void) async throws -> Downloads.Progress? {
        var last: Downloads.Progress?, done = false
        for try await step in s {
            last = step
            if case .received(let n, _) = step, n >= bytes, !done { done = true; then() }
        }
        return last
    }

    @Test func aFilmComesWhole() async throws {
        let film = try await SlowFilm(), folder = place(), file = folder.appending(path: "film.mkv"), f = fetcher(folder)
        #expect(try await finish(f.start(.init(id: "1", url: film.address, destination: file))) == 4 << 20)
        #expect(try Data(contentsOf: file) == SlowFilm.bytes(0, 4 << 20))
    }

    @Test func aStoppedOneGoesOnWhereItWasAlsoInANewStart() async throws {
        let film = try await SlowFilm(), folder = place(), file = folder.appending(path: "film.mkv"), f = fetcher(folder)
        let end = try await until(1 << 20, f.start(.init(id: "1", url: film.address, destination: file))) { f.stop("1") }
        guard case .cancelled(let kept) = end else { Issue.record("not stopped: \(String(describing: end))"); return }
        #expect(kept > 0 && FileManager.default.fileExists(atPath: file.path + ".part"))
        #expect(try await finish(fetcher(folder).resume("1", file)) == 4 << 20)
        #expect(film.requests.count == 2 && film.requests[1] > 0)
        #expect(try Data(contentsOf: file) == SlowFilm.bytes(0, 4 << 20))
        #expect(!FileManager.default.fileExists(atPath: file.path + ".part"))
    }

    @Test func oneThatCameWhileNobodyWatchedIsFound() async throws {
        let folder = place(), file = folder.appending(path: "film.mkv")
        try Data(count: 100_000).write(to: file)
        #expect(try await finish(fetcher(folder).resume("1", file)) == 100_000)
        #expect(await fetcher(folder).resume("2", folder.appending(path: "other.mkv")) == nil)
    }

    @Test func aBrokenConnectionIsPickedUp() async throws {
        let film = try await SlowFilm(.init(breaks: [1 << 20])), folder = place(), file = folder.appending(path: "film.mkv")
        #expect(try await finish(fetcher(folder).start(.init(id: "1", url: film.address, destination: file))) == 4 << 20)
        #expect(film.requests.count == 2)
        #expect(try Data(contentsOf: file) == SlowFilm.bytes(0, 4 << 20))
    }

    @Test func anAddressThatRanOutSaysSo() async throws {
        let film = try await SlowFilm(.init(status: 410)), folder = place()
        await #expect(throws: AddressGone.self) { try await finish(fetcher(folder).start(.init(id: "1", url: film.address, destination: folder.appending(path: "film.mkv")))) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test func aFilmThatDoesNotFitIsStoppedAtOnce() async throws {
        let film = try await SlowFilm(.init(size: 64 << 20)), folder = place()
        await #expect(throws: FetchTrouble.noRoom) { try await finish(fetcher(folder, free: DownloadRoom.reserve + 1000).start(.init(id: "1", url: film.address, destination: folder.appending(path: "film.mkv")))) }
    }

    @Test func aListOfPiecesIsNotEvenAskedFor() async throws {
        let film = try await SlowFilm(), folder = place()
        await #expect(throws: FetchTrouble.pieces) { try await finish(fetcher(folder).start(.init(id: "1", url: film.address.replacing("film.mkv", with: "film.m3u8"), destination: folder.appending(path: "film.mkv")))) }
        #expect(film.requests.isEmpty)
    }

    @Test func allowingMobileDataLosesNothingOfWhatRuns() async throws {
        let film = try await SlowFilm(), folder = place(), file = folder.appending(path: "film.mkv"), f = fetcher(folder)
        let end = try await until(1 << 20, f.start(.init(id: "1", url: film.address, destination: file))) { f.allow(mobile: true) }
        #expect(end == .finished(4 << 20))
        #expect(film.requests.count == 2 && film.requests[1] > 0)
        #expect(try Data(contentsOf: file) == SlowFilm.bytes(0, 4 << 20))
    }

    @Test func stoppedWhileItMovesItStaysStopped() async throws {
        let film = try await SlowFilm(), folder = place(), file = folder.appending(path: "film.mkv"), f = fetcher(folder)
        let end = try await until(1 << 20, f.start(.init(id: "1", url: film.address, destination: file))) { f.allow(mobile: true); f.stop("1") }
        guard case .cancelled = end else { Issue.record("went on: \(String(describing: end))"); return }
        try await Task.sleep(for: .milliseconds(300))
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func deletingLeavesNothing() async throws {
        let film = try await SlowFilm(), folder = place(), file = folder.appending(path: "film.mkv"), f = fetcher(folder)
        _ = try await until(1 << 20, f.start(.init(id: "1", url: film.address, destination: file))) { f.stop("1") }
        try await f.delete(PhoneFetcher.note(file), playing: nil, inUse: [], expected: nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }
}

/// The list and whose it is.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
final class DownloadOwnerTests {
    private let app = AppModel()
    private let folder = FileManager.default.temporaryDirectory.appending(path: "owner-\(UUID().uuidString)", directoryHint: .isDirectory)

    private func center() -> DownloadCenter {
        let f = PhoneFetcher(folder) { _ in .ephemeral }
        app.extras.downloads = DownloadCenter(extras: app.extras, host: DownloadHost(extras: app.extras, place: DownloadPlace(folder: folder), fetcher: f))
        return app.extras.downloads
    }

    private func person(_ id: String, kid: Bool = false) -> Profile { Profile(syncId: id, name: id, color: "#888888", isPrimary: false, kid: kid) }

    private func source(_ url: String) -> ParsedStream {
        var s = AddonStream(addonId: "a", addonName: "Ember")
        s.url = url; s.title = "Film 1080p"
        return StreamParser.parse(s)
    }

    private func until(_ done: () -> Bool) async throws {
        for _ in 0..<400 where !done() { try await Task.sleep(for: .milliseconds(25)) }
        #expect(done())
    }

    @Test func aFileIsItsProfilesAndNoChilds() async throws {
        let film = try await SlowFilm(.init(pause: .zero)), c = center()
        app.active = person("p1")
        let id = try #require(c.add(TitleRef(id: "tt1", type: "movie", name: "Film"), video: nil, videoId: "tt1", source: source(film.address)))
        try await until { c[id]?.status == .done }
        #expect(c.saved(title: "tt1", video: "tt1") != nil)
        app.active = person("p2")
        #expect(c.items.isEmpty && c.saved(title: "tt1", video: "tt1") == nil)
        app.active = person("p1", kid: true)
        #expect(c.items.isEmpty)
        app.active = nil
        #expect(c.items.isEmpty)
        // As the app finds it at its next start.
        app.active = person("p1")
        #expect(center().items.map(\.status) == [.done] && center().saved(title: "tt1", video: "tt1") != nil)
        await app.extras.downloads.forget(["p1"])
        #expect(app.extras.downloads.all.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["list.json"])
    }

    @Test func pausedDeletedAndRefusedOnesSayWhatTheyAre() async throws {
        let film = try await SlowFilm(.init(size: 16 << 20)), c = center()
        app.active = person("p1")
        let id = try #require(c.add(TitleRef(id: "tt1", type: "movie", name: "Film"), video: nil, videoId: "tt1", source: source(film.address)))
        try await until { (c[id]?.received ?? 0) > 0 }
        c.pause(id)
        try await until { !c.isRunning(id) }
        #expect(c[id]?.status == .paused)
        c.resume(id)
        try await until { c[id]?.status == .downloading && c.isRunning(id) }
        try await c.delete(id)
        #expect(c.items.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["list.json"])
        let hls = try #require(c.add(TitleRef(id: "tt2", type: "movie", name: "Other"), video: nil, videoId: "tt2", source: source("https://example.com/a.m3u8")))
        try await until { c[hls]?.status == .error }
        #expect(c[hls]?.error == FetchTrouble.pieces.words)
    }

    @Test func aTorrentWithoutAServiceIsRefusedInWords() async throws {
        var s = AddonStream(addonId: "a", addonName: "Ember")
        s.infoHash = String(repeating: "a", count: 40); s.title = "Film 1080p"
        let c = center()
        app.active = person("p1")
        let id = try #require(c.add(TitleRef(id: "tt3", type: "movie", name: "Film"), video: nil, videoId: "tt3", source: StreamParser.parse(s)))
        try await until { c[id]?.status == .error }
        #expect(c[id]?.error == "Add a debrid provider in Settings first.")
    }

    // MARK: Whoever is there when a film is ready

    private func enter(_ id: String) async throws {
        app.active = person(id)
        app.go(.main)
        try await until { app.phase == .main }
    }

    /// A saved film, there without having been fetched.
    private func saved(_ c: DownloadCenter) async throws -> DownloadItem {
        let film = try await SlowFilm(.init(pause: .zero))
        let id = try #require(c.add(TitleRef(id: "tt1", type: "movie", name: "Film"), video: nil, videoId: "tt1", source: source(film.address)))
        try await until { c[id]?.status == .done }
        return try #require(c[id])
    }

    @Test func aSavedFilmOpensForWhoeverPressedPlay() async throws {
        let c = center()
        try await enter("p1")
        c.play(try await saved(c))
        await c.opening?.value
        #expect(app.playback?.title.id == "tt1")
    }

    @Test func aSavedFilmNeverOpensUnderAnotherProfile() async throws {
        let c = center()
        try await enter("p1")
        let d = try await saved(c)
        // At the picker the one before is still the active one.
        c.play(d)
        app.go(.who)
        await c.opening?.value
        #expect(app.phase == .who && app.active?.syncId == "p1" && app.playback == nil)
        try await enter("p1")
        c.play(d)
        app.go(.who)
        try await enter("p2")
        await c.opening?.value
        #expect(app.playback == nil)
    }

    @Test func aCopyAtHomeNeverOpensAtThePicker() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "home.mkv")
        try Data(count: 64).write(to: file)
        let copy = HeldCopy.local(LocalFile(path: file.path, filename: "home.mkv", title: "Film", type: .movie, addedAt: 1))
        let r = SourcesRequest(title: TitleRef(id: "tt1", type: "movie", name: "Film"), videoId: "tt1"), meta = Meta(id: "tt1", type: "movie", name: "Film")
        for later in [Duration.zero, .milliseconds(10)] {
            try await enter("p1")
            async let opened = app.play(copy, for: r, meta: meta)
            try await Task.sleep(for: later)
            app.go(.who)
            #expect(await opened == false)
            #expect(app.playback == nil)
        }
        try await enter("p1")
        #expect(await app.play(copy, for: r, meta: meta))
        #expect(app.playback?.title.id == "tt1")
    }
}
