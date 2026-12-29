import Foundation
import Testing
@testable import HarborKit

@Suite struct StreamSetupTests {
    private func value(_ o: [(String, String)], _ k: String) -> String? { o.last { $0.0 == k }?.1 }

    @Test func headersGoToMpvEscaped() {
        let h = StreamSetup.http(["User-Agent": "Box/1", "Referer": "https://a.b/?x=1,2", "X-Path": #"a\b"#, "Bad": "a\r\nX: 1"])
        #expect(h.userAgent == "Box/1")
        #expect(h.fields == [#"Referer: https://a.b/?x=1\,2"#, #"X-Path: a\\b"#])
        #expect(StreamSetup.http([:]).userAgent == StreamSetup.userAgent)
    }

    @Test func localServersMayThinkForMinutes() {
        for u in ["http://localhost:1/a", "http://127.0.0.1/a", "http://[::1]:80/", "http://10.1.2.3/", "http://192.168.0.9:8096/x", "http://172.16.0.1/", "http://172.31.0.1/"] {
            #expect(StreamSetup.isLocalNetwork(u), "\(u)")
        }
        for u in ["https://10.example.com/", "http://172.32.0.1/", "http://192.169.0.1/", "https://a.b/?u=http://localhost", "/Users/a/film.mkv"] {
            #expect(!StreamSetup.isLocalNetwork(u), "\(u)")
        }
        #expect(value(StreamSetup.options(.init(url: "http://127.0.0.1:1/a")), "network-timeout") == "600")
        #expect(value(StreamSetup.options(.init(url: "https://a.b/a")), "network-timeout") == "20")
    }

    /// Every kind sets the same options the others set, so none of one film's is left for the next.
    @Test func nothingOfTheLastFilmStays() {
        let usual = Set(StreamSetup.options(.init(url: "https://a/")).map(\.0))
        let high = StreamSetup.options(.init(url: "https://a/", highBitrate: true))
        #expect(Set(high.map(\.0)) == usual)
        #expect(value(high, "demuxer-max-bytes") == "256MiB" && value(high, "cache-secs") == "45")
        let live = StreamSetup.options(.init(url: "https://a/", live: true, highBitrate: true))
        #expect(usual.isSubset(of: Set(live.map(\.0))))
        #expect(value(live, "demuxer-lavf-o") == "http_seekable=0,http_persistent=0" && value(live, "network-timeout") == "60")
        #expect(value(StreamSetup.options(.init(url: "https://a/")), "http-header-fields") == "")
    }

    private func stream(_ json: String) throws -> AddonStream { AddonStream(json: try JSON(parsing: json)) }

    @Test func aTorrentIsReadFromItsHashAndTrackers() throws {
        let hash = String(repeating: "aB", count: 20)
        let s = try stream(#"{"infoHash":"\#(hash)","fileIdx":3,"sources":["tracker:udp://t:1/a","dht:\#(hash)","https://t/b"]}"#)
        let t = try #require(TorrentSource(s))
        #expect(t.trackers == ["udp://t:1/a", "https://t/b"])
        #expect(t.magnet == "magnet:?xt=urn:btih:\(hash.lowercased())")
        #expect(s.sourceKey == "torrent:\(hash.lowercased())/3")
        #expect(TorrentSource(try stream(#"{"infoHash":"\#(hash)","url":"https://a/b.mkv"}"#)) == nil)
        #expect(TorrentSource(try stream(#"{"infoHash":"nothex"}"#)) == nil)
        #expect(try stream(#"{"externalUrl":"https://a"}"#).sourceKey == nil)
        #expect(try stream(#"{"url":"magnet:?x"}"#).sourceKey == nil)
        #expect(try stream(#"{"ytId":"abc"}"#).sourceKey == "youtube:abc")
    }

    @Test func theEpisodeAskedForIsTheOnePlayed() {
        let files = [TorrentSource.File(index: 0, path: "Show.S01E01.mkv", length: 900), .init(index: 1, path: "Show.S01E02.mkv", length: 800), .init(index: 2, path: "sample.txt", length: 9)]
        let none = TorrentSource(infoHash: "a")
        #expect(none.pick(files, episode: EpisodeHint(season: 1, episode: 2)) == 1)
        #expect(none.pick(files, episode: nil) == 0)
        // The addon pointed at another episode's file.
        #expect(TorrentSource(infoHash: "a", fileIdx: 0).pick(files, episode: EpisodeHint(season: 1, episode: 2)) == 1)
        #expect(TorrentSource(infoHash: "a", fileIdx: 0).pick(files, episode: EpisodeHint(season: 1, episode: 1)) == 0)
    }

    @Test func torrentsAreOffUntilSwitchedOn() throws {
        #expect(!TorrentRules(settings: nil).enabled)
        #expect(!TorrentRules(settings: [:]).enabled)
        #expect(TorrentRules(settings: ["torrentsDisabled": false]).enabled)
        #expect(!TorrentRules(settings: ["torrentsDisabled": false, "directTorrentStream": false]).enabled)
        let raw = [#"{"name":"A\n1080p","title":"Film.2020.1080p.WEB-DL.x264 👤 1","infoHash":"\#(String(repeating: "1", count: 40))"}"#,
                   #"{"name":"B\n1080p","title":"Film.2020.1080p.WEB-DL.x264 👤 40","infoHash":"\#(String(repeating: "2", count: 40))"}"#].map { try! stream($0) }
        let clock = StreamClock(now: Date(timeIntervalSince1970: 0), year: 2026, timeZone: .gmt)
        #expect(RankedSources.rank(raw, type: "movie", clock: clock).isEmpty)
        let on = RankedSources.rank(raw, type: "movie", torrents: TorrentRules(enabled: true), clock: clock)
        #expect(on.compactMap(\.parsed.stream.infoHash) == [String(repeating: "2", count: 40)])
    }

    @Test func onlyKnownAddonsAreAskedForTheirRedirect() {
        #expect(StreamSetup.isRedirectCandidate("https://sooti.click/x", headers: [:]))
        #expect(!StreamSetup.isRedirectCandidate("https://sooti.click/x", headers: ["A": "b"]))
        #expect(!StreamSetup.isRedirectCandidate("https://sooti.click:8443/x", headers: [:]))
        #expect(!StreamSetup.isRedirectCandidate("https://sooti.click.evil.com/x", headers: [:]))
    }

    @Test func aFailedSourceIsTriedOtherWaysThenGivenUp() {
        func ways(_ refused: Int?, torrent: Bool = false, live: Bool = false) -> [SourceAttempt] {
            var out = [SourceAttempt.first]
            while let n = out.last!.next(local: false, torrent: torrent, live: live, hasEngine: true, refused: refused) { out.append(n) }
            return out
        }
        #expect(ways(nil) == [.first, .again, .proxied, .repacked])
        #expect(ways(404) == [.first, .again])
        #expect(ways(403) == [.first, .again, .proxied])
        #expect(ways(nil, torrent: true) == [.first, .again])
        #expect(SourceAttempt.first.next(local: true, torrent: false, live: false, hasEngine: true) == nil)
        #expect(endedEarly(positionSec: 100, durationSec: 1000) && !endedEarly(positionSec: 860, durationSec: 1000) && !endedEarly(positionSec: 5, durationSec: nil))
        #expect(endedEarly(positionSec: 860, durationSec: 1000, cameBack: true) && !endedEarly(positionSec: 990, durationSec: 1000, cameBack: true))
    }

    @Test func tuningComesFromTheSettings() {
        let t = MpvTuning(settings: ["mpvQuality": "performance", "mpvHwdec": "off", "mpvBufferSize": "large", "mpvDownmixStereo": true,
                                     "mpvTweaks": ["gamma": "5"],
                                     "mpvExtraOptions": "# note\n--deband-grain=8\nscript-opts=a=1\nlog-file=/x\nprofile fast\nfullscreen\nvo=gpu"],
                          memory: 8 << 30)
        #expect(value(t.perFile, "scale") == "bilinear" && value(t.perFile, "hwdec") == "no")
        // 1024 + 128 MiB fit in an eighth of 8 GB? They don't: scaled down together to 1024.
        #expect(value(t.perFile, "demuxer-max-bytes") == "910MiB" && value(t.perFile, "demuxer-max-back-bytes") == "114MiB")
        #expect(value(t.perFile, "audio-channels") == "stereo" && value(t.perFile, "gamma") == "5")
        #expect(value(t.perFile, "deband-grain") == "8" && value(t.perFile, "profile") == "fast" && value(t.perFile, "fullscreen") == "yes")
        #expect(value(t.atStart, "script-opts") == "a=1")
        #expect(!t.perFile.contains { ["log-file", "vo", "script-opts"].contains($0.0) })
        #expect(MpvTuning(settings: ["mpvQuality": "performance"], anime4k: true).perFile.allSatisfy { $0.1 != "bilinear" })
        #expect(MpvTuning(settings: nil).perFile.isEmpty && MpvTuning(settings: [:]).diskCache == nil)
    }

    @Test func theDiskCacheKeepsToItsLimit() throws {
        let c = try #require(MpvTuning(settings: ["playerDiskCache": true, "playerDiskCacheMaxGb": 8]).diskCache)
        #expect(c.maxBytes == 8 << 30 && c.folder.isEmpty)
        let o = MpvTuning.options(c, folder: "/c")
        #expect(Int64(value(o, "demuxer-max-bytes")!)! + Int64(value(o, "demuxer-max-back-bytes")!)! == c.maxBytes)
        #expect(MpvTuning(settings: ["playerDiskCache": true, "playerDiskCacheMaxGb": 0.1]).diskCache?.maxBytes == 512 << 20)
        #expect(MpvTuning(settings: ["playerDiskCache": true, "playerDiskCacheMaxGb": 900]).diskCache?.maxBytes == 100 << 30)
    }

    @Test func theCacheCanBeUnlimited() {
        #expect(TorrentStore(settings: nil).gigabytes == 20 && TorrentStore(settings: nil).folder == nil)
        #expect(TorrentStore(settings: ["streamCacheMaxGb": 0, "streamCacheDir": " "]).gigabytes == 0)
        #expect(TorrentStore(settings: ["streamCacheMaxGb": 0, "streamCacheDir": " "]).folder == nil)
    }

    @Test func theSyncReadoutStandsWhereItWasPut() {
        let usual = PlayerExtras(settings: nil).delayPlace
        #expect((usual.x, usual.y) == (0, 1) && usual.text == 13)
        let corner = PlayerExtras(settings: ["subOffsetIndicatorPosition": "top-left", "subOffsetIndicatorSize": "large"]).delayPlace
        #expect((corner.x, corner.y) == (-1, -1) && corner.text == 15)
        let side = PlayerExtras(settings: ["subOffsetIndicatorPosition": "center-right", "subOffsetIndicatorSize": "small"]).delayPlace
        #expect((side.x, side.y) == (1, 0) && side.text == 11.5)
    }

    @Test func everyShaderPackKnowsItsFiles() {
        for pack in ShaderPack.all {
            let files = ShaderFiles.whole(pack.id)
            #expect(!files.isEmpty && files.allSatisfy { $0.url.hasPrefix("https://") && $0.url.hasSuffix($0.name) }, "\(pack.id)")
        }
    }

    @Test func aRelayIsAskedOverHttp() async {
        let http = StubHTTP { r in HTTPResponse(status: r.url == "http://127.0.0.1:1/health" ? 200 : 404, body: Data()) }
        #expect(await RoomFailure.healthy("ws://127.0.0.1:1/", http: http))
    }
}
