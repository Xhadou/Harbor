import Foundation
import Testing
@testable import HarborKit

@Suite struct TitleQueryTests {
    @Test func readsNumbersAndYear() {
        let a = TitleQuery("Dark S02E03"), b = TitleQuery("the office 3x12 (2005)"), c = TitleQuery("Dune 2021")
        #expect(a.title == "Dark" && a.season == 2 && a.episode == 3 && a.year == nil)
        #expect(b.title == "the office" && b.season == 3 && b.episode == 12 && b.year == "2005")
        #expect(c.title == "Dune" && c.year == "2021" && c.season == nil)
    }

    @Test func aYearCanBeTheTitle() {
        #expect(TitleQuery("1917").title == "1917")
        #expect(TitleQuery("2012 (2009)").canSearch)
        #expect(!TitleQuery(" x ").canSearch)
    }

    @Test func showsFirstWhereAnEpisodeWasTyped() {
        typealias F = (id: String, name: String, isMovie: Bool, year: String?)
        let all: [F] = [("tt1", "Dark City", true, "1998"), ("tt2", "Dark", true, "2010"), ("tt3", "Dark", false, "2017")]
        #expect(TitleQuery("dark s01e02").ranked(all, playing: nil) { $0 }.first?.id == "tt3")
        #expect(TitleQuery("dark").ranked(all, playing: nil) { $0 }.first?.id == "tt2")
        #expect(TitleQuery("dark city").ranked(all, playing: "tt3") { $0 }.first?.id == "tt1")
    }
}

/// A film where somebody speaks at uneven times, and a subtitle that runs late or early against it.
@Suite struct SyncDriftTests {
    static let speech: [ClosedRange<Double>] = {
        var at = 3.0, out: [ClosedRange<Double>] = [], n = 7.0
        while at < 1500 { n = (n * 37 + 11).truncatingRemainder(dividingBy: 101); let long = 0.8 + n / 50; out.append(at...at + long); at += long + 0.7 + (n * 13).truncatingRemainder(dividingBy: 41) / 12 }
        return out
    }()

    /// Runs the film from `from` for `seconds`; the lines are `off` from the speech, and what it does is returned.
    static func run(_ off: (Double) -> Double, from: Double = 60, seconds: Double = 600, hand: ((Double, inout Double) -> Void)? = nil) -> (moves: [(at: Double, delay: Double)], end: SyncDrift) {
        let cues = speech.map { SubCue(start: $0.lowerBound + off($0.lowerBound), end: $0.upperBound + off($0.lowerBound), text: "x") }
        var d = SyncDrift(cues: cues), delay = 0.0, moves: [(Double, Double)] = [], at = from
        while at < from + seconds {
            hand?(at, &delay)
            let now = SyncDrift.Now(at: at, delay: delay, speed: 1, playing: true)
            if let span = d.look(now, time: at) {
                let said = speech.filter { $0.upperBound > span.start && $0.lowerBound < span.start + span.length }
                if let to = d.hear(said, in: span, now) { delay = to; moves.append((at, to)) }
            }
            at += 4
        }
        return (moves, d)
    }

    @Test func leavesAloneWhatFits() {
        #expect(Self.run { _ in 0 }.moves.isEmpty)
        #expect(Self.run { _ in 0.15 }.moves.isEmpty)
    }

    @Test func nudgesWhatSlips() throws {
        // Right at first, eight tenths late from the third minute on.
        let r = Self.run { $0 < 180 ? 0 : 0.8 }
        let first = try #require(r.moves.first), last = try #require(r.moves.last)
        #expect(first.at > 200 && first.delay < 0 && first.delay >= -1)
        #expect(abs(last.delay + 0.8) < 0.25)
        #expect(!r.end.done)
    }

    @Test func stopsAtItsLimit() {
        // Runs away ever further: no more than two seconds in all.
        let r = Self.run({ $0 / 200 }, seconds: 1300)
        #expect(!r.moves.isEmpty && r.moves.allSatisfy { abs($0.delay) <= 2 })
        #expect(r.end.done)
    }

    @Test func aHandOnItStartsAfresh() {
        let r = Self.run({ _ in 0.8 }) { at, delay in if at == 60 { delay = -0.8 } }
        #expect(r.moves.isEmpty)
    }

    @Test func aJumpForgetsWhatWasHeard() {
        var d = SyncDrift(cues: Self.speech.map { SubCue(start: $0.lowerBound, end: $0.upperBound, text: "x") })
        #expect(d.look(.init(at: 100, delay: 0, speed: 1, playing: true), time: 0) != nil)
        #expect(d.look(.init(at: 400, delay: 0, speed: 1, playing: true), time: 4) == nil)
        #expect(d.look(.init(at: 410, delay: 0, speed: 1, playing: true), time: 14) == nil)
        #expect(d.look(.init(at: 421, delay: 0, speed: 1, playing: true), time: 25) != nil)
        #expect(d.look(.init(at: 445, delay: 0, speed: 1.5, playing: true), time: 41) == nil)
    }
}
