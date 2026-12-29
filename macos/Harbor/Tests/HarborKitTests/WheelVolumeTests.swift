import HarborKit
import Testing

/// tests/wheel-volume.test.ts
struct WheelVolumeTests {
    private func gesture(_ w: inout WheelVolume, _ start: Double, _ events: [(Double, Double)], from t: Double = 0, inverted: Bool = false) -> Double {
        var v = start
        for (i, e) in events.enumerated() { v = w.feed(dx: e.0, dy: e.1, inverted: inverted, at: t + Double(i) * 0.016, current: v, max: 1) ?? v }
        return v
    }

    @Test func aSidewaysSwipeOnlyGoesOneWay() {
        var w = WheelVolume(), v = 0.5
        for i in 0..<30 {
            guard let next = w.feed(dx: 6, dy: [1, -1, 0, 2, -2][i % 5], inverted: false, at: Double(i) * 0.016, current: v, max: 1) else { continue }
            #expect(next >= v)
            v = next
        }
        #expect(v > 0.5)
    }

    @Test func noMovementChangesNothing() {
        var w = WheelVolume()
        #expect(gesture(&w, 0.5, [(0, 0), (0, 0), (0, 0)]) == 0.5)
    }

    @Test func theChangeFollowsTheDistance() {
        for events in [Array(repeating: (0.0, -2.0), count: 40), Array(repeating: (0.0, -20.0), count: 4)] {
            var w = WheelVolume()
            #expect(abs(gesture(&w, 0.2, events) - (0.2 + 80 / WheelVolume.fullRange)) < 0.02)
        }
    }

    @Test(arguments: [false, true]) func upAndRightAreLouder(inverted: Bool) {
        let s: Double = inverted ? -1 : 1
        for (way, louder) in [((0.0, -8.0), true), ((8, 0), true), ((0, 8), false), ((-8, 0), false)] {
            var w = WheelVolume()
            let v = gesture(&w, 0.5, Array(repeating: (way.0 * s, way.1 * s), count: 10), inverted: inverted)
            #expect(louder ? v > 0.5 : v < 0.5)
        }
    }

    @Test func aNewGestureMayTakeTheOtherAxis() {
        var w = WheelVolume()
        let right = gesture(&w, 0.5, Array(repeating: (8, 1), count: 10))
        let down = gesture(&w, right, Array(repeating: (1, 8), count: 10), from: 0.16 + WheelVolume.gap + 0.05)
        #expect(right > 0.5 && down < right)
    }

    @Test func itStaysWithinBounds() {
        var w = WheelVolume()
        #expect(w.feed(dx: 0, dy: -5000, inverted: false, at: 0, current: 0.5, max: 1) == 0.6)
        w = WheelVolume()
        #expect(gesture(&w, 0.95, Array(repeating: (0, -50), count: 50)) == 1)
        w = WheelVolume()
        #expect(gesture(&w, 0.05, Array(repeating: (0, 50), count: 50)) == 0)
    }
}
