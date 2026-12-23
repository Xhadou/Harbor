import Foundation
import Testing
@testable import HarborKit

struct DownloadRulesTests {
    private func item(_ id: String = "a", title: String = "tt1", season: Int? = nil, status: DownloadItem.Status = .downloading, received: Int64 = 0, total: Int64? = nil) -> DownloadItem {
        var d = DownloadItem(id: id, titleId: title, type: season == nil ? "movie" : "series", name: "T", videoId: id, source: .init(AddonStream(addonId: "a", addonName: "A")), path: "/x/\(id).mp4", startedAt: 0)
        d.season = season; d.episode = season.map { _ in 1 }; d.status = status; d.received = received; d.total = total
        return d
    }

    /// The answers are compactEta's and formatTooltip's own.
    @Test func timeLeftIsSaidAsInTheReleasedApp() {
        for (got, total, speed, list, tip) in [
            (0, 1000, 50, "20s left", "0% · 50 B/s · 20s left · click to cancel"),
            (500_000_000, 1_500_000_000, 3_000_000, "6m left", "33% · 2.9 MB/s · 6m left · click to cancel"),
            (1_000_000, 9_000_000_000, 1_200_000, "2h 5m left", "0% · 1.1 MB/s · 2h 5m left · click to cancel"),
            (1_000_000, 7_400_000_000, 2_050_000, "1h 1m left", "0% · 2.0 MB/s · 1h left · click to cancel"),
            (999, 1000, 5000, "1s left", "100% · 4.9 KB/s · 0s left · click to cancel"),
            (40_000_000, nil, 0, nil, "38.1 MB · click to cancel"),
            (1_200_000_000, 1_200_000_000, 1_000_000, "1s left", "100% · 976.6 KB/s · click to cancel"),
        ] as [(Int64, Int64?, Double, String?, String)] {
            let d = item(received: got, total: total)
            #expect(DownloadText.leftInFull(d, speed: speed, up: true) == list)
            #expect(DownloadText.tip(d, speed: speed) == tip)
        }
        #expect(DownloadText.tip(item(status: .paused, received: 1, total: 4), speed: 9) == "25% · Paused · click to cancel")
    }

    @Test func aBatchSpeaksOnlyWhenSomethingWentOtherwise() {
        #expect(DownloadBatch(done: 3).message == nil)
        #expect(DownloadBatch(done: 2, skipped: 1).message == "2 completed, 0 failed, 1 changed or unavailable.")
        #expect(DownloadBatch(done: 1, failed: [.init(name: "Heat", why: "In use")]).message == "1 completed, 1 failed, 0 changed or unavailable.\nHeat: In use")
    }

    @Test func aShowsWholeListLeavesOutFilmsAndTheCancelled() {
        let all = [item("1", season: 1, status: .done), item("2", season: 1), item("3", season: 1, status: .canceled), item("4", title: "tt2", season: 1), item("5")]
        #expect(DownloadGroup.whole("tt1", of: all, under: .active).map(\.id) == ["1", "2"])
        #expect(DownloadGroup.whole("tt1", of: all, under: .canceled).map(\.id) == ["3"])
    }

    @Test func deadMarksAndShelvesCanBeForgotten() {
        let store = MemoryStore(), dead = DeadSources(store)
        var s = AddonStream(addonId: "a", addonName: "A"); s.url = "http://host/1.mkv"
        dead.mark(s, reason: "load-failed")
        #expect(dead.count == 1 && dead.list.has(s))
        dead.clearAll()
        #expect(dead.count == 0 && !dead.list.has(s))
    }
}
