import Foundation
import Testing
@testable import HarborKit

@Suite struct SourceSwitchTests {
    private func source(_ title: String, addon: String = "a", url: String? = nil, hash: Int? = nil, cached: Bool = false, langs: [String]? = nil) -> ScoredStream {
        var s = AddonStream(addonId: addon, addonName: addon.capitalized)
        s.addonUrl = "https://\(addon)"
        s.title = title
        s.url = url
        s.infoHash = hash.map { String(repeating: "\($0)", count: 40) }
        var p = StreamParser.parse(s)
        if cached { p.cached = [.rd: true] }
        if let langs { p.audioLanguages = langs }
        return ScoredStream(parsed: p, score: 0, reasons: [], tier: .p1080)
    }

    private var found: FoundSources {
        var f = FoundSources()
        f.all = [
            source("Film.2024.2160p.BluRay.REMUX.x265-A", hash: 1, cached: true, langs: ["English"]),
            source("Film.2024.1080p.WEB-DL.x264-B", addon: "b", url: "https://x/1.mkv", langs: ["German"]),
            source("Film.2024.1080p.WEB-DL.x264-C", addon: "b", hash: 2, langs: []),
            source("Film.2024.HDCAM.x264-D", addon: "b", hash: 3, langs: ["Multi"]),
            source("Buy it", addon: "watchhub", url: "https://shop/1", langs: ["French"]),
        ]
        f.flagged = [.init(source: source("Film.2024.1080p.exe", addon: "b", hash: 4), reason: "suspicious-extension:exe")]
        return f
    }

    private func names(_ l: SourceSwitch.Listing) -> [String] { l.rows.map { $0.source.parsed.stream.title!.suffix(1).description } }

    @Test func countsAndHidesWhatAsked() {
        var s = SourceSwitch()
        let all = s.list(found, playing: nil, languages: ["English"], services: true, sort: .default)
        #expect(names(all) == ["A", "B", "C", "D"])
        #expect(all.qualities.map(\.quality) == [.k4, .p1080, .sd, .cam])
        #expect(all.formats == [.init(value: "Remux", count: 1), .init(value: "WEB-DL", count: 2), .init(value: "CAM", count: 1)])
        #expect(all.addons.map(\.name) == ["B", "A", "Watchhub"])
        #expect(all.total == 5 && all.uncached == 2 && all.otherLanguages == 1 && all.flagged == 1)
        #expect(s.active(mode: "both") == 0 && s.active(mode: "p2p") == 1)

        s.cachedOnly = true
        #expect(names(s.list(found, playing: nil, languages: [], services: true, sort: .default)) == ["A", "B"])
        #expect(names(s.list(found, playing: nil, languages: [], services: false, sort: .default)) == ["A", "B", "C", "D"])
        s = SourceSwitch(languagesOnly: true)
        #expect(names(s.list(found, playing: nil, languages: ["English"], services: true, sort: .default)) == ["A", "C", "D"])
        #expect(s.active(mode: nil) == 1)
    }

    @Test func whatPlaysStandsFirstWhateverIsChosen() {
        var s = SourceSwitch()
        s.quality = .k4
        let l = s.list(found, playing: "https://x/1.mkv", languages: [], services: false, sort: .default)
        #expect(names(l) == ["B", "A"])
        #expect(l.rows.map(\.isPlaying) == [true, false])
    }

    @Test func flaggedComeLastWithTheirReason() {
        var s = SourceSwitch()
        s.showsFlagged = true
        let l = s.list(found, playing: nil, languages: [], services: false, sort: .default)
        #expect(l.rows.last?.reason == "suspicious-extension:exe")
        #expect(l.rows.dropLast().allSatisfy { $0.reason == nil })
    }

    @Test func aChoiceThatNamesNothingIsLetGo() {
        var s = SourceSwitch()
        s.quality = .telesync; s.format = "HDTV"; s.addon = "https://gone"
        #expect(names(s.list(found, playing: nil, languages: [], services: false, sort: .default)) == ["A", "B", "C", "D"])
        #expect(s.quality == nil && s.format == nil && s.addon == nil)
        // The shop is only there when it is asked for.
        s.addon = "https://watchhub"
        #expect(s.list(found, playing: nil, languages: [], services: false, sort: .default).rows.count == 1)
    }

    @Test func groupsByAddon() {
        let g = SourceSwitch.groups(found.all)
        #expect(g.map(\.name) == ["B", "A", "Watchhub"])
        #expect(g.map(\.instant) == [1, 1, 1])
        #expect(g[0].rows.count == 3)
    }

    @Test func marksLanguages() {
        #expect(LanguageMark.flag("German") == "🇩🇪" && LanguageMark.flag("Multi") == nil)
        #expect(LanguageMark.short(["English", "Japanese", "jp", "German"]) == "EN, JA, DE")
    }
}
