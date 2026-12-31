import Testing
@testable import HarborKit

struct LastSourceTests {
    private func stream(_ url: String?, addon: String = "torrentio", group: String? = nil) -> Stream {
        Stream(name: "1080p", detail: "file", url: url, infoHash: nil, addon: addon, bingeGroup: group)
    }

    @Test func theSameLinkCarriesOn() {
        let list = [stream("a"), stream("b")]
        #expect(resumePick(list, LastSource(videoId: "tt1", url: "b", addon: "torrentio", bingeGroup: nil))?.url == "b")
    }

    @Test func theSameLinkWinsOverTheSameRelease() {
        let list = [stream("a", group: "g"), stream("b")]
        #expect(resumePick(list, LastSource(videoId: "tt1", url: "b", addon: "torrentio", bingeGroup: "g"))?.url == "b")
    }

    @Test func theNextEpisodeKeepsToTheRelease() {
        let list = [stream("x", group: "4k"), stream("y", group: "1080")]
        #expect(resumePick(list, LastSource(videoId: "tt1:1:1", url: "old", addon: "torrentio", bingeGroup: "1080"))?.url == "y")
    }

    @Test func anotherAddonsReleaseWithTheSameNameIsNotTheSame() {
        let list = [stream("x", addon: "other", group: "1080")]
        #expect(resumePick(list, LastSource(videoId: "tt1:1:1", url: "old", addon: "torrentio", bingeGroup: "1080")) == nil)
    }

    @Test func aSourceNoLongerOfferedLeavesTheChoiceToTheList() {
        #expect(resumePick([stream("a"), stream("b")], LastSource(videoId: "tt1", url: "gone", addon: "torrentio", bingeGroup: nil)) == nil)
    }

    @Test func aStreamThatCannotPlayIsNeverPicked() {
        #expect(resumePick([stream(nil, group: "g")], LastSource(videoId: "tt1", url: "gone", addon: "torrentio", bingeGroup: "g")) == nil)
    }

    @Test func nothingRememberedNothingPicked() {
        #expect(resumePick([stream("a")], nil) == nil)
    }

    private func marks(_ list: [Stream], _ last: LastSource?, _ video: String) -> [String?] {
        list.indices.map { lastPlayedMark($0, in: list, last: last, videoId: video) }
    }

    @Test func theSourceLastPlayedSaysSo() {
        let list = [stream("a", group: "g"), stream("b", group: "h")]
        #expect(marks(list, LastSource(videoId: "tt1", url: "b", addon: "torrentio", bingeGroup: "h"), "tt1") == [nil, "LAST PLAYED"])
        // Its link has changed since: the same release of the same video is still it.
        #expect(marks(list, LastSource(videoId: "tt1", url: "old", addon: "torrentio", bingeGroup: "g"), "tt1") == ["LAST PLAYED", nil])
    }

    @Test func anotherEpisodeMarksTheReleaseOnce() {
        let list = [stream("a", group: "g"), stream("b", group: "g")]
        #expect(marks(list, LastSource(videoId: "tt1:1:1", url: "old", addon: "torrentio", bingeGroup: "g"), "tt1:1:2") == ["SAME RELEASE AS LAST TIME", nil])
    }

    @Test func nothingRememberedNothingMarked() {
        #expect(marks([stream("a"), stream("b")], nil, "tt1") == [nil, nil])
    }

    @Test func twoAlikeStreamsAreMarkedOnlyOnce() {
        let list = [stream("a"), stream("a")]
        #expect(marks(list, LastSource(videoId: "tt1", url: "a", addon: "torrentio", bingeGroup: nil), "tt1") == ["LAST PLAYED", nil])
    }

    // MARK: the memory kept per profile

    @Test func aSourceIsRememberedPerProfileAndTitle() {
        let clock = Clock(1000)
        let memory = SourceMemory(MemoryStore()) { clock.now }
        let src = LastSource(videoId: "tt1:1:2", url: "u", addon: "torrentio", bingeGroup: nil)
        memory.put(profile: "p", title: "tt1", source: src)
        #expect(memory.get(profile: "p", title: "tt1") == src)
        #expect(memory.get(profile: "q", title: "tt1") == nil)
        #expect(memory.get(profile: "p", title: "tt2") == nil)
    }

    @Test func onlyTheNewestHundredAndTwentyTitlesAreKept() {
        let clock = Clock(0)
        let store = MemoryStore()
        let memory = SourceMemory(store) { clock.now }
        for i in 0..<125 {
            clock.now = i + 1
            memory.put(profile: "p", title: "t\(i)", source: LastSource(videoId: "v", url: "u\(i)", addon: nil, bingeGroup: "b"))
        }
        #expect(memory.get(profile: "p", title: "t0") == nil)
        #expect(memory.get(profile: "p", title: "t4") == nil)
        #expect(memory.get(profile: "p", title: "t5")?.url == "u5")
        #expect(memory.get(profile: "p", title: "t124")?.bingeGroup == "b")
        let stored = try! JSON(parsing: store.string("sources.p")!).object!
        #expect(stored.count == 120)
        #expect(stored.keys.first == "t124")
        #expect(stored["t124"]!.object!.keys == ["v", "u", "b", "at"])
    }

    @Test func aDeletedProfilesSourcesGoAndTheOthersStay() {
        let memory = SourceMemory(MemoryStore())
        let source = LastSource(videoId: "v", url: "u", addon: nil, bingeGroup: nil)
        for p in ["a", "b"] { memory.put(profile: p, title: "t", source: source) }
        memory.forget("a")
        #expect(memory.get(profile: "a", title: "t") == nil)
        #expect(memory.get(profile: "b", title: "t")?.url == "u")
    }

    @Test func aLinkIsNeverWrittenDownAndStillFound() {
        let store = MemoryStore(), link = "https://addon.example/secret-key/file.mkv", home = "/Films/Heat.mkv"
        let memory = SourceMemory(store)
        memory.put(profile: "p", title: "t", source: LastSource(videoId: "v", url: link, addon: "A", bingeGroup: nil))
        memory.put(profile: "p", title: "h", source: LastSource(videoId: "v", url: home, addon: nil, bingeGroup: nil))
        #expect(!store.string("sources.p")!.contains("secret-key"))
        #expect(resumePickIndex([stream("https://addon.example/secret-key/other.mkv"), stream(link)], memory.get(profile: "p", title: "t")) == 1)
        // A file and a home server's copy are opened by it.
        #expect(memory.get(profile: "p", title: "h")?.url == home)
    }

    @Test func linksKeptBeforeBecomeDigestsAndTheRestStays() {
        let link = "https://addon.example/secret-key/file.mkv"
        let store = MemoryStore(["sources.p": #"{"t":{"v":"v","u":"\#(link)","a":"A","b":"g","at":5},"h":{"v":"w","u":"/Films/Heat.mkv","at":4}}"#, "sources.quality": "Fhd"])
        let memory = SourceMemory(store)
        #expect(!store.string("sources.p")!.contains("secret-key") && store.string("sources.quality") == "Fhd")
        #expect(memory.get(profile: "p", title: "t") == LastSource(videoId: "v", url: link, addon: "A", bingeGroup: "g"))
        #expect(memory.get(profile: "p", title: "h")?.url == "/Films/Heat.mkv")
    }

    @Test func damagedMemoryIsNoMemory() {
        let store = MemoryStore(["sources.p": "[1,2"])
        #expect(SourceMemory(store).get(profile: "p", title: "t") == nil)
        let notAnObject = MemoryStore(["sources.p": "[1]"])
        #expect(SourceMemory(notAnObject).get(profile: "p", title: "t") == nil)
        SourceMemory(store).put(profile: "p", title: "t", source: LastSource(videoId: "v", url: "u", addon: nil, bingeGroup: nil))
        #expect(SourceMemory(store).get(profile: "p", title: "t")?.url == "u")
    }
}

private final class Clock: @unchecked Sendable {
    var now: Int
    init(_ now: Int) { self.now = now }
}
