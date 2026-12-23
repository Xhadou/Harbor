import Foundation
import Testing
@testable import HarborKit

private let day = 86_400_000
private let now = ISODate.instantMs("2026-06-15T12:00:00.000Z")!

private func video(_ s: Int, _ e: Int, days: Int? = nil) -> Video {
    Video(id: "tt1:\(s):\(e)", season: s, episode: e, released: days.map { ISODate.instantText(now + $0 * day) })
}

private func torrent(_ title: String, hash: String = "a", group: String? = nil, addon: String = "A", score: Double = 0, held: [DebridSlug] = []) -> ScoredStream {
    var s = AddonStream(addonId: addon, addonName: addon)
    s.infoHash = String(repeating: hash, count: 40)
    s.name = addon
    s.title = title
    if let group { s.behaviorHints = .init(); s.behaviorHints?.bingeGroup = group }
    var p = StreamParser.parse(s)
    for d in held { p.cached[d] = true }
    return ScoredStream(parsed: p, score: score, reasons: [], tier: .p1080)
}

struct AutoSeriesTests {
    private func series(_ change: (inout AutoSeries) -> Void = { _ in }) -> AutoSeries {
        var s = AutoSeries(id: "tt1", title: "Show", addedAt: now - 10 * day)
        change(&s)
        return s
    }
    private let all = [video(1, 9, days: -40), video(2, 2, days: -2), video(2, 1, days: -9), video(0, 1, days: -1), video(2, 3, days: 5), video(2, 4)]

    @Test func takesWhatCameOutSinceItWasAdded() {
        #expect(series().due(all, now: now) { _ in false }.map(\.id) == ["tt1:2:1", "tt1:2:2"])
        #expect(series { $0.grabbedKeys = ["tt1:S2E1"] }.due(all, now: now) { _ in false }.map(\.id) == ["tt1:2:2"])
        #expect(series().due(all, now: now) { $0.episode == 2 }.map(\.id) == ["tt1:2:1"])
        #expect(AutoSeries.nextAir(all, now: now) == now + 5 * day)
        #expect(AutoSeries.nextAir([], now: now) == nil)
    }

    @Test func stopsWhereItWasTold() {
        let across = [video(1, 9, days: -8), video(2, 1, days: -3), video(2, 2, days: -2)]
        #expect(series { $0.stop = .seasonEnd }.due(across, now: now) { _ in false }.map(\.season) == [2, 2])
        var s = series { $0.stop = .init(.count, value: 2, from: 3); $0.grabbedCount = 4 }
        #expect(s.left == 1)
        #expect(s.due(across, now: now) { _ in false }.count == 1)
        s.took(across[0]); s.took(across[0])
        #expect(s.left == 0 && s.grabbedCount == 5 && s.lastGrabbed == "S1E9")
        #expect(s.due(across, now: now) { _ in false }.isEmpty)
        #expect(series().left == nil)
    }

    @Test func readsTheReleasedAppsList() throws {
        let text = #"""
        [{"id":"tmdb:tv:5","title":"Show","type":"series","addedAt":1,"allowP2p":true,"maxHeight":1080,"stop":{"kind":"count","value":3,"from":1},
          "lastCheckedAt":2,"lastGrabbed":"S1E2","grabbedCount":2,"grabbedKeys":["k"],"nextAirDate":9,"imdbId":"tt5","lastError":"no cached source yet"},
         {"id":"tt6","title":"Plain","addedAt":1,"stop":{"kind":"new"}}]
        """#
        let read = try JSONDecoder().decode([AutoSeries].self, from: Data(text.utf8))
        #expect(read[0].stop == .init(.count, value: 3, from: 1) && read[0].left == 2 && read[0].allowP2p && read[0].imdbId == "tt5")
        #expect(read[1].stop == .off && read[1].grabbedKeys.isEmpty && !read[1].allowP2p)
        #expect(try JSONDecoder().decode([AutoSeries].self, from: JSONEncoder().encode(read)) == read)
    }

    @Test func saysHowItStands() {
        #expect(AutoText.line(series(), checksAt: nil, now: now) == ["first check pending", "checks periodically"])
        let busy = series { $0.grabbedCount = 2; $0.lastGrabbed = "S2E1"; $0.lastCheckedAt = 1; $0.nextAirDate = now + 3 * day }
        #expect(AutoText.line(busy, checksAt: now + 5 * 3_600_000, now: now) == ["2 grabbed", "last S2E1", "next airs in 3d", "checks in 5h"])
        let full = series { $0.grabbedCount = 1; $0.stop = .init(.count, value: 1, from: 0); $0.nextAirDate = now + day }
        #expect(AutoText.line(full, checksAt: now, now: now) == ["1 grabbed", "limit reached"])
        #expect(AutoText.air(now + 30 * day, now: now) == "next airs in 4w")
        #expect(AutoText.stop(.after(1)) == "for 1 more episode" && AutoText.stop(.after(5)) == "for 5 more episodes")
    }
}

struct BestDownloadTests {
    @Test func takesHeldSourcesAndPeersOnlyWhenAllowed() {
        let list = [torrent("Show.S01E01.2160p.WEB-DL", hash: "a", score: 9, held: [.rd]), torrent("Show.S01E01.1080p.WEB-DL", hash: "b", score: 5),
                    torrent("Show.S01E01.1080p.BluRay", hash: "c", score: 7, held: [.rd]), torrent("Show.S01E01.720p", hash: "d", score: 1, held: [.tb])]
        func hashes(_ peers: Bool, _ height: Int?) -> [String] {
            BestDownload.candidates(list, services: [.rd], maxHeight: height, peers: peers).map { String($0.parsed.stream.infoHash!.prefix(1)) }
        }
        #expect(hashes(false, nil) == ["a", "c"])
        #expect(hashes(false, 1080) == ["c"])
        #expect(hashes(true, 1080) == ["c", "b", "d"])
    }

    @Test func leavesSamplesOut() {
        var s = torrent("Show.S01E01.1080p", held: [.rd])
        s.parsed.size = 5_000_000
        #expect(BestDownload.candidates([s], services: [.rd], peers: true).isEmpty)
        s.parsed.size = nil
        s.parsed.stream.behaviorHints = .init()
        s.parsed.stream.behaviorHints?.filename = "show-sample.mkv"
        #expect(BestDownload.candidates([s], services: [.rd], peers: true).isEmpty)
    }

    @Test func showsOfBothSourcesComeByTurns() {
        func m(_ id: String, _ name: String, _ year: String) -> Meta { Meta(id: id, type: "series", name: name, releaseInfo: year) }
        let out = Browsing.found([m("t1", "Dark", "2017"), m("t2", "Dark Winds", "2022")], [m("c1", " dark ", "2017–2020"), m("c2", "Dark Matter", "2024"), m("c3", "Darkness", "2002")])
        #expect(out.map(\.id) == ["t1", "t2", "c2", "c3"])
        #expect(Browsing.found((0..<20).map { m("t\($0)", "n\($0)", "2000") }, []).count == 8)
    }
}

struct SeasonPackTests {
    @Test func aPackIsATorrentOfTheSeason() {
        #expect(SeasonPack.isPack(torrent("Show.S02.COMPLETE.1080p.WEB-DL").parsed, season: 2))
        #expect(!SeasonPack.isPack(torrent("Show.S02.COMPLETE.1080p.WEB-DL").parsed, season: 1))
        #expect(!SeasonPack.isPack(torrent("Show.S02E01.1080p.WEB-DL").parsed, season: 2))
    }

    @Test func everyEpisodeGetsItsOwnFile() {
        let files = [TorrentSource.File(index: 0, path: "Show S02/info.nfo", length: 1), .init(index: 3, path: "Show S02/Show.S02E02.mkv", length: 9), .init(index: 1, path: "Show S02/Show.S02E01.mkv", length: 9)]
        let out = SeasonPack.files(files, for: [video(2, 1), video(2, 2), video(2, 3)])
        #expect(out.map(\.video.episode) == [1, 2] && out.map(\.file) == [1, 3])
    }

    @Test func onlyWhatIsMissingIsFetched() {
        func item(_ e: Int, _ status: DownloadItem.Status) -> DownloadItem {
            var d = DownloadItem(id: "\(e)", titleId: "tt1", type: "series", name: "Show", videoId: "tt1:2:\(e)", source: DownloadSource(AddonStream(addonId: "a", addonName: "A")), path: "/tmp/\(e).mkv", startedAt: 0)
            d.season = 2; d.episode = e; d.status = status
            return d
        }
        let all = (1...5).map { video(2, $0) }
        let items = [item(1, .done), item(2, .downloading), item(3, .error), item(4, .canceled)]
        #expect(SeasonPack.pending(all, title: "tt1", in: items).map(\.episode) == [3, 4, 5])
        #expect(SeasonPack.pending(all, title: "tt1", in: items) { _ in false }.map(\.episode) == [1, 3, 4, 5])
        #expect(SeasonPack.pending(all, title: "tt2", in: items).count == 5)
    }
}

struct ReleaseMarkTests {
    private let list = [torrent("Show.S01E02.2160p.WEB-DL-NTB", hash: "a", group: "x|2160p", addon: "One", score: 9),
                        torrent("Show.S01E02.1080p.WEB-DL-FLUX", hash: "b", group: "x|1080p", addon: "Two", score: 5),
                        torrent("Show.S01E03.1080p.WEB-DL-FLUX", hash: "c", group: "x|1080p", addon: "Two", score: 8)]
    private func pick(_ m: ReleaseMark?, _ e: Int = 2) -> String? { ReleaseMark.pick(list, like: m, season: 1, episode: e)?.parsed.stream.infoHash.map { String($0.prefix(1)) } }

    @Test func staysWithTheRelease() {
        #expect(pick(nil) == "a")
        #expect(pick(ReleaseMark(torrent("Show.S01E01.1080p.WEB-DL-FLUX", hash: "f", group: "x|1080p", addon: "Two").parsed)) == "b")
        #expect(pick(ReleaseMark(resolution: "1080p", bingeGroup: "other")) == nil)
        // Only an addon is known: that names no release.
        #expect(pick(ReleaseMark(addonId: "Two")) == "a")
        #expect(pick(nil, 3) == "c" && pick(nil, 4) == nil)
    }

    @Test func aPackHoldsTheNextEpisodeToo() {
        let pack = torrent("Show.S01.COMPLETE.1080p.WEB-DL-FLUX", hash: "e")
        #expect(ReleaseMark.pick([pack], like: ReleaseMark(pack.parsed), season: 1, episode: 7)?.parsed.stream.infoHash == pack.parsed.stream.infoHash)
    }

    @Test func aDownloadStoppedByHandStaysStopped() {
        var d = DownloadItem(id: "1", titleId: "tt1", type: "series", name: "Show", videoId: "v", source: DownloadSource(AddonStream(addonId: "a", addonName: "A")), path: "/tmp/1.mkv", startedAt: 0)
        #expect(!AheadStep.isStopped(d, since: 5) && !AheadStep.isStopped(nil, since: 0))
        d.status = .canceled; d.canceledAt = 10
        #expect(AheadStep.isStopped(d, since: 5) && !AheadStep.isStopped(d, since: 11))
    }
}
