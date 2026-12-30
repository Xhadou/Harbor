import Foundation
import HarborEngine
@testable import HarborKit
import Testing
#if os(iOS)
@testable import HarborPhone
#else
@testable import HarborUI
#endif

extension Households {
    /// The book of what was fetched: whose titles are shown, what a download and a torrent count, and how it is kept.
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(3)))
    struct UsageDeskTests {
        private let house = Household()
        private let file = FileManager.default.temporaryDirectory.appending(path: "usage-\(UUID().uuidString).json")

        private func harbor(on p: Profile) async throws -> (AppModel, Loopback) {
            try? FileManager.default.removeItem(at: AppPaths.support.appending(path: "downloads.json"))
            let web = try await house.serve(), app = try await house.app(web, on: p)
            app.extras.usage.leave(); app.extras.storage.leave()
            return (app, web)
        }

        private func desk(_ app: AppModel, _ meter: Meter = Meter(), _ traffic: @escaping @MainActor () async -> [TorrentEngine.Traffic] = { [] }) -> UsageDesk { UsageDesk(app: app, meter: meter, file: file, traffic: traffic) }
        private func traffic(_ hash: String, _ r: Int, _ s: Int) -> TorrentEngine.Traffic {
            try! JSONDecoder().decode(TorrentEngine.Traffic.self, from: Data(#"{"infoHash":"\#(hash)","received":\#(r),"sent":\#(s)}"#.utf8))
        }
        private func request(_ id: String, url: String = "https://films.test/a.mkv") -> PlaybackRequest {
            var s = AddonStream(addonId: "a", addonName: "Ember"); s.name = "1080p"; s.url = url
            return PlaybackRequest(title: TitleRef(id: id, type: "movie", name: "Film \(id)", poster: "p"), meta: nil, videoId: id, source: StreamParser.parse(s), startMs: nil)
        }

        @Test func eachProfileSeesItsOwnTitlesAndTheDevicesSum() async throws {
            let me = house.me, (app, web) = try await harbor(on: me), meter = Meter(), usage = desk(app, meter)
            defer { _ = web }
            let l = usage.label(request("tt1"), OpenedSource(url: "https://films.test/a.mkv"))
            #expect(l.kind == .film && l.source == .address && l.use?.profile == me.syncId && l.use?.quality == "1080p" && l.use?.poster == "p")
            meter.add(.film, received: 5_000, seconds: 3_600, for: l.use)
            app.enter(house.other)
            try await house.until { app.phase == .main && app.active == house.other && app.libraryIsOurs && !app.homeLoading }
            meter.add(.film, received: 7_000, for: usage.label(request("tt2"), OpenedSource(url: "https://films.test/a.mkv")).use)
            await usage.gather()
            #expect(usage.sum(.today).received == 12_000 && usage.titles(.today).map(\.id) == ["tt2"])
            // Of a child it is kept that something was watched, not what.
            app.enter(house.child)
            try await house.until { app.phase == .main && app.active == house.child && app.libraryIsOurs && !app.homeLoading }
            #expect(usage.label(request("tt3"), OpenedSource(url: "https://films.test/a.mkv")).use == nil)
            #expect(!usage.mayBeSeen && usage.titles(.all).isEmpty)
            await usage.reset()
            #expect(usage.sum(.all).total == 0 && usage.since.map(Calendar.current.isDateInToday) == true)
        }

        @Test func itIsKeptAndADamagedOneIsBegunAnew() async throws {
            let (app, web) = try await harbor(on: house.me), meter = Meter(), usage = desk(app, meter)
            defer { _ = web }
            usage.flush()
            #expect(!FileManager.default.fileExists(atPath: file.path))
            meter.add(.other, received: 10, sent: 5)
            usage.flush()
            #expect(desk(app).book == usage.book && desk(app).sum(.all).total == 15)
            #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
            #expect(try URL(filePath: file.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
            try Data("[{".utf8).write(to: file)
            let again = desk(app)
            #expect(again.sum(.all).total == 0)
            meter.add(.other, received: 3)
            again.leave()
        }

        @Test func aTorrentIsCountedByItsEngineForWhatItIs() async throws {
            let me = house.me, (app, web) = try await harbor(on: me), meter = Meter()
            defer { _ = web }
            var now = [traffic("AAA", 100, 10), traffic("BBB", 40, 0)]
            let usage = desk(app, meter) { now }
            var d = DownloadItem(id: "d", titleId: "tt5", type: "movie", name: "Saved", videoId: "tt5", source: DownloadSource(AddonStream(addonId: "", addonName: "")), path: "/x", startedAt: 1)
            d.savedBy = me.syncId
            usage.saves("aaa", for: d)
            await usage.gather()
            #expect(usage.sum(.today).kinds == [.download: 110, .other: 40])
            now = [traffic("AAA", 150, 10), traffic("BBB", 40, 0)]
            let l = usage.label(request("tt6"), OpenedSource(url: "http://127.0.0.1:1/bbb/0", torrent: OpenTorrent(infoHash: "bbb", file: 0)))
            #expect(l.source == .engine)
            now = [traffic("AAA", 150, 10), traffic("BBB", 90, 5)]
            await usage.gather(); await usage.gather()
            #expect(usage.sum(.today).kinds == [.download: 160, .other: 40, .film: 55])
            #expect(Set(usage.titles(.today).map(\.id)) == ["tt5", "tt6"])
        }

        #if os(macOS)
        @Test func aDownloadIsCountedOnceHoweverOftenItGoesOn() async throws {
            let me = house.me, (app, web) = try await harbor(on: me), meter = Meter(), center = app.extras.downloads, fetcher = StandFetcher()
            defer { _ = web }
            center.host.stand = fetcher
            let usage = desk(app, meter)
            app.extras.usage = usage
            func add(_ id: String, _ url: String) throws -> String {
                var s = AddonStream(addonId: "a", addonName: "Ember"); s.url = url
                return try #require(center.add(TitleRef(id: id, type: "movie", name: id), video: nil, videoId: id, source: StreamParser.parse(s)))
            }
            func sum() async -> Int64 { await usage.gather(); return usage.sum(.today).kinds[.download] ?? 0 }
            let id = try add("tt7", "https://films.test/a.mkv")
            #expect(center[id]?.savedBy == me.syncId)
            try await house.until { fetcher.steps.count == 1 }
            fetcher.steps[0].yield(.started(resumed: 0, total: 1_000))
            for n in [100, 200, 300, 400] { fetcher.steps[0].yield(.received(Int64(n), total: 1_000)) }
            fetcher.steps[0].yield(.cancelled(450))
            center.pause(id)
            try await house.until { !center.isRunning(id) }
            #expect(await sum() == 450)
            // It goes on where it was.
            await center.goOn(id) { $0.resume }.value
            try await house.until { fetcher.steps.count == 2 }
            fetcher.steps[1].yield(.started(resumed: 450, total: 1_000))
            fetcher.steps[1].yield(.received(700, total: 1_000))
            fetcher.steps[1].yield(.cancelled(700))
            center.pause(id)
            try await house.until { !center.isRunning(id) }
            #expect(await sum() == 700)
            // The source can't go on: from the beginning again, which costs again.
            await center.goOn(id) { $0.resume }.value
            try await house.until { fetcher.steps.count == 3 }
            fetcher.steps[2].yield(.started(resumed: 0, total: 1_000))
            fetcher.steps[2].yield(.received(600, total: 1_000))
            fetcher.steps[2].yield(.finished(1_000))
            fetcher.steps[2].finish()
            try await house.until { center[id]?.status == .done }
            #expect(await sum() == 1_700)
            #expect(usage.titles(.today).map(\.id) == ["tt7"])

            // From a server at home it costs nothing.
            let home = try add("tt8", "http://192.168.1.4/b.mkv")
            try await house.until { fetcher.steps.count == 4 }
            fetcher.steps[3].yield(.started(resumed: 0, total: 500))
            fetcher.steps[3].yield(.finished(500))
            fetcher.steps[3].finish()
            try await house.until { center[home]?.status == .done }
            #expect(await sum() == 1_700 && center[home]?.atHome == true)
        }
        #endif

        @Test func theMobileLimitIsToldOnceAMonth() async throws {
            let (app, web) = try await harbor(on: house.me), meter = Meter(), usage = desk(app, meter)
            defer { _ = web }
            #expect(usage.limit == MobileLimit(gigabytes: nil) && usage.stops == nil && usage.news() == nil)
            usage.limit = MobileLimit(gigabytes: 1, then: .smaller)
            #expect(desk(app).limit == MobileLimit(gigabytes: 1, then: .smaller))
            meter.mobile = true
            meter.add(.film, received: 850_000_000)
            await usage.gather()
            #expect(usage.limitState == .near && usage.news() == .near && usage.news() == nil && usage.stops == nil)
            meter.add(.film, received: 200_000_000)
            await usage.gather()
            #expect(usage.mobile == 1_050_000_000 && usage.news() == .over && usage.news() == nil && usage.stops == .smaller)
            // On Wi-Fi it plays as ever.
            meter.mobile = false
            #expect(usage.stops == nil)
            usage.limit = MobileLimit(gigabytes: nil)
            #expect(usage.limitState == .off && app.store.string("usage.mobileLimitGb") == nil)
        }
    }
}
