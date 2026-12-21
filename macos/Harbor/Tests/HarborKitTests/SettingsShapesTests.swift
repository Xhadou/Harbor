import Foundation
import Testing
@testable import HarborKit

/// What Settings writes is what the released Mac and TV apps read, and the other way round.
struct SettingsShapesTests {
    private func round(_ doc: JSON.Object?) throws -> JSON.Object? {
        try JSON(parsing: JSON.object(doc ?? [:]).serialized).object
    }

    // MARK: Shortcuts

    @Test func shortcutsKeepOtherAppsEntries() throws {
        var s: JSON.Object = ["hotkeys": ["openSearch": "ctrl+k", "playerMute": "u"], "later": 1]
        s["hotkeys"] = .object(Hotkeys.setting(s, "playerFullscreen", to: "shift+g"))
        s = try #require(try round(s))
        #expect(s["hotkeys"]?["openSearch"] == "ctrl+k" && s["hotkeys"]?["playerFullscreen"] == "shift+g" && s["later"] == 1)
        let picked = Hotkeys.picked(s)
        #expect(Hotkeys.action("u", picked) == "playerMute" && Hotkeys.action("m", picked) == nil)
        #expect(Hotkeys.action("shift+g", picked) == "playerFullscreen" && Hotkeys.action("f", picked) == nil)
        #expect(Hotkeys.setting(s, "playerFullscreen", to: "f")["playerFullscreen"] == nil, "the default isn't stored")
        #expect(Hotkeys.setting(s, "playerMute", to: nil)["playerMute"] == nil)
    }

    @Test func aKeyTakenByAnotherActionLeavesItsOwn() {
        let picked = ["playerMute": "f"]
        #expect(Hotkeys.action("f", picked) == "playerMute")
        #expect(Hotkeys.binding(Hotkeys.all.first { $0.id == "playerFullscreen" }!, picked) == "")
        #expect(Hotkeys.action("shift+ArrowUp", [:]) == "playerVolumeUp")
        #expect(Hotkeys.action("shift+ArrowLeft", [:]) == "playerSeekBackShort")
        #expect(Hotkeys.action("Space", [:]) == "playerPlayPause")
        #expect(Hotkeys.name(" ", control: false, shift: false, option: false, command: false) == "Space")
        #expect(Hotkeys.name("K", control: true, shift: true, option: false, command: false) == "ctrl+shift+k")
    }

    // MARK: Stream filters

    @Test func filtersRoundTrip() throws {
        let old: JSON.Object = ["customStreamFilters": [["id": "a", "name": "Small", "maxSizeGb": 4, "badge": "gold"]], "activeStreamFilterId": "a"]
        var f = try #require(CustomStreamFilters.saved(old).first)
        #expect(f.maxSizeGb == 4 && CustomStreamFilters.active(old)?.id == "a")
        f.resolution = ["1080p"]
        f.maxSizeGb = 2.5
        let after = try #require(try round(applied(old, CustomStreamFilters.saving(f, in: old))))
        let doc = after["customStreamFilters"]?.array?[0]
        #expect(doc?["badge"] == "gold" && doc?["resolution"] == ["1080p"] && doc?["maxSizeGb"]?.double == 2.5)
        #expect(CustomStreamFilters.saved(after) == [CustomStreamFilter(id: "a", name: "Small", resolution: ["1080p"], source: [], codec: [], audio: [], requireHdr: false, cachedOnly: false, minSeeders: nil, maxSizeGb: 2.5)])
        let none = applied(after, CustomStreamFilters.removing("a", in: after))
        #expect(none["customStreamFilters"] == [] && none["activeStreamFilterId"] == .null)
    }

    @Test func anEmptyFilterIsNeverInUse() {
        let s: JSON.Object = [:]
        let after = applied(s, CustomStreamFilters.saving(CustomStreamFilter(id: "x", name: "Any"), in: s))
        #expect(after["activeStreamFilterId"] == .null && CustomStreamFilters.active(after) == nil && CustomStreamFilters.saved(after).count == 1)
    }

    @Test func streamPriorityRoundTrips() throws {
        let list = [StreamPriorityList.Entry(key: "one", name: "One"), .init(key: "host:two.example", name: "Two")]
        let doc = try #require(try round(["streamPriority": StreamPriorityList.json(list)]))
        #expect(StreamPriorityList.read(doc) == list)
    }

    // MARK: Home

    @Test func homeKeepsWhatItDoesNotKnow() throws {
        let doc: JSON.Object = ["order": ["b", "gone", "a"], "hidden": ["c"], "numerals": ["a": true], "hero": "b"]
        #expect(HomeArrangement(doc).ordered(["a", "b", "c"]) == ["b", "a", "c"])
        var next = HomeArrangement.move(doc, "a", by: -1, among: ["a", "b", "c"])
        next = HomeArrangement.hide(next, "b", true)
        next = HomeArrangement.hide(next, "c", false)
        next = try #require(try round(HomeArrangement.rename(next, "a", " Mine ")))
        let home = HomeArrangement(next)
        #expect(home.ordered(["a", "b", "c"]) == ["a", "b", "c"] && home.hidden == ["b"] && home.renamed == ["a": "Mine"])
        #expect(next["numerals"] == ["a": true] && next["hero"] == "b")
        #expect(HomeArrangement(HomeArrangement.rename(next, "a", " ")).renamed.isEmpty)
    }

    // MARK: Picture and sound

    @Test func tuningBecomesMpvOptions() {
        let t = VideoTuning(settings: ["mpvHwdec": "off", "mpvQuality": "performance", "mpvTweaks": ["gamma": "12", "unknown": "x", "tone-mapping": "hable"],
                                       "mpvBufferSize": "small", "mpvExtraOptions": "# note\n--gamma=3\nscale = \"spline36\"\ncache-on-disk=yes\nscript=x.lua\nfs"], memory: 16 << 30)
        #expect(t.hwdec == "no")
        let o = Dictionary(t.options, uniquingKeysWith: { _, b in b })
        #expect(o["gamma"] == "3" && o["scale"] == "spline36" && o["fs"] == "yes" && o["tone-mapping"] == "hable" && o["cache-secs"] == "60")
        #expect(o["unknown"] == nil && o["cache-on-disk"] == nil && o["script"] == nil)
        #expect(t.options.filter { $0.0 == "gamma" }.count == 1, "the typed line stands alone")
        #expect(VideoTuning(settings: nil).options.isEmpty && VideoTuning(settings: nil).hwdec == "videotoolbox")
    }

    @Test func soundBecomesMpvProperties() {
        let p = Dictionary(SoundLook(settings: ["audioNormalize": true, "audioProfile": "night", "mpvDownmixStereo": true, "audioDevice": "coreaudio/x"]).properties, uniquingKeysWith: { a, _ in a })
        #expect(p["af"]?.hasPrefix("lavfi=[acompressor") == true && p["af"]?.contains("dynaudnorm") == true)
        #expect(p["audio-channels"] == "stereo" && p["audio-device"] == "coreaudio/x")
        #expect(SoundLook(settings: nil).properties.map(\.1) == ["", "auto-safe", "auto"])
    }

    @Test func subtitleFontAndOverride() {
        let look = SubtitleLook(settings: ["subFontFamily": "rounded", "subAssOverride": "font"])
        let p = Dictionary(look.properties, uniquingKeysWith: { a, _ in a })
        #expect(p["sub-font"] == "Fredoka" && p["sub-ass-override"] == "yes" && p["sub-ass-style-overrides"] == "FontName=Fredoka")
        #expect(SubtitleLook(settings: ["subFontFamily": "custom:1", "customFonts": [["id": "1", "family": "Mine"]]]).font == "Mine")
        #expect(SubtitleLook(settings: ["subAssOverride": "nonsense"]).own == "no")
    }

    // MARK: Tracks

    @Test func trackRules() {
        let r = TrackRules(settings: ["trackBlockWords": [" Commentary ", ""], "secondarySubLang": "German", "subSecondaryPlacement": "bottom"])
        #expect(r.allowed(["Main", "Director's commentary"], name: { $0 }) == ["Main"])
        #expect(r.allowed(["Commentary"], name: { $0 }) == ["Commentary"], "never nothing at all")
        #expect(r.secondLanguage == "de" && r.secondPosition(main: 88) == 80)
        #expect(TrackRules(settings: ["secondarySubLang": ""]).secondLanguage == nil)
        #expect(TrackRules(settings: [:]).secondPosition(main: 88) == 0)
        #expect(TrackRules.isPicture(codec: "hdmv_pgs_subtitle") && !TrackRules.isPicture(codec: "subrip"))
    }

    @Test func pictureLabels() {
        #expect(PictureLabel.resolution(width: 3840, height: 1600) == "4K" && PictureLabel.resolution(width: 0, height: 0) == nil)
        #expect(PictureLabel.hdr(gamma: "pq", format: "DV+HDR10") == "DV" && PictureLabel.hdr(gamma: "bt.1886", format: "DV") == nil)
        #expect(PictureLabel.hdr(gamma: "hlg", format: nil) == "HDR" && PictureLabel.audio(codec: "eac3", channels: 6)?.hasPrefix("Dolby Digital+") == true)
    }
}

/// The source settings, over an addon's answer.
struct StreamChoicesTests {
    private let one = Addon(base: "https://one.example.invalid", name: "One", resources: [.init(name: "stream", types: nil, prefixes: ["tt"])], id: "one")
    private let two = Addon(base: "https://two.example.invalid", name: "Two", resources: [.init(name: "stream", types: nil, prefixes: ["tt"])], id: "two")
    private let clock = StreamClock(now: Date(timeIntervalSince1970: 1_700_000_000), year: 2023, timeZone: .gmt)
    private let film = StreamChoices.Asked(type: "movie", id: "tt1", name: "Harbour Lights", year: 2020)

    private func stream(_ file: String, _ path: String) -> String { #"{"name":"x","title":"\#(file)","url":"https://x/\#(path)"}"# }

    private var http: StubHTTP {
        StubHTTP { r in
            r.url.contains("one.")
                ? HTTPResponse(200, "{\"streams\":[\(self.stream("Harbour.Lights.2020.720p.WEB-DL.x264.GERMAN", "a")),\(self.stream("Another.Film.2020.1080p.WEB-DL", "b"))]}")
                : HTTPResponse(200, "{\"streams\":[\(self.stream("Harbour.Lights.2020.1080p.WEB-DL.x265", "c"))]}")
        }
    }

    private func ranked(_ settings: JSON.Object) async -> [String] {
        let choices = StreamChoices(settings: settings)
        let streams = await AddonClient(http: http).addonStreams([one, two], type: "movie", id: "tt1", choices: choices)
        return RankedSources.rank(streams, for: film, choices: choices, clock: clock).compactMap { $0.parsed.stream.url?.suffix(1) }.map(String.init)
    }

    @Test func strictDropsAnotherFilmAndOffKeepsIt() async {
        #expect(await ranked([:]) == ["a", "c"])
        #expect(await ranked(["streamFilterLevel": "off"]) == ["a", "b", "c"])
    }

    @Test func orderIsTheAddonsOrTheScore() async {
        #expect(await ranked(["streamSort": "harbor"]) == ["c", "a"])
        #expect(await ranked(["streamPriority": [["key": "two", "name": "Two"], ["key": "one", "name": "One"]]]) == ["c", "a"])
    }

    @Test func aFilterNarrowsUnlessNothingMatches() async {
        func filter(_ f: JSON.Object) -> JSON.Object { ["customStreamFilters": [.object(f.setting([("id", "f"), ("name", "F")]))], "activeStreamFilterId": "f"] }
        #expect(await ranked(filter(["resolution": ["1080p"]])) == ["c"])
        #expect(await ranked(filter(["resolution": ["4K"]])) == ["a", "c"])
    }

    @Test func onlyMyLanguages() async {
        #expect(await ranked(["requirePreferredLanguage": true, "preferredLanguages": ["French"]]) == ["c"])
        #expect(await ranked(["requirePreferredLanguage": false, "preferredLanguages": ["French"]]).count == 2)
        #expect(StreamChoices.speaks(["Multi"], ["French"]) && StreamChoices.speaks([], ["French"]) && !StreamChoices.speaks(["German"], ["French"]))
    }

    @Test func waitIsHeldWithinReason() {
        #expect(StreamChoices(settings: ["addonTimeoutSec": 1]).addonTimeout == 8)
        #expect(StreamChoices(settings: ["addonTimeoutSec": 900]).addonTimeout == 120)
        #expect(StreamChoices(settings: nil).addonTimeout == 30)
    }
}
