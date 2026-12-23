import Foundation
import Testing
@testable import HarborKit

struct ServiceHealthTests {
    private func health(_ id: String, _ title: String) -> ServiceHealth { ServiceHealth(id: id, name: id, stream: ["name": "Status line", "title": .string(title)]) }

    @Test func readsWhatTheAddonWrites() {
        let a = health("torbox", "🟢 Active\nDays left: 84\n12% used")
        #expect(a.status == .active && a.daysLeft == 84 && a.quotaUsed == 12 && a.keyField == "tbKey" && a.line == "Status line")
        #expect(health("rd", "5 days remaining").status == .expiring)
        #expect(health("rd", "🔴 EXPIRED, 0 days left").status == .expired)
        #expect(health("rd", "9999 days left").daysLeft == nil)
        #expect(health("ds:real-debrid", "hello").status == .unknown)
        #expect(health("ds:real-debrid", "hello").keyField == "rdKey" && health("other", "").keyField == nil)
    }

    @Test func asksTheStatusAddonOnly() async {
        let addons: [JSON.Object] = [
            ["transportUrl": "http://127.0.0.1/films/manifest.json", "manifest": .object(["id": "a.films", "name": "Films"])],
            ["transportUrl": "http://127.0.0.1/status/manifest.json", "manifest": .object(["id": "com.aiostatus", "name": "AIOStatus", "catalogs": .array([.object(["type": "other", "id": "services"])])])],
        ]
        let http = StubHTTP { r in
            if r.url.hasSuffix("/status/catalog/other/services.json") { return HTTPResponse(200, #"{"metas":[{"id":"torbox","name":"TorBox"},{"id":"rd","name":"Real-Debrid"}]}"#) }
            if r.url.hasSuffix("/status/stream/other/torbox.json") { return HTTPResponse(200, #"{"streams":[{"name":"TorBox","title":"🟢 Active, 30 days left"}]}"#) }
            if r.url.hasSuffix("/status/stream/other/rd.json") { return HTTPResponse(200, #"{"streams":[{"name":"RD","title":"expiring 3 days left"}]}"#) }
            return HTTPResponse(404, "")
        }
        let r = await ServiceHealth.report(addons, http: http)
        #expect(r?.services.map(\.name) == ["Real-Debrid", "TorBox"])
        #expect(r?.services.map(\.status) == [.expiring, .active])
        #expect(await ServiceHealth.report([addons[0]], http: http) == nil)
    }

    @Test func streamingServicesKeepWhatTheyDontKnow() {
        let key = StreamingServices.all[0].key
        let on = StreamingServices.flipped(key, .object(["someday": true]))
        #expect(StreamingServices.on(key, .object(on)) && on["someday"] == true)
        #expect(!StreamingServices.on(key, .object(StreamingServices.flipped(key, .object(on)))))
    }

    @Test func shortcutsOutsideThePlayerCanBeChangedAndPutBack() {
        #expect(Hotkeys.everything.count == Set(Hotkeys.everything.map(\.id)).count)
        #expect(Hotkeys.app.map(\.standard) == ["/", "ctrl+s"])
    }
}
