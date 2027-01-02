import Foundation
import HarborEngine
@testable import HarborKit
import Testing
@testable import HarborPhone

/// It was asked for again, more than once where the connection broke off again, and never again from nothing.
private func wentOn(_ film: SlowFilm, at: SourceLocation = #_sourceLocation) {
    let asked = film.requests
    #expect(asked.count >= 2 && asked.dropFirst().allSatisfy { $0 > 0 }, "\(asked)", sourceLocation: at)
}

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
        let kept = try #require(try now.kept().first)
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
            #expect(try p.kept().map(\.id) == (who == "ann" ? ["film"] : []))
            #expect(FileManager.default.fileExists(atPath: d.path) == (who == "ann"))
        }
        #expect(try p.folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        owner.erase("ann")
        settle()
        #expect(try p.kept().isEmpty && !FileManager.default.fileExists(atPath: d.path))
    }

    @Test func aFileNoDownloadStandsForIsRemoved() throws {
        let p = DownloadPlace(folder: folder()), d = item("film", in: p.folder), half = item("half", in: p.folder, status: .paused)
        p.keep([d, half])
        for f in ["film.mkv", "half.mkv.part", "left.mkv", "left.mkv.part"] { try Data(count: 10).write(to: p.folder.appending(path: f)) }
        _ = try p.kept()
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: p.folder.path)) == ["film.mkv", "half.mkv.part", "list.json"])
    }

    /// A list that makes no sense takes no film with it, not at that start and not at the next.
    @Test func filmsOutliveAListThatCannotBeRead() async throws {
        let p = DownloadPlace(folder: folder())
        p.keep([item("film", in: p.folder)])
        func lay(_ name: String) throws { try Data(count: 10).write(to: p.folder.appending(path: name)) }
        try lay("film.mkv"); try lay("half.mkv.part")
        try Data("[{".utf8).write(to: p.folder.appending(path: "list.json"))
        #expect(try p.kept().isEmpty)
        p.keep([])
        try await Task.sleep(for: .milliseconds(20))
        try lay("left.mkv")
        #expect(try p.kept().isEmpty)
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: p.folder.path)) == ["film.mkv", "half.mkv.part", "list.json", "list-unread.json"])
        #expect(try Data(contentsOf: p.folder.appending(path: "list-unread.json")) == Data("[{".utf8))
    }

    /// What such a list leaves is known by its name, and gone once it is deleted; what a download stands for isn't among it.
    @Test func filesOfAListThatCannotBeReadAreFoundByName() throws {
        let p = DownloadPlace(folder: folder())
        p.make()
        func lay(_ name: String, _ bytes: Int) throws { try Data(count: bytes).write(to: p.folder.appending(path: name)) }
        try lay("film.mkv", 10); try lay("half.mkv", 5); try lay("half.mkv.part", 3)
        #expect(p.left(besides: []).isEmpty)
        try Data("[{".utf8).write(to: p.folder.appending(path: "list.json"))
        #expect(try p.kept().isEmpty)
        let new = item("new", in: p.folder)
        try lay("new.mkv", 10)
        p.keep([new])
        #expect(p.left(besides: [new]).map(\.name) == ["film.mkv", "half.mkv"] && p.left(besides: [new]).map(\.bytes) == [10, 8])
        p.forgetAside(besides: [new])
        #expect(FileManager.default.fileExists(atPath: p.folder.appending(path: "list-unread.json").path))
        for f in p.left(besides: [new]).flatMap(\.files) { try FileManager.default.removeItem(at: f) }
        p.forgetAside(besides: [new])
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: p.folder.path)) == ["list.json", "new.mkv"])
    }

    @Test func nothingIsSaidInTheUnitOfTheRest() {
        #expect(DownloadWords.size(0) == "0 kB" && DownloadWords.size(1_200_000_000) == "1.2 GB")
    }

    @Test func whatIsNobodysGoesWithItsFile() throws {
        let p = DownloadPlace(folder: folder())
        var lost = item("lost", in: p.folder)
        lost.owner = nil
        p.keep([item("film", in: p.folder), lost])
        for f in ["film.mkv", "lost.mkv"] { try Data(count: 10).write(to: p.folder.appending(path: f)) }
        #expect(try p.kept().map(\.id) == ["film"])
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: p.folder.path)) == ["film.mkv", "list.json"])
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

    /// A phone brings mobile data in beside a weak Wi-Fi: it is on Wi-Fi for as long as that is used too.
    @Test func wifiInUseIsWifi() {
        #expect(DownloadNet.way(satisfied: true, wifi: true, cellular: true) == .wifi)
        #expect(DownloadNet.way(satisfied: true, wifi: false, cellular: true) == .mobile)
        #expect(DownloadNet.way(satisfied: true, wifi: false, cellular: false) == .wifi)
        #expect(DownloadNet.way(satisfied: false, wifi: true, cellular: true) == .none)
    }

    @Test func aPhoneOnMobileDataWaitsUnlessItMayUseIt() {
        #expect(DownloadNet.wait(.mobile, mobile: false) == .wifi)
        #expect(DownloadNet.wait(.mobile, mobile: true) == nil)
        #expect(DownloadNet.wait(.wifi, mobile: false) == nil)
        #expect(DownloadNet.wait(.none, mobile: true) == .offline)
        #expect(!DownloadHost.mayUseMobileData(MemoryStore()))
    }

    /// What stands in for the connection and the room in a test run is no switch of a released app.
    @Test func theTestSwitchesAreADevelopmentBuildsAlone() throws {
        let set = ["HARBOR_DEV_NET": "mobile", "HARBOR_DEV_FREE": "7"], released = HarborEnvironment.withoutSwitches(set)
        #expect(DownloadNet.said(set)?.rawValue == "mobile" && DownloadRoom.free(set) == 7)
        #expect(DownloadNet.said(released) == nil && DownloadRoom.free(released) != 7)
        // Nor does any other file of the phone read them past `HarborEnvironment`.
        let sources = (0..<4).reduce(URL(filePath: #filePath)) { u, _ in u.deletingLastPathComponent() }.appending(path: "ios/Sources")
        var files = 0
        for part in ["HarborPhone", "PhonePlayer"] {
            for case let f as URL in FileManager.default.enumerator(at: sources.appending(path: part), includingPropertiesForKeys: nil) ?? .init() where f.pathExtension == "swift" {
                files += 1
                #expect(try !String(contentsOf: f, encoding: .utf8).contains("processInfo.environment"), "\(f.lastPathComponent)")
            }
        }
        #expect(files > 100)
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

    /// The film holds half way, so that it is still coming when it is stopped, however late this reads.
    @Test func aStoppedOneGoesOnWhereItWasAlsoInANewStart() async throws {
        let film = try await SlowFilm(.init(holds: 2 << 20)), folder = place(), file = folder.appending(path: "film.mkv"), f = fetcher(folder)
        let end = try await until(1 << 20, f.start(.init(id: "1", url: film.address, destination: file))) { f.stop("1") }
        guard case .cancelled(let kept) = end else { Issue.record("not stopped: \(String(describing: end))"); return }
        #expect(kept > 0 && FileManager.default.fileExists(atPath: file.path + ".part"))
        film.change { $0.holds = nil }
        #expect(try await finish(fetcher(folder).resume("1", file)) == 4 << 20)
        wentOn(film)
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
        wentOn(film)
        #expect(try Data(contentsOf: file) == SlowFilm.bytes(0, 4 << 20))
    }

    /// It sends the same first part for ever.
    @Test func aServerThatOnlyKnowsTheBeginningIsGivenUp() async throws {
        let film = try await SlowFilm(.init(pause: .milliseconds(5), breaks: Array(repeating: 1 << 20, count: 7), plain: true)), folder = place()
        await #expect(throws: FetchTrouble.breaksOff) { try await finish(fetcher(folder).start(.init(id: "1", url: film.address, destination: folder.appending(path: "film.mkv")))) }
        #expect(film.requests == [0, 0, 0, 0])
    }

    /// Each time from the beginning again, so each time it came over the network.
    @Test func whatComesAgainFromTheBeginningIsSaidToComeAgain() async throws {
        let film = try await SlowFilm(.init(pause: .milliseconds(5), breaks: [1 << 20, 1 << 20], plain: true)), folder = place(), f = fetcher(folder)
        // As the list of downloads counts it.
        var had: Int64 = 0, sum: Int64 = 0
        for try await step in f.start(.init(id: "1", url: film.address, destination: folder.appending(path: "film.mkv"))) {
            switch step {
            case .started(let resumed, _): had = resumed
            case .received(let n, _), .finished(let n): sum += max(0, n - had); had = max(had, n)
            default: break
            }
        }
        #expect(film.requests == [0, 0, 0] && sum > 4 << 20 && sum <= 6 << 20)
        #expect(f.cameOverMobile("1") == false)
    }

    /// Four from one server, which is asked for three at a time: the fourth waits for its turn, the others for the server.
    @Test func aServerThatSaysNothingIsNoticed() async throws {
        let film = try await SlowFilm(.init(mute: true)), folder = place()
        let f = PhoneFetcher(folder, patience: .seconds(1), way: { .wifi }) { _ in let c = URLSessionConfiguration.ephemeral; c.httpMaximumConnectionsPerHost = 3; return c }
        kept.append(f)
        var silent: Set<String> = []
        f.silent = { silent = $0 }
        let all = (1...4).map { f.start(.init(id: "\($0)", url: film.address, destination: folder.appending(path: "\($0).mkv"))) }
        let asked = ContinuousClock.now
        try await Task.sleep(for: .milliseconds(500))
        if .now - asked < .milliseconds(900) { #expect(silent.isEmpty) }
        // Each has a clock of its own, so they are noticed one after another.
        for _ in 0..<1200 where silent.count < 3 { try await Task.sleep(for: .milliseconds(25)) }
        #expect(silent == ["1", "2", "3"])
        film.change { $0.mute = false }
        for s in all { #expect(try await finish(s) == 4 << 20) }
        for _ in 0..<1200 where !silent.isEmpty { try await Task.sleep(for: .milliseconds(25)) }
        #expect(silent.isEmpty)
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
        wentOn(film)
        #expect(try Data(contentsOf: file) == SlowFilm.bytes(0, 4 << 20))
    }

    @Test func stoppedWhileItMovesItStaysStopped() async throws {
        let film = try await SlowFilm(.init(holds: 3 << 20)), folder = place(), file = folder.appending(path: "film.mkv"), f = fetcher(folder)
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

    /// Lives as long as the test: what is made from it doesn't hold it.
    private var held: Extras?

    private func center(_ net: DownloadNet.Way = .wifi, debrids: DebridCenter? = nil) -> DownloadCenter {
        let f = PhoneFetcher(folder, way: { net }) { _ in .ephemeral }, extras = debrids.map { Extras(app: app, debrids: $0) } ?? app.extras
        held = extras
        extras.downloads = DownloadCenter(extras: extras, host: DownloadHost(extras: extras, place: DownloadPlace(folder: folder), fetcher: f, net: DownloadNet(net)))
        return extras.downloads
    }

    private func person(_ id: String, main: Bool = false, kid: Bool = false) -> Profile { Profile(syncId: id, name: id, color: "#888888", isPrimary: main, kid: kid) }

    private func source(_ url: String) -> ParsedStream {
        var s = AddonStream(addonId: "a", addonName: "Ember")
        s.url = url; s.title = "Film 1080p"
        return StreamParser.parse(s)
    }

    /// Long: a test that gives up lets its app go with files still coming, and that ends the whole run.
    private func until(_ done: () -> Bool) async throws {
        for _ in 0..<1200 where !done() { try await Task.sleep(for: .milliseconds(25)) }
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

    private func stream(_ url: String, _ name: String) -> String { #"{"name":"Ember 1080p","title":"\#(name) 1080p WEB-DL","url":"\#(url)","behaviorHints":{"filename":"\#(name).1080p.mkv"}}"# }

    /// An addon that answers once `gate` lets it.
    private func addon(_ streams: String, gate: DispatchSemaphore? = nil) async throws -> Loopback {
        let web = try await Loopback { _ in gate?.wait(); return .text(#"{"streams":[\#(streams)]}"#, type: "application/json") }
        app.addons = [Addon(base: "\(web.origin)/ember", name: "Ember", resources: [.init(name: "stream", types: nil, prefixes: nil)], id: "ember")]
        return web
    }

    // MARK: A season, and who asked for it

    private func season() -> SeasonDownload {
        let all = (1...5).map { Video(id: "tt5:1:\($0)", season: 1, episode: $0, released: "2020-01-01") }
        return SeasonDownload(app: app, request: SourcesRequest(title: TitleRef(id: "tt5", type: "series", name: "Show"), videoId: all[0].id, episode: all[0], download: true, season: all))
    }

    @Test func aSeasonIsSavedForWhoeverAsked() async throws {
        let film = try await SlowFilm(.init(pause: .zero)), web = try await addon(stream(film.address, "Show.S01")), c = center(), s = season()
        app.active = person("p1")
        s.takeEach()
        try await until { !s.each }
        #expect(c.items.count == 5 && s.note != nil)
        try await until { c.items.allSatisfy { $0.status == .done } }
        _ = web
    }

    @Test(arguments: [false, true]) func aSeasonEndsWhenSomebodyElseComesIn(kid: Bool) async throws {
        let gate = DispatchSemaphore(value: 0), film = try await SlowFilm(), web = try await addon(stream(film.address, "Show.S01"), gate: gate), c = center(), s = season()
        app.active = person("p1")
        s.takeEach()
        try await until { web.requests.count == 2 }
        app.active = person("p2", kid: kid)
        for _ in 0..<20 { gate.signal() }
        try await until { !s.each }
        #expect(c.all.isEmpty && s.note == nil)
        #expect(web.requests.count == 2)
    }

    @Test func nothingIsSavedForAChildOrNobody() {
        let c = center()
        for who in [person("p1", kid: true), nil] {
            app.active = who
            #expect(c.add(TitleRef(id: "tt1", type: "movie", name: "Film"), video: nil, videoId: "tt1", source: source("https://example.com/film.mkv")) == nil)
        }
        #expect(c.all.isEmpty)
    }

    // MARK: Stopped before it began

    /// Holds a torrent, and gives its link once it is let.
    private actor Service: DebridService {
        nonisolated let slug = DebridSlug.tb
        let url: String
        private(set) var asked = 0
        private var open = false
        init(_ url: String) { self.url = url }
        func letGo() { open = true }
        func account() throws -> DebridAccount { throw DebridFailure("none") }
        func cached(_ hashes: [String]) -> Set<String> { Set(hashes) }
        func library() -> [DebridEntry] { [] }
        func link(hash: String, fileIdx: Int?, episode: EpisodeHint?) async -> DebridLink {
            asked += 1
            while !open { try? await Task.sleep(for: .milliseconds(10)) }
            return DebridLink(url: url)
        }
    }

    @Test func signedOutWhileALinkIsAskedForNothingBegins() async throws {
        let film = try await SlowFilm(.init(pause: .zero)), service = Service(film.address), c = center(debrids: DebridCenter(app: app, desk: DebridDesk([service])))
        app.active = person("p1")
        var s = AddonStream(addonId: "a", addonName: "Ember")
        s.infoHash = String(repeating: "a", count: 40); s.title = "Film 1080p"
        var held = StreamParser.parse(s)
        held.cached[.tb] = true
        let id = try #require(c.add(TitleRef(id: "tt1", type: "movie", name: "Film"), video: nil, videoId: "tt1", source: held))
        for _ in 0..<1500 where await service.asked == 0 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(await service.asked == 1)
        let out = Task { await c.stopAll() }
        try await Task.sleep(for: .milliseconds(50))
        await service.letGo()
        await out.value
        #expect(film.requests.isEmpty && c[id]?.status == .downloading && !c.isRunning(id))
        // The same one signs in again.
        c.resting = false
        c.begin(id)
        try await until { c[id]?.status == .done }
    }

    @Test func signingOutDoesNotWaitForTheNetwork() async throws {
        let c = center(.none)
        app.active = person("p1")
        let id = try #require(c.add(TitleRef(id: "tt1", type: "movie", name: "Film"), video: nil, videoId: "tt1", source: source("http://127.0.0.1:1/film.mkv")))
        try await Task.sleep(for: .milliseconds(1700))
        #expect(c.isRunning(id))
        let out = Task { await c.stopAll() }
        try await until { !c.isRunning(id) }
        if c.isRunning(id) { c.cancel(id) }
        await out.value
    }

    /// Between "go on" and the first byte there is a wait of up to a second and a half.
    @Test(arguments: [false, true]) func stoppedWhileItIsLookedForItStaysStopped(deletes: Bool) async throws {
        let film = try await SlowFilm(), c = center()
        app.active = person("p1")
        let id = try #require(c.add(TitleRef(id: "tt1", type: "movie", name: "Film"), video: nil, videoId: "tt1", source: source(film.address)))
        try await until { (c[id]?.received ?? 0) > 0 }
        c.pause(id)
        try await until { !c.isRunning(id) }
        let got = try #require(c[id]?.received)
        c.usesMobileData = true
        defer { c.usesMobileData = false }
        c.begin(id)
        if deletes { try await c.delete(id) } else { c.pause(id) }
        try await until { !c.isRunning(id) }
        #expect(film.requests.count == 1)
        if deletes { #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["list.json"]) } else {
            #expect(c[id]?.status == .paused && c[id]?.received == got)
            c.resume(id)
            try await until { c[id]?.status == .done }
            wentOn(film)
        }
    }

    // MARK: A new address, a list that comes late

    @Test func anAddressThatRanOutIsAskedForAnewAndTheFilmIsWhole() async throws {
        let old = try await SlowFilm(.init(status: 410)), new = try await SlowFilm(.init(pause: .zero)), web = try await addon(stream(new.address, "Film")), c = center()
        app.active = person("p1")
        var s = AddonStream(addonId: "ember", addonName: "Ember"), h = AddonStream.BehaviorHints()
        h.filename = "Film.1080p.mkv"
        s.url = old.address; s.title = "Film 1080p"; s.behaviorHints = h
        let id = try #require(c.add(TitleRef(id: "tt1", type: "movie", name: "Film"), video: nil, videoId: "tt1", source: StreamParser.parse(s)))
        try await until { c[id]?.status == .done || c[id]?.status == .error }
        #expect(c[id]?.status == .done && c[id]?.source.url == new.address)
        #expect(old.requests.count == 1 && new.requests == [0] && !web.requests.isEmpty)
        #expect(try Data(contentsOf: try #require(c[id]).file) == SlowFilm.bytes(0, 4 << 20))
    }

    /// Started by the system before the phone was unlocked: the list is there, but not to be read.
    @Test func aListThatIsLockedIsNotWrittenOver() async throws {
        let film = try await SlowFilm(.init(pause: .zero)), first = center()
        app.active = person("p1")
        let id = try #require(first.add(TitleRef(id: "tt1", type: "movie", name: "Film"), video: nil, videoId: "tt1", source: source(film.address)))
        try await until { first[id]?.status == .done }
        let list = folder.appending(path: "list.json").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: list)
        let c = center()
        #expect(c.all.isEmpty && c.host.shut)
        let other = try #require(c.add(TitleRef(id: "tt2", type: "movie", name: "Other"), video: nil, videoId: "tt2", source: source(film.address)))
        try await until { c[other]?.status == .done }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: list)
        c.readAgain()
        #expect(Set(c.items.map(\.id)) == [id, other])
        // Nor is what came meanwhile taken for something no download stands for.
        #expect(c.items.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        #expect(Set(center().items.map(\.id)) == [id, other])
    }

    /// Whose they were nobody knows: the one the account belongs to sees them, and can delete them.
    @Test func whatAnUnreadableListLeftIsDeletedByTheAccountsOwn() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, text) in [("list.json", "[{"), ("film.mkv", "0123456789")] { try Data(text.utf8).write(to: folder.appending(path: name)) }
        let c = center()
        for who in [person("p2"), person("p3", main: true, kid: true), nil] {
            app.active = who
            #expect(c.left.isEmpty && c.bytes == 0)
        }
        app.active = person("p1", main: true)
        let film = try #require(c.left.first)
        #expect(c.left.count == 1 && film.name == "film.mkv" && c.bytes == 10)
        app.active = person("p2")
        try await c.host.delete(film)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "film.mkv").path))
        app.active = person("p1", main: true)
        try await c.host.delete(film)
        #expect(c.left.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0 != "list.json" } == [])
    }

    /// Half a film is left of a list that made no sense: the same film asked for anew doesn't go on from it, nor lose its own.
    @Test func halfAFilmNoListKnowsIsNobodyElsesBeginning() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["list.json", "film.mkv.part"] { try Data("[{".utf8).write(to: folder.appending(path: name)) }
        let film = try await SlowFilm(.init(size: 64 << 20)), c = center(), title = TitleRef(id: "tt1", type: "movie", name: "Film")
        app.active = person("p1", main: true)
        let left = try #require(c.left.first)
        #expect(left.name == "film.mkv" && left.files.map(\.lastPathComponent) == ["film.mkv.part"])
        let first = try #require(c.add(title, video: nil, videoId: "tt1", source: source(film.address)))
        let name = try #require(c[first]?.file)
        try await c.delete(first)
        try Data("half".utf8).write(to: PhoneFetcher.note(name))
        let second = try #require(c.add(title, video: nil, videoId: "tt1", source: source(film.address)))
        #expect(c[second]?.file != name && c[second]?.file.lastPathComponent.contains("(2)") == true)
        try await c.delete(second)
        #expect(try Data(contentsOf: PhoneFetcher.note(name)) == Data("half".utf8))
        // One that stands for it since the page was read, and rests.
        try FileManager.default.removeItem(at: folder.appending(path: "film.mkv.part"))
        let own = try #require(c.add(title, video: nil, videoId: "tt1", source: source(film.address), to: folder.appending(path: "film.mkv")))
        try await until { (c[own]?.received ?? 0) > 0 }
        c.pause(own)
        try await until { !c.isRunning(own) }
        let part = folder.appending(path: "film.mkv.part")
        try #require(FileManager.default.fileExists(atPath: part.path))
        try await c.host.delete(left)
        #expect(FileManager.default.fileExists(atPath: part.path) && c.left.map(\.name) == [name.lastPathComponent])
        try await c.delete(own)
    }

    /// The system went on with it while the app was closed, and at the start nobody is signed in.
    @Test func whatStillRunsAtASignedOutStartIsStopped() async throws {
        let film = try await SlowFilm(.init(size: 64 << 20)), c = center(), file = folder.appending(path: "film.mkv")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #require(app.phase == .signIn)
        let steps = c.host.phone.start(.init(id: "1", url: film.address, destination: file))
        var last: Downloads.Progress?
        for try await step in steps {
            last = step
            if case .received = step, !c.resting { c.follow(app); try await until { c.resting } }
        }
        guard case .cancelled(let got) = last else { Issue.record("went on: \(String(describing: last))"); return }
        // It goes on from there once somebody is in again.
        #expect(got > 0 && FileManager.default.fileExists(atPath: file.path + ".part"))
        await c.leave()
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
