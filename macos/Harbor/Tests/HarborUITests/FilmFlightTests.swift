import AppKit
@testable import HarborUI
import Testing

/// The way of a film into its small window and back.
@MainActor struct FilmFlightTests {
    private let large = NSRect(x: 100, y: 80, width: 1440, height: 810), small = NSRect(x: 1400, y: 24, width: 480, height: 270)

    private func at(_ p: FlightPath, _ r: NSRect) -> NSRect {
        let t = p.transform(to: r)
        return NSRect(x: p.drawn.minX + t.m41, y: p.drawn.minY + t.m42, width: p.drawn.width * t.m11, height: p.drawn.height * t.m22)
    }

    @Test func theFilmIsDrawnAtTheLargerSizeBothWays() {
        #expect(FlightPath(from: large, to: small).drawn == large)
        #expect(FlightPath(from: small, to: large).drawn == large)
    }

    @Test func itSetsOffAndLandsExactlyWhereItStands() {
        for p in [FlightPath(from: large, to: small), FlightPath(from: small, to: large)] {
            #expect(at(p, p.start) == p.start)
            #expect(at(p, p.end) == p.end)
        }
    }

    @Test func theWindowHasRoomForAllOfTheWay() {
        let screen = NSRect(x: 0, y: 0, width: 1920, height: 1200)
        let p = FlightPath(from: small, to: FilmFlight.fitted(16.0 / 9, in: screen), land: screen)
        #expect(p.room.contains(p.start) && p.room.contains(p.end) && p.room.contains(screen))
    }

    @Test func aTurnedFilmGoesOnFromItsPlaceAndAtItsSpeed() {
        let there = FlightPath(from: large, to: small), first = FlightPace(began: 10), t = 10.2
        #expect(first.part(at: 10) == 0 && first.speed(at: 10) == 0)
        #expect(abs(first.part(at: 11.5) - 1) < 0.001)
        let back = FlightPath(from: there.at(first.part(at: t)), to: large)
        let second = FlightPace(began: t, push: there.push(into: back, speed: first.speed(at: t)))
        #expect(second.push < 0) // it still goes the other way
        #expect(back.at(second.part(at: t)) == there.at(first.part(at: t)))
        // A frame later both ways are still in the same place, and it comes home.
        let e = 0.001, a = there.at(first.part(at: t + e)), b = back.at(second.part(at: t + e))
        #expect(abs(a.minX - b.minX) < 0.1 && abs(a.width - b.width) < 0.1)
        #expect(abs(back.at(second.part(at: t + 1.5)).width - large.width) < 1)
    }

    @Test func aFilmKeepsItsShapeInAnyPlace() {
        for shape in [16.0 / 9, 2.39, 4.0 / 3, 9.0 / 16] {
            let r = FilmFlight.fitted(shape, in: large)
            #expect(abs(r.width / r.height - shape) < 0.001 && large.contains(r))
            #expect(abs(r.midX - large.midX) < 0.001 && abs(r.midY - large.midY) < 0.001)
        }
    }
}

/// When the film goes into its small window by itself.
struct PipOnLeavingTests {
    @Test func aRunningFilmComesAlongToAnotherAppOrDesktop() {
        #expect(PipOnLeaving(wanted: true, plays: true, otherApp: true).comes)
        #expect(PipOnLeaving(wanted: true, plays: true, otherDesktop: true).comes)
    }

    @Test func itStaysWhereItIsOtherwise() {
        #expect(!PipOnLeaving(wanted: false, plays: true, otherApp: true).comes)
        #expect(!PipOnLeaving(wanted: true, plays: false, otherApp: true, otherDesktop: true).comes)
        #expect(!PipOnLeaving(wanted: true, plays: true).comes)
        #expect(!PipOnLeaving(wanted: true, plays: true, otherApp: true, hidden: true).comes)
    }

    @Test func aFilmOnTheOtherDisplayIsLeftThere() {
        #expect(!PipOnLeaving(wanted: true, plays: true, otherApp: true, seenBeside: true).comes)
    }
}

struct FilmFlightTimingTests {
    @Test func theWindowComesInOnlyOnceTheFilmCoversMostOfIt() {
        let pace = FlightPace(began: 0)
        #expect(pace.part(at: FlightPace.nearly - FlightPace.lead) > 0.85)
        #expect(FlightPace.nearly < FlightPace.seconds)
    }
}
