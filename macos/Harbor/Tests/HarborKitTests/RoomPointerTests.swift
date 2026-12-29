import Testing
@testable import HarborKit

struct RoomPointerTests {
    private func p(_ from: String, _ page: String, visible: Bool = true) -> RoomPointer { RoomPointer(from: from, name: from, at: RoomPoint(x: 0.5, y: 0.5), visible: visible, page: page) }

    @Test func onlyTheOthersOnThisPageShow() {
        var all = RoomPointers()
        all.take(p("b", "home"), now: 0); all.take(p("a", "home"), now: 0); all.take(p("me", "home"), now: 0)
        all.take(p("c", "search"), now: 0); all.take(p("d", "home", visible: false), now: 0)
        #expect(all.shown(on: "home", except: "me").map(\.from) == ["a", "b"])
        all.take(p("a", "search"), now: 1000)
        #expect(all.shown(on: "home", except: "me").map(\.from) == ["b"])
        all.prune(keeping: ["a", "b", "me"], now: 6001)
        #expect(all.shown(on: "home", except: "me").isEmpty && all.shown(on: "search", except: "me").map(\.from) == ["a"])
    }

    @Test func readsWhatTheReleasedAppsSend() {
        let m = RoomPointer(["t": "cursor", "from": "x", "name": "Ann", "x": 1.4, "y": 0.25, "visible": true, "path": "meta:tt1"])
        #expect(m == RoomPointer(from: "x", name: "Ann", at: RoomPoint(x: 1, y: 0.25), visible: true, page: "meta:tt1"))
        #expect(RoomPointer(["from": "x", "x": 0.1]) == nil)
    }

    @Test func movesAreToldNowAndThenAndRestOnce() {
        var pace = PointerPace()
        #expect(pace.hidden && !pace.leaves())
        #expect(pace.moves(now: 0) && !pace.moves(now: 30) && pace.moves(now: 60))
        #expect(!pace.rests(now: 1500) && pace.rests(now: 1561) && !pace.rests(now: 3000))
        #expect(pace.moves(now: 4000) && pace.leaves() && pace.hidden)
    }
}
