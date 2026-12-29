import Foundation
import Testing
@testable import HarborKit

struct ChannelSearchTests {
    private func list(_ id: String, _ channels: [LiveChannel], kind: String = "m3u") -> (source: PlaylistSource, playlist: LivePlaylist) {
        let s = PlaylistSource(.object(["id": .string(id), "name": .string("List \(id)"), "url": .string("http://127.0.0.1/\(id)"), "kind": .string(kind)]))!
        return (s, LivePlaylist(s, channels: channels, now: 0))
    }
    private func ch(_ n: String, group: String? = nil, url: String? = nil) -> LiveChannel { LiveChannel(id: n, name: n, group: group, url: url ?? "http://127.0.0.1/\(n)") }

    @Test func nameOrGroupOncePerAddress() {
        let a = list("a", [ch("World News"), ch("Films", group: "News and more"), ch("Sport")])
        let b = list("b", [ch("News again", url: "http://127.0.0.1/World News"), ch("Local news")])
        let hits = ChannelSearch.find("  NEWS ", in: [a, b])
        #expect(hits.map(\.channel.name) == ["World News", "Films", "Local news"])
        #expect(hits.map(\.note) == ["List a", "News and more · List a", "List b"])
    }

    @Test func leavesOutGuidesShortWordsAndTheRest() {
        let many = (0..<20).map { ch("Channel \($0)") }
        #expect(ChannelSearch.find("ch", in: [list("a", many)]).count == ChannelSearch.limit)
        #expect(ChannelSearch.find("c", in: [list("a", many)]).isEmpty)
        #expect(ChannelSearch.find("channel", in: [list("g", many, kind: "epg")]).isEmpty)
    }

    @Test func arabicWithOtherLetters() {
        #expect(ChannelSearch.find("احمد", in: [list("a", [ch("قناة أَحمد")])]).count == 1)
    }
}
