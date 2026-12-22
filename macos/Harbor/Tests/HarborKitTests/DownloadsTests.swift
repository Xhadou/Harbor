import Foundation
import Testing
@testable import HarborKit

struct DownloadsTests {
    private func item(_ id: String, title: String = "tt1", season: Int? = nil, episode: Int? = nil, status: DownloadItem.Status = .done, at: Int = 0) -> DownloadItem {
        var s = AddonStream(addonId: "a", addonName: "A")
        s.url = "http://host/\(id).mp4"
        var d = DownloadItem(id: id, titleId: title, type: season == nil ? "movie" : "series", name: "T", videoId: id, source: .init(s), path: "/x/\(id).mp4", startedAt: at)
        d.season = season; d.episode = episode; d.status = status
        return d
    }

    @Test func filesAreNamedAsInTheReleasedApp() {
        #expect(DownloadName.file(title: "Heat: Part 1", releaseInfo: "1995", season: nil, episode: nil, label: nil, ext: "mkv") == "Heat Part 1 (1995).mkv")
        #expect(DownloadName.file(title: "Show", releaseInfo: "2008-2013", season: 1, episode: 2, label: "1080p  WEB-DL", ext: "mp4") == "Show - S01E02 [1080p WEB-DL].mp4")
        #expect(DownloadName.file(title: "a/b\u{0}..", releaseInfo: nil, season: nil, episode: nil, label: "", ext: "mkv") == "ab.mkv")
        #expect(DownloadName.file(title: "../..", releaseInfo: nil, season: nil, episode: nil, label: nil, ext: "mkv") == "video.mkv")
    }

    @Test func theKindOfFileComesFromTheLinkThenTheName() {
        var s = AddonStream(addonId: "a", addonName: "A")
        s.url = "https://host/film.MP4?token=1"
        #expect(DownloadName.ext(of: .init(s)) == "mp4")
        s.url = "https://host/play/123"
        #expect(DownloadName.ext(of: .init(s)) == "mkv")
        s.behaviorHints = .init()
        s.behaviorHints?.filename = "Film.webm"
        #expect(DownloadName.ext(of: .init(s)) == "webm")
    }

    @Test func aTakenNameGetsANumber() {
        let file = URL(filePath: "/x/Film (1995).mkv")
        #expect(DownloadName.free(file) { _ in false } == file)
        #expect(DownloadName.free(file) { ["Film (1995).mkv", "Film (1995) (2).mkv"].contains($0.lastPathComponent) }.lastPathComponent == "Film (1995) (3).mkv")
    }

    @Test func episodesStandTogetherAndWhatRunsComesFirst() {
        let groups = DownloadGroup.of([
            item("film", title: "m", at: 9),
            item("e2", title: "s", season: 1, episode: 2, at: 1),
            item("e1", title: "s", season: 1, episode: 1, status: .paused, at: 2),
            item("bad", title: "n", status: .error, at: 3),
        ])
        #expect(groups.map(\.id) == ["s", "bad", "film"])
        #expect(groups[0].items.map(\.id) == ["e1", "e2"])
    }

    @Test func cancelledOnesAreOnlyInTheirOwnList() {
        let d = item("a", status: .canceled)
        #expect(DownloadFilter.allCases.filter { $0.matches(d) } == [.canceled])
        #expect(DownloadFilter.allCases.filter { $0.matches(item("b", status: .interrupted)) } == [.all, .issues])
    }

    @Test func afterARestartNothingRuns() {
        #expect(item("a", status: .downloading).afterRestart.status == .interrupted)
        #expect(item("a", status: .paused).afterRestart.status == .paused)
        var d = item("a", status: .paused)
        d.source.needsHeaders = true
        #expect(d.afterRestart.status == .interrupted)
        #expect(item("a").afterRestart.status == .done)
    }

    @Test func aTorrentCanBeAskedForAgain() throws {
        var s = AddonStream(addonId: "a", addonName: "A")
        s.infoHash = "ABCDEF0123456789ABCDEF0123456789ABCDEF01"
        s.fileIdx = 3
        s.sources = ["tracker:udp://t"]
        var d = item("t")
        d.source = .init(s)
        let back = try JSONDecoder().decode(DownloadItem.self, from: JSONEncoder().encode(d))
        #expect(back == d)
        #expect(back.source.stream.infoHash == s.infoHash && back.source.stream.fileIdx == 3 && back.source.stream.sources == s.sources)
    }

    @Test func theDockShowsAllOfItTogether() {
        #expect(DownloadProgress.of([item("a")]) == nil)
        var a = item("a", status: .downloading), b = item("b", status: .paused)
        #expect(DownloadProgress.of([a, b]) == .init(paused: false, ratio: nil))
        a.total = 100; a.received = 50; b.total = 300; b.received = 50
        #expect(DownloadProgress.of([a, b]) == .init(paused: false, ratio: 0.25))
        #expect(DownloadProgress.of([b])?.paused == true)
    }

    @Test func sizesAndSpeeds() {
        #expect(DownloadText.size(0) == "" && DownloadText.size(2048) == "2 KB" && DownloadText.size(5 << 20) == "5 MB" && DownloadText.size(3 << 29) == "1.50 GB")
        #expect(DownloadText.speed(1536 * 1024) == "1.5 MB/s" && DownloadText.speed(0) == "")
    }
}
