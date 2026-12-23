import CoreGraphics
import Foundation
@testable import HarborKit
import Testing

@Suite struct MultiviewTests {
    private let size = CGSize(width: 1012, height: 612)

    @Test func layouts() {
        var p = MultiviewPlan()
        #expect(p.layout == .four)
        #expect(MultiviewLayout.allCases.map(\.count) == [1, 2, 2, 3, 4])
        let f = p.frames(in: size)
        // Down the left, then down the right, as the released app numbers them.
        #expect(f.tiles == [CGRect(x: 0, y: 0, width: 500, height: 300), CGRect(x: 0, y: 312, width: 500, height: 300), CGRect(x: 512, y: 0, width: 500, height: 300), CGRect(x: 512, y: 312, width: 500, height: 300)])
        #expect(f.corner == CGPoint(x: 506, y: 306))
        #expect(p.next(from: 0, dx: 1, dy: 0) == 2 && p.next(from: 2, dx: 0, dy: 1) == 3 && p.next(from: 1, dx: -1, dy: 0) == nil && p.next(from: 3, dx: -1, dy: 0) == 1)
        for l in MultiviewLayout.allCases {
            p.layout = l
            for s in [size, CGSize(width: 5, height: 5), .zero] {
                let t = p.frames(in: s).tiles
                #expect(t.count == l.count && t.allSatisfy { $0.width >= 0 && $0.height >= 0 && $0.maxX <= max(s.width, 24) && $0.maxY <= max(s.height, 24) })
            }
        }
    }

    @Test func linesKeepTheirBounds() {
        let store = MemoryStore()
        store.set("2v", for: "harbor.multiview.layout")
        store.set("90", for: "harbor.multiview.split")
        store.set("nonsense", for: "harbor.multiview.split-row")
        store.set("12", for: "harbor.multiview.split3b")
        var p = MultiviewPlan(store)
        #expect(p.layout == .stacked && p[.split] == 72 && p[.row] == 50 && p[.row2] == 50 && p[.first] == 33.3 && p[.second] == 25)
        p[.row] = 40; p[.row2] = 61
        p.alignRows()
        #expect(p[.row] == 50.5 && p[.row2] == 50.5)
        p.layout = .three
        p.save(store)
        #expect(store.string("harbor.multiview.layout") == "3" && store.string("harbor.multiview.split-row") == "50.5" && store.string("harbor.multiview.split") == "72")
        #expect(MultiviewPlan(store) == p)
    }

    @Test func soundMovesOn() {
        #expect(MultiviewPlan.soundAfterClosing(0, sound: 0, filled: [false, false, true, true]) == 2)
        #expect(MultiviewPlan.soundAfterClosing(1, sound: 1, filled: [false, false, false, false]) == 0)
        #expect(MultiviewPlan.soundAfterClosing(1, sound: 3, filled: [true, false, true, true]) == 3)
        #expect(MultiviewPlan.soundAfterClosing(1, sound: -1, filled: [true, false, true, true]) == -1)
    }

    @Test func pool() {
        func p(_ id: String, _ c: [(String, String?, String)]) -> LivePlaylist {
            LivePlaylist(id: id, name: id, url: "", channels: c.map { LiveChannel(id: "\(id)::\($0.2)", name: $0.0, group: $0.1, url: $0.2) }, groups: [], fetchedAt: 0)
        }
        let made = ChannelPool([p("a", [("One", "FR| News", "http://x/1.ts"), ("Film", "Movies", "http://x/movie/1.mp4")]), p("b", [("Uno", "US| News", "http://x/2.ts"), ("One again", nil, "http://x/1.ts")])],
                               relevance: GroupRelevance(region: "US", languages: ["English"]))
        #expect(made.all.channels.map(\.name) == ["Uno", "One"])
        #expect(made.each.map { $0.channels.map(\.name) } == [["One"], ["Uno", "One again"]])
        #expect(made.shelf("b").groups == ["US| News"])
        #expect(made.shelf("gone").channels.count == 2)
        #expect(made.all.find(group: nil, only: nil, query: " fr ").map(\.name) == ["One"])
        #expect(made.all.find(group: "US| News", only: nil, query: "").map(\.name) == ["Uno"])
        #expect(made.all.find(group: nil, only: ["b::http://x/2.ts"], query: "").map(\.name) == ["Uno"])
    }
}

@Suite struct VodPlaceTests {
    @Test func placesAreKeptApart() {
        let store = MemoryStore(), a = LiveShelf(store: store, profile: "a"), b = LiveShelf(store: store, profile: "b")
        a.save(places: ["vod:x": VodPlace(ms: 60_000, of: 600_000, at: 5), "vod:y": VodPlace(ms: 550_000, of: 600_000, at: 9)])
        #expect(a.places["vod:x"]?.resumeMs == 60_000 && a.places["vod:y"]?.resumeMs == nil && a.places["vod:y"]?.isSeen == true)
        #expect(b.places.isEmpty)
        a.save(places: Dictionary(uniqueKeysWithValues: (0..<1_200).map { ("v\($0)", VodPlace(ms: 9_000, of: 90_000, at: $0)) }))
        #expect(a.places.count == LiveShelf.maxPlaces && a.places["v1199"] != nil && a.places["v0"] == nil)
        LiveShelf.forget(profile: "a", in: store)
        #expect(a.places.isEmpty)
    }

    @Test func episodeNames() {
        let s = VodSeries(id: "vod:series:p:x", title: "Harbor Nights", episodes: [])
        #expect(s.name(of: VodEpisode(season: 1, episode: 2, title: "harbor nights", url: "http://x/2.mp4")) == nil)
        #expect(s.name(of: VodEpisode(season: 1, episode: 2, title: "The Fog", url: "http://x/2.mp4")) == "The Fog")
        #expect(s.name(of: VodEpisode(season: 1, episode: 0, title: "Harbor Nights", url: "http://x/0.mp4")) == "Harbor Nights")
    }

    @Test func search() {
        func ch(_ n: String, _ u: String) -> LiveChannel { LiveChannel(id: "p::\(u)", name: n, group: "Movies", url: "http://x/movie/\(u).mp4") }
        let l = VodLibrary([ch("Night Trains (2020)", "1"), ch("The Harbor (2019)", "2"), ch("مدرسة", "3")], playlistId: "p"), n = VodLibrary.Names(l)
        #expect(l.films("harb", n).map(\.title) == ["The Harbor"])
        #expect(l.films(" ", n).count == 3)
        #expect(l.films("مدرسه", n).count == 1)
        #expect(l.films("nothing", n).isEmpty)
    }
}
