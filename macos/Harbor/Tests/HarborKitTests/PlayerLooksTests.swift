import Foundation
import Testing
@testable import HarborKit

@Suite struct SeekLookTests {
    @Test func theReleasedDefaults() {
        let l = SeekLook(settings: nil)
        #expect(l.bar == .flat && l.dot == .circle && l.height == 6 && l.color.isEmpty && l.fill && l.fillOpacity == 0.35 && l.dotOnHover && l.dotSize == 16)
        #expect(!l.showsDot(hovered: false, dragged: false) && l.showsDot(hovered: true, dragged: false))
        #expect(l.height(hovered: true, dragged: false) == 8 && l.height(hovered: true, dragged: true) == 10 && l.dotSize(hovered: false, dragged: true) == 22)
    }

    @Test func keepsWithinBounds() {
        let l = SeekLook(settings: ["seekBarStyle": "rainbow", "seekDotShape": "square", "seekBarHeight": 90, "seekDotSize": 500, "seekBarFillOpacity": 0])
        #expect(l.bar == .rainbow && l.height == 14 && l.dotSize == 64 && l.fillOpacity == 0.05)
        #expect(SeekLook(settings: ["seekDotShape": "image", "seekDotSize": 500]).dotSize == 200)
        // Without a picture there is nothing to draw.
        #expect(SeekLook(settings: ["seekBarStyle": "image"]).bar == .flat)
        #expect(SeekLook(settings: ["seekBarStyle": "image", "seekBarImage": "data:image/png;base64,AA=="]).bar == .image)
        #expect(!SeekLook(settings: ["seekDotShape": "hidden", "seekDotHover": false]).showsDot(hovered: true, dragged: true))
    }

    @Test func picturesAsText() {
        let made = DataImage.address(Data([1, 2, 3]), type: "image/png")
        #expect(DataImage.data(made) == Data([1, 2, 3]))
        #expect(DataImage.data("data:image/svg+xml,%3Csvg%2F%3E") == Data("<svg/>".utf8))
        #expect(DataImage.data("https://a.example/x.png") == nil && DataImage.data("data:text/html,x") == nil)
        let clean = DataImage.cleanSVG(#"<svg onload="x()"><script>y()</script><a href="javascript:z()"/><path d="M0"/></svg>"#)
        #expect(clean == #"<svg><a/><path d="M0"/></svg>"#)
    }
}

@Suite struct SeekrTests {
    private static let vtt = """
        WEBVTT

        00:10.000 --> 00:20.000
        a.jpg?s=1#xywh=160,0,160,90

        00:00:00.000 --> 00:00:10.000
        a.jpg?s=1#xywh=0,0,160,90

        00:00:30.000 --> 00:00:40.000
        https://cdn.example/b.jpg#xywh=0,90,160,90

        00:00:50.000 --> 00:00:60.000
        no picture
        """

    @Test func asksOnlyForWhatItCouldKnow() {
        #expect(SeekrTrack.query(ids: ["tt0111161"], isSeries: false, season: nil, episode: nil, duration: 60.4) == "duration_ms=60400&imdb_id=tt0111161")
        #expect(SeekrTrack.query(ids: ["tmdb:tv:55", "tt9:1:2"], isSeries: true, season: 1, episode: 2, duration: 1) == "duration_ms=1000&show_imdb_id=tt9&season=1&episode=2")
        #expect(SeekrTrack.query(ids: ["tmdb:tv:55"], isSeries: true, season: 1, episode: 2, duration: 1) == "duration_ms=1000&show_tmdb_id=55&season=1&episode=2")
        #expect(SeekrTrack.query(ids: ["tt9"], isSeries: true, season: nil, episode: nil, duration: 1) == nil)
        #expect(SeekrTrack.query(ids: ["kitsu:7"], isSeries: false, season: nil, episode: nil, duration: 1) == nil)
        #expect(SeekrTrack.query(ids: ["tt9"], isSeries: false, season: nil, episode: nil, duration: 0) == nil)
    }

    @Test func thePictureOfATime() {
        let cues = SeekrTrack.parse(Self.vtt, base: URL(string: "https://api.seekr.tv/v/film.vtt?sig=2"))
        #expect(cues.count == 3)
        let t = SeekrTrack(cues: cues, scale: 1)
        #expect(t.tile(at: 3) == .init(url: "https://api.seekr.tv/v/a.jpg?s=1", x: 0, y: 0, w: 160, h: 90))
        #expect(t.tile(at: 10)?.x == 160 && t.tile(at: 25) == nil && t.tile(at: 35)?.url == "https://cdn.example/b.jpg" && t.tile(at: 900)?.y == 90)
        #expect(SeekrTrack(cues: cues, scale: 2).tile(at: 30)?.x == 160)
    }

    @Test func theKeyGoesToSeekrAlone() async throws {
        let http = StubHTTP { r in
            r.url.contains("/sprites?") ? .init(status: 200, body: Data(#"{"vtt_url":"https://files.example/film.vtt","scale":1.5}"#.utf8)) : .init(status: 200, body: Data(Self.vtt.utf8))
        }
        let track = try #require(await SeekrTrack.load("duration_ms=1", key: "k", http: http))
        #expect(track.scale == 1.5 && track.cues.count == 3)
        #expect(http.sent.count == 2 && http.sent[0].headers["X-API-Key"] == "k" && http.sent[1].headers["X-API-Key"] == nil)
        let plain = StubHTTP { _ in .init(status: 200, body: Data(#"{"vtt_url":"http://files.example/film.vtt"}"#.utf8)) }
        #expect(await SeekrTrack.load("duration_ms=1", key: "k", http: plain) == nil && plain.sent.count == 1)
    }
}

@Suite struct SpeedMeterTests {
    @Test func theFirstMomentsDontCount() {
        var m = SpeedMeter()
        for i in 1...25 { m.add(1_000_000, at: Double(i) * 0.1) }
        // 1.2 to 2.5 s: fourteen megabytes in 1.3 s.
        guard case .speed(let mbps) = m.result else { Issue.record("no speed"); return }
        #expect(abs(mbps - 86.15) < 0.1)
        #expect(m.now(at: 1) == nil && m.now(at: 2) != nil && !m.isOver(at: 7.9) && m.isOver(at: 8))
    }

    @Test func whatStopsIt() {
        var few = SpeedMeter(); few.add(1000, at: 2); few.add(1000, at: 4)
        #expect(few.result == .failed(.tooLittle))
        var limited = SpeedMeter(); limited.refused(429); limited.refused(nil)
        #expect(limited.result == .failed(.limited) && limited.isOver(at: 0))
        var lost = SpeedMeter(); lost.refused(nil)
        #expect(lost.result == .failed(.network))
        #expect(SpeedMeter.rest(after: .speed(1)) == 90 && SpeedMeter.rest(after: .failed(.limited)) == 300 && SpeedMeter.rest(after: .failed(.network)) == 0)
        #expect(SpeedMeter.text(1234) == "1.23 Gbps" && SpeedMeter.text(340.4) == "340 Mbps" && SpeedMeter.text(24.26) == "24.3 Mbps")
    }

    @Test func theCapReachesTheRanking() {
        #expect(StreamChoices(settings: [:]).bandwidth == nil && StreamChoices(settings: ["bandwidthMbps": 0]).bandwidth == nil && StreamChoices(settings: ["bandwidthMbps": 25]).bandwidth == 25)
    }
}

@Suite struct ClockLookTests {
    @Test func offUntilAskedFor() {
        let l = ClockLook(settings: nil)
        #expect(!l.on && l.end && !l.windowed && l.size == 13 && l.style == .glass)
        #expect(ClockLook(settings: ["fullscreenClockSizePx": 90, "fullscreenClockStyle": "x"]).size == 24)
    }

    @Test func theHoursChosen() {
        let at = Date(timeIntervalSince1970: 20 * 3600 + 5 * 60 + 9), zone = TimeZone(identifier: "UTC")!, us = Locale(identifier: "en_US"), de = Locale(identifier: "de_DE")
        func text(_ s: JSON.Object, _ l: Locale) -> String { ClockLook(settings: s).text(at, locale: l, timeZone: zone).replacing("\u{202f}", with: " ") }
        #expect(text([:], us) == "8:05 PM" && text([:], de) == "20:05")
        #expect(text(["fullscreenClockFormat": "24h"], us) == "20:05")
        #expect(text(["fullscreenClockFormat": "12h"], de).contains("8:05"))
        #expect(text(["fullscreenClockShowSeconds": true], de) == "20:05:09")
    }

    @Test func whenItEnds() {
        let now = Date(timeIntervalSince1970: 0)
        #expect(ClockLook.end(from: now, duration: 100, position: 40, speed: 2) == Date(timeIntervalSince1970: 30))
        #expect(ClockLook.end(from: now, duration: 0, position: 0, speed: 1) == nil && ClockLook.end(from: now, duration: 9, position: 9, speed: 1) == nil)
    }
}

@Suite struct LayoutProfilesTests {
    private let png = "data:image/png;base64,AAAA"

    @Test func theFirstChangeMakesOne() throws {
        var p = LayoutProfiles(json: nil)
        try p.keep(.standard, first: "My layout")
        #expect(p.list.isEmpty && p.layout(.standard) == .standard)
        var l = PlayerLayout.standard; l.timeFormat = .remaining
        try p.keep(l, first: "My layout")
        #expect(p.list.map(\.name) == ["My layout"] && p.layout(.standard) == l && p.layout(.stremio) == .standard(.stremio))
        l.setIcon(.play, "paused", png)
        try p.keep(l, first: "My layout")
        #expect(p.list.count == 1)
        let again = LayoutProfiles(json: p.json)
        #expect(again == p && again.layout(.standard).icon(.play, "paused") == png && again.layout(.standard).icon(.play, "playing") == nil)
    }

    @Test func namesPicksAndRemoval() throws {
        var p = LayoutProfiles(json: nil)
        try p.add("One", .standard); try p.add("one", .standard); try p.add(" ", .standard); try p.add("One", .standard(.stremio))
        #expect(p.of(.standard).map(\.name) == ["One", "one (2)", "Untitled"] && p.of(.stremio).map(\.name) == ["One"])
        let first = p.list[0].id
        p.pick(first)
        #expect(p.current(.standard)?.id == first && p.current(.stremio)?.name == "One")
        p.rename(first, to: "ONE"); #expect(p.list[0].name == "ONE")
        p.rename(first, to: "Untitled"); #expect(p.list[0].name == "Untitled (2)")
        p.remove(first)
        #expect(p.current(.standard)?.name == "one (2)")
    }

    @Test func whatOnlyTheReleasedAppKnowsStays() throws {
        let kept = try JSON(parsing: """
            {"profiles":[{"id":"x","name":"X","themeId":"default","createdAt":1,"config":{"controls":[{"id":"play-pause","slot":"bottom-left","order":0,"variant":"large"},{"id":"draw-toggle","slot":"bottom-right","order":40}],
              "panels":{"corner":"sharp"},"customIcons":{"draw-toggle":"\(png)","play-pause":"\(png)","back":"https://a.example/x.png"},"options":{"timeFormat":"remaining","later":1}}},
              {"id":"p","name":"P","themeId":"plex","config":{"controls":[]}}],"active":{"default":"x","plex":"p"}}
            """)
        var p = LayoutProfiles(json: kept)
        var l = p.layout(.standard)
        #expect(l.timeFormat == .remaining && l.slot(of: .play) == .bottomLeft && l.icon(.play, "paused") == png && l.icon(.back) == nil)
        l.volumeStyle = .stepper
        try p.keep(l, first: "")
        let config = p.json["profiles"]?[0]?["config"], controls = config?["controls"]?.array ?? []
        #expect(controls.contains { $0["id"]?.string == "draw-toggle" } && controls.first { $0["id"]?.string == "play-pause" }?["variant"]?.string == "large")
        #expect(config?["panels"]?["corner"]?.string == "sharp" && config?["options"]?["later"]?.double == 1 && config?["options"]?["volumeStyle"]?.string == "stepper")
        #expect(config?["customIcons"]?["draw-toggle"]?.string == png && config?["customIcons"]?["back"] == nil)
    }

    @Test func asAFile() throws {
        var p = LayoutProfiles(json: nil)
        var l = PlayerLayout.standard(.stremio); l.timeFormat = .elapsedOnly
        try p.add("Den / TV", l)
        let file = try #require(p.export(p.list[0].id))
        #expect(LayoutProfiles.fileName(p.list[0]) == "harbor-stremio-Den-TV.json")
        var other = LayoutProfiles(json: nil)
        #expect(try other.take(file, unnamed: "Imported") == .stremio && other.layout(.stremio) == l && other.list[0].name == "Den / TV")
        #expect(throws: LayoutProfiles.Fault.notJSON) { try other.take("{", unnamed: "") }
        #expect(throws: LayoutProfiles.Fault.notALayout) { try other.take("[]", unnamed: "") }
        #expect(throws: LayoutProfiles.Fault.noConfig) { try other.take(#"{"harborProfileVersion":1}"#, unnamed: "") }
        #expect(throws: LayoutProfiles.Fault.version("2")) { try other.take(#"{"harborProfileVersion":2,"config":{}}"#, unnamed: "") }
        // Something that isn't a picture doesn't come in with a file.
        _ = try other.take(#"{"harborProfileVersion":1,"config":{"controls":[],"customIcons":{"back":"javascript:x"}}}"#, unnamed: "Imported")
        #expect(other.list.last?.name == "Imported" && other.json["profiles"]?[1]?["config"]?["customIcons"] == nil)
    }

    @Test func tooManyPicturesAreRefusedWhole() throws {
        var p = LayoutProfiles(json: nil), l = PlayerLayout.standard
        l.setIcon(.back, nil, "data:image/png;base64," + String(repeating: "A", count: 2_500_000))
        #expect(throws: LayoutProfiles.Fault.self) { try p.keep(l, first: "My layout") }
        #expect(p.list.isEmpty)
    }

    @Test func stremiosOrder() {
        let l = PlayerLayout.standard(.stremio)
        #expect(l[.bottomLeft].first == .play && l[.topRight].first == .fullScreen && l.slot(of: .more) == .bottomRight)
        #expect(PlayerLayout(json: l.json, style: .stremio) == l)
    }
}
