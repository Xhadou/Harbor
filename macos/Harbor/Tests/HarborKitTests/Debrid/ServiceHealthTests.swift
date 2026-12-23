import Testing
@testable import HarborKit

struct ServiceHealthTests {
    private func parsed(_ name: String, _ words: String = "") -> ServiceHealth.Service {
        ServiceHealth.parse(.object(["name": .string(name), "description": .string(words)]), id: "x")
    }

    @Test func readsTheStateAndTheDays() {
        var s = parsed("🟢 Real-Debrid", "Days left: 120\nUsed 12%")
        #expect(s.status == .active && s.daysLeft == 120 && s.quotaUsedPercent == 12 && s.line == "🟢 Real-Debrid")
        s = parsed("TorBox", "5 days remaining")
        #expect(s.status == .expiring && s.daysLeft == 5)
        #expect(parsed("AllDebrid", "NOT PREMIUM, 40 days left").status == .expired)
        #expect(parsed("Premiumize", "4234 days left").daysLeft == nil)
        #expect(parsed("Something").status == .unknown)
        #expect(parsed("Premium until spring").status == .active)
    }

    @Test func asksTheAddonForEachService() async {
        let addon = Addon(base: "https://aiostatus.test/x", name: "AIOStatus", resources: [], id: "com.aiostatus")
        let http = StubHTTP { r in
            switch r.url.replacing("https://aiostatus.test/x/", with: "") {
            case "catalog/other/debridstatus_catalog.json": HTTPResponse(200, #"{"metas":[{"id":"ds:torbox","name":"TorBox"},{"id":"ds:easynews"},{"id":"ds:torbox"}]}"#)
            case "stream/other/ds%3Atorbox.json": HTTPResponse(200, #"{"streams":[{"name":"✅ TorBox","title":"30 days left"}]}"#)
            case "stream/other/ds%3Aeasynews.json": HTTPResponse(200, #"{"streams":[{"name":"⛔ Easynews"}]}"#)
            default: HTTPResponse(404, "")
            }
        }
        let h = await ServiceHealth.read([addon], http: http)
        #expect(h?.services.map(\.name) == ["easynews", "TorBox"])
        #expect(h?[.tb]?.daysLeft == 30 && h?.troubled == 1)
        #expect(await ServiceHealth.read([], http: http) == nil)
    }

    @Test func fallsBackToTheSourcesOfATitle() async {
        let addon = Addon(base: "https://aiostatus.test", name: "AIOStatus", resources: [], id: "com.aiostatus")
        let http = StubHTTP { r in
            r.url.hasSuffix("stream/movie/tt0111161.json") ? HTTPResponse(200, #"{"streams":[{"name":"Real-Debrid","title":"3 days left"},{"name":"hello"}]}"#) : HTTPResponse(404, "")
        }
        #expect(await ServiceHealth.read([addon], http: http)?.services == [.init(id: "ds:rd", name: "Real-Debrid", slug: .rd, status: .expiring, daysLeft: 3, line: "Real-Debrid")])
    }

    @Test func theTickedServices() {
        #expect(StreamingServices.isOn("netflix", nil) && !StreamingServices.isOn("mubi", nil))
        let one = StreamingServices.turned("mubi", nil)
        #expect(one["mubi"] == true && one["netflix"] == true && one["tubi"] == false)
        let kept = StreamingServices.turned("netflix", ["streaming": ["netflix": true, "own": true]])
        #expect(kept["netflix"] == false && kept["own"] == true)
    }
}
