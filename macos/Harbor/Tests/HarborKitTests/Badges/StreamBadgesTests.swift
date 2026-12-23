import Foundation
import Testing
@testable import HarborKit

@Suite struct StreamBadgesTests {
    @Test func aPackSwapsPicturesAndAddsRules() throws {
        var b = StreamBadges()
        let pack = """
        {"filters":[
          {"id":"1","name":"Dolby Vision","pattern":"dv","imageURL":"https://x/dv.png"},
          {"id":"2","name":"SeaDex","pattern":"(?i)(?-i:seadex)","tagColor":"#80112233","textColor":"#fff","borderColor":"#445566","tagStyle":"bordered"},
          {"id":"3","name":"Off","pattern":"x","isEnabled":false},
          {"id":"4","name":"Nothing"}]}
        """
        #expect(try b.take(pack) == .init(remapped: 1, rules: 1, skipped: 2))
        #expect(b.art("dv") == "https://x/dv.png" && b.changed == ["dv"])
        let r = try #require(b.rules.first)
        #expect(r.id == "nuvio-2" && r.fill == nil && r.line == "#445566" && r.ink == "#fff")
        #expect(b.matching("Some.SEADEX.release").map(\.name) == ["SeaDex"])
        // The same pack again replaces its own.
        _ = try b.take(pack)
        #expect(b.rules.count == 1)
        // What is shared reads back the same, here and in the released app's shape.
        var c = StreamBadges()
        #expect(try c.take(b.export) == .init(remapped: 1, rules: 1, skipped: 0))
        #expect(c == b && StreamBadges(b.text) == b)
        #expect(try JSON(parsing: b.export)["version"]?.int == 1)
    }

    @Test func handwrittenFilesAreMended() throws {
        var b = StreamBadges()
        #expect(try b.take("\u{feff}{\"filters\":[{\"name\":\"A\nB\",\n\"id\":\"1\"\n\"pattern\":\"a\"}]}").rules == 1)
        #expect(throws: StreamBadges.Failure.self) { try b.take("<html>") }
    }

    @Test func rulesAreReadAsTheReleasedAppReadsThem() throws {
        #expect(StreamBadges.expression("a(") == nil)
        #expect(StreamBadges.expression("(?s)a.b")?.firstMatch(in: "A\nB", range: NSRange(location: 0, length: 3)) != nil)
        var b = StreamBadges(#"{"rules":[{"id":"1","name":"N","pattern":"n","enabled":true,"later":5},{"broken":1}]}"#)
        #expect(b.rules.count == 1)
        b.rules[0].on = false
        #expect(b.text.contains("later") && b.matching("n").isEmpty)
        b.rules = (0..<9).map { .init(id: "\($0)", name: "\($0)", pattern: "x") }
        #expect(b.matching("x").count == 6)
        #expect(StreamBadges.color("#80112233") == "#11223380" && StreamBadges.color("var(--color-raised)") == nil)
    }

    @Test func theAppsOwnFactsHaveNames() {
        #expect(StreamBadges.alias(" DTS:X ") == "dts-x" && StreamBadges.alias("Blu-Ray") == "bluray" && StreamBadges.alias("SeaDex") == nil)
        func kinds(_ name: String) -> [String] {
            var s = AddonStream(addonId: "a", addonName: "A")
            s.name = name; s.infoHash = String(repeating: "a", count: 40); s.behaviorHints = .init(); s.behaviorHints?.videoSize = 40e9
            return StreamBadges.kinds(of: ScoredStream(parsed: StreamParser.parse(s), score: 0, reasons: [], tier: .k4))
        }
        #expect(kinds("Film.2024.2160p.UHD.BluRay.REMUX.DV.HDR.TrueHD.Atmos.7.1.x265-G") == ["4k-uhd", "remux", "hevc", "dv", "truehd"])
        #expect(kinds("Movie.2026.2160p.WEB-DL.DV.Atmos.x265-GROUP") == ["4k-uhd", "webdl", "hevc", "dv", "atmos"])
        #expect(kinds("Film 2024 HDCAM").first == "cam")
    }
}
