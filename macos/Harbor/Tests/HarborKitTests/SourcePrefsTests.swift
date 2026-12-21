import Testing
@testable import HarborKit

struct SourcePrefsTests {
    private func stream(_ name: String, url: String? = "u") -> Stream { Stream(name: name, detail: "", url: url, infoHash: nil, addon: "a") }
    private func names(_ list: [Stream]) -> [String] { list.map(\.name) }
    private let everything: (Stream) -> Bool = { $0.playable }

    // The list as the TV's ranking leaves it: the taller first, torrents it can't play last.
    private var ranked: [Stream] {
        [stream("2160p one"), stream("4K two"), stream("1080p one"), stream("1080p two"), stream("720p one"), stream("1080p torrent", url: nil)]
    }

    @Test func qualityOrdersFirst() {
        // Best keeps the ranking.
        #expect(names(applyChoice(ranked, SourceChoice(), canPlay: everything)) == names(ranked))
        // 1080p: those first, in the order they were ranked; the rest after, as ranked; torrents still last.
        #expect(names(applyChoice(ranked, SourceChoice(quality: .fhd), canPlay: everything)) == ["1080p one", "1080p two", "2160p one", "4K two", "720p one", "1080p torrent"])
        #expect(names(applyChoice(ranked, SourceChoice(quality: .hd), canPlay: everything)) == ["720p one", "2160p one", "4K two", "1080p one", "1080p two", "1080p torrent"])
        #expect(names(applyChoice(ranked, SourceChoice(quality: .uhd), canPlay: everything)) == ["2160p one", "4K two", "1080p one", "1080p two", "720p one", "1080p torrent"])
    }

    @Test func hidesWhatTheDeviceCannotPlay() {
        let list = [stream("1080p x264"), stream("1080p torrent", url: nil), stream("1080p HEVC 10bit"), stream("1080p AV1"), stream("2160p x264"), stream("720p x265")]
        let noAv1: (Stream) -> Bool = { $0.playable && !$0.name.contains("AV1") }
        #expect(names(applyChoice(list, SourceChoice(hideUnplayable: true), canPlay: noAv1)) == ["1080p x264", "1080p HEVC 10bit", "2160p x264", "720p x265"])
        // Off, nothing is left out.
        #expect(applyChoice(list, SourceChoice(), canPlay: noAv1).count == list.count)
        // The hiding comes before the quality.
        #expect(names(applyChoice(list, SourceChoice(quality: .uhd, hideUnplayable: true), canPlay: noAv1)) == ["2160p x264", "1080p x264", "1080p HEVC 10bit", "720p x265"])
    }

    @Test func theChoiceIsKeptOnTheDevice() {
        let store = MemoryStore()
        var prefs = SourcePrefs(store)
        #expect(prefs.choice() == SourceChoice())
        prefs.chooseQuality(.fhd)
        prefs.chooseHideUnplayable(true)
        #expect(store.string("sources.quality") == "Fhd")
        #expect(store.string("sources.hideUnplayable") == "true")
        #expect(SourcePrefs(store).choice() == SourceChoice(quality: .fhd, hideUnplayable: true))
        #expect(SourcePrefs(MemoryStore(["sources.quality": "Gone"])).quality == .best)
    }

    @Test func qualitiesAreNamedAsTheTvNamesThem() {
        #expect(PreferredQuality.allCases.map(\.label) == ["Best", "4K", "1080p", "720p"])
        #expect(PreferredQuality.allCases.map(\.rawValue) == ["Best", "Uhd", "Fhd", "Hd"])
    }
}
