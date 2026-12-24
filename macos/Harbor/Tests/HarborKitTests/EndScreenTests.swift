import Foundation
import Testing
@testable import HarborKit

@Suite struct EndScreenTests {
    private typealias Rule = EndScreenRule

    private func at(_ position: Double, of duration: Double = 6000, playing: Bool = true, ended: Bool = false) -> Rule.Place {
        Rule.Place(position: position, duration: duration, playing: playing, ended: ended)
    }

    @Test func comesWithTheEnd() {
        var r = Rule()
        #expect(r.look(at(5900), lead: -1, titles: 9, now: 0) == .none)
        #expect(r.look(at(5999.5, playing: false, ended: true), lead: -1, titles: 9, now: 1) == .show(.full))
        #expect(r.look(at(6000, playing: false, ended: true), lead: -1, titles: 9, now: 2) == .none)
        #expect(r.mode == .full)
    }

    @Test func closesWithNothingToShow() {
        var r = Rule()
        #expect(r.look(at(6000, ended: true), lead: -1, titles: nil, now: 0) == .none)
        #expect(r.look(at(6000, ended: true), lead: -1, titles: 0, now: 0) == .close)
        #expect(r.look(at(6000, ended: true), lead: -1, titles: 0, now: 1) == .none)
    }

    @Test func neverWhenOffOrForAClip() {
        var r = Rule()
        #expect(r.look(at(6000, ended: true), lead: 0, titles: 9, now: 0) == .none)
        #expect(r.look(at(80, of: 80, ended: true), lead: -1, titles: 9, now: 0) == .none)
    }

    @Test func brokenOffIsNoEnd() {
        var r = Rule()
        #expect(r.look(at(3000, playing: false, ended: true), lead: -1, titles: 9, now: 0) == .none)
    }

    @Test func comesEarlyOnceItsTimeHolds() {
        var r = Rule()
        #expect(r.look(at(5879), lead: 120, titles: 9, now: 0) == .none)
        #expect(r.look(at(5881), lead: 120, titles: 9, now: 1) == .none)
        #expect(r.look(at(5882), lead: 120, titles: 9, now: 2) == .none)
        #expect(r.look(at(5882.6), lead: 120, titles: 9, now: 2.6) == .show(.shrink))
        r.dismiss()
        // Once for each film, and its end brings it again.
        #expect(r.look(at(5900), lead: 120, titles: 9, now: 20) == .none)
        #expect(r.look(at(6000, playing: false, ended: true), lead: 120, titles: 9, now: 120) == .show(.full))
    }

    @Test func aNewLeadCountsAgain() {
        var r = Rule()
        _ = r.look(at(5950), lead: 60, titles: 9, now: 0)
        #expect(r.look(at(5952), lead: 60, titles: 9, now: 2) == .show(.shrink))
        r.dismiss()
        #expect(r.look(at(5953), lead: 120, titles: 9, now: 3) == .none)
        #expect(r.look(at(5955), lead: 120, titles: 9, now: 5) == .show(.shrink))
    }

    @Test func aLeadAsLongAsTheFilmIsNone() {
        var r = Rule()
        for t in 0..<5 { #expect(r.look(at(60 + Double(t), of: 100), lead: 120, titles: 9, now: Double(t)) == .none) }
    }

    @Test func fillsTheWindowWhenTheFilmIsOver() {
        var r = Rule()
        _ = r.look(at(5950), lead: 60, titles: 9, now: 0)
        _ = r.look(at(5952), lead: 60, titles: 9, now: 2)
        #expect(r.look(at(5999.9, playing: false, ended: true), lead: 60, titles: 9, now: 50) == .show(.full))
        #expect(r.look(at(6000, playing: false, ended: true), lead: 60, titles: 9, now: 51) == .none)
    }

    @Test func stepsAsideForAReplay() {
        var r = Rule()
        _ = r.look(at(6000, ended: true), lead: -1, titles: 9, now: 0)
        #expect(r.look(at(2), lead: -1, titles: 9, now: 5) == .away)
        #expect(r.mode == nil)
        #expect(r.look(at(6000, ended: true), lead: -1, titles: 9, now: 9) == .none)
        _ = r.look(at(3), lead: -1, titles: 9, now: 10)
        #expect(r.look(at(6000, ended: true), lead: -1, titles: 9, now: 11) == .show(.full))
    }

    @Test(arguments: [("4", "", 240), ("", "45", 45), ("2", "30", 150), ("99", "99", 1859), ("0", "0", nil), ("", "", nil), ("abc", "7", 7)] as [(String, String, Int?)])
    func typedLead(_ m: String, _ s: String, _ want: Int?) { #expect(Rule.lead(minutes: m, seconds: s) == want) }

    private let show = [
        Video(id: "a:0:1", season: 0, episode: 9), Video(id: "a:1:1", season: 1, episode: 1, released: "2024-01-01T00:00:00.000Z"),
        Video(id: "a:1:2", season: 1, episode: 2, released: "2024-01-08T00:00:00.000Z"), Video(id: "a:2:1", season: 2, episode: 1, released: "2030-01-01T00:00:00.000Z"),
    ]

    @Test func onlyTheLastEpisodeIsAFinale() throws {
        let now = try #require(ISODate.dateMs("2025-01-01"))
        #expect(!Rule.isFinale(show[1], of: show, airing: false, now: now))
        #expect(!Rule.isFinale(show[2], of: show, airing: false, now: now))
        #expect(Rule.isFinale(show[3], of: show, airing: false, now: now))
        #expect(Rule.isFinale(show[2], of: show, airing: true, now: now))
        #expect(!Rule.isFinale(show[1], of: show, airing: true, now: now))
        #expect(!Rule.isFinale(Video(id: "b", season: 9, episode: 9), of: show, airing: true, now: now))
    }

    @Test func aSequelIsOutOnceItBegan() throws {
        let now = try #require(ISODate.dateMs("2025-01-01"))
        func out(_ s: String) throws -> Bool { Browsing.isOut(try JSON(parsing: s), now: now) }
        #expect(try out(#"{"status":"finished"}"#))
        #expect(try out(#"{"status":"upcoming","startDate":"2024-12-30"}"#))
        #expect(try !out(#"{"status":"upcoming","startDate":"2025-04-02"}"#))
        #expect(try !out(#"{"status":"tba"}"#))
        #expect(!Browsing.isOut(nil, now: now))
    }

    @Test func slugs() { #expect(Browsing.slug(" Slice of Life! ") == "slice-of-life") }
}
