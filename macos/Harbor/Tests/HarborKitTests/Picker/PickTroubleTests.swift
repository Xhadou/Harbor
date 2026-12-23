import Foundation
import Testing
@testable import HarborKit

/// The words around a source that isn't playing: why it can't be opened, that it is slow, that none did.
@Suite struct PickTroubleTests {
    private func stream(_ json: String) -> AddonStream { AddonStream(json: JSON.parse(json)) }

    @Test func aSourceSaysWhatIsWrongWithIt() {
        func code(_ json: String, services: Bool = false, peers: Bool = false) -> String? { PickTrouble.code(stream(json), services: services, peers: peers) }
        #expect(code(#"{"url":"https://a.test/1"}"#) == nil && code(##"{"url":"#"}"##) == "addon-not-configured")
        #expect(code(#"{"externalUrl":"https://a.test"}"#) == "external-url-only" && code(#"{"ytId":"x"}"#) == nil)
        #expect(code(#"{"nzbUrl":"https://a.test/1.nzb"}"#) == "nzb-needs-external-player" && code(#"{"name":"x"}"#) == "no-source")
        #expect(code(#"{"infoHash":"aa"}"#) == "direct-torrent-disabled")
        #expect(code(#"{"infoHash":"aa"}"#, services: true) == nil && code(#"{"infoHash":"aa"}"#, peers: true) == nil)
        #expect(PickTrouble.isNzb(stream(#"{"nzbUrl":"n"}"#)) && !PickTrouble.isNzb(stream(#"{"nzbUrl":"n","url":"u"}"#)))
        // A code nobody has words for is shown as it came, as released.
        #expect(PickTrouble.key("not-premium") == "Your debrid subscription has expired." && PickTrouble.key("odd") == "odd")
    }

    @Test func slowAndFailedAreSaidInTime() {
        #expect(StreamPill.at(waited: 49, failed: false, together: false) == nil && StreamPill.at(waited: 51, failed: false, together: false) == .stalled)
        #expect(StreamPill.at(waited: 51, failed: false, together: true) == nil)
        #expect(StreamPill.at(waited: 2, failed: true, together: false) == nil && StreamPill.at(waited: 3, failed: true, together: true) == .failed)
    }

    @Test func countsWhatEachAddonFound() {
        let raw = [("b", "u1"), ("a", "u2"), ("a", "u3"), ("c", "")].map { name, url in
            var s = stream(url.isEmpty ? #"{"infoHash":"aa"}"# : #"{"url":"\#(url)"}"#)
            s.addonName = name
            return s
        }
        let kept = [raw[1], raw[3]].map { ScoredStream(parsed: StreamParser.parse($0), score: 0, reasons: [], tier: .sd) }
        let t = SourceTally(raw: raw, kept: kept)
        #expect(t.total == 4 && t.kept == 2 && t.cached == 1 && t.found.map(\.name) == ["a", "b", "c"] && t.found[0].count == 2)
        #expect(SourceTally(raw: [], kept: kept).total == 2)
    }

    /// The address `encodeURIComponent` gives.
    @Test func theReportIsTheReleasedOne() {
        #expect(StreamReport(title: "Amélie & the \"9\" (2001)", id: "tt0211915", tried: 3).url?.absoluteString ==
            "https://github.com/Xhadou/Harbor/issues/new?title=Harbor%3A%20no%20working%20stream%20for%20Am%C3%A9lie%20%26%20the%20%229%22%20(2001)&body=Title%3A%20Am%C3%A9lie%20%26%20the%20%229%22%20(2001)%0AIMDb%3A%20tt0211915%0AStreams%20tried%3A%203%0A%0AWhat%20happened%3A%20Harbor%20could%20not%20find%20a%20working%20stream%20automatically.%0A%0A(Add%20any%20extra%20detail%20here)")
    }
}
