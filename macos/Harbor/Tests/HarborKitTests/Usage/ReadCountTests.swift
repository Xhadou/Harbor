import Foundation
@testable import HarborKit
import Testing

/// Against mpv's own arithmetic (`update_cache` in demux.c), read four times a second.
struct ReadCountTests {
    /// mpv's reading thread: `pace` says for each moment how many bytes a packet read then brings, nil while it is
    /// blocked, and `.some(nil)` while it has enough.
    private struct Demuxer {
        var now: Double, unread = 0.0, asked = 0.0, previous = 0.0, shown: Int64 = 0, due = Double.infinity, end = 0.0, real = 0.0

        mutating func update() {
            let gap = now - asked
            if gap >= 1 || asked == 0 {
                let speed = unread / gap
                shown = Int64(0.5 * previous + 0.5 * speed)
                previous = speed; unread = 0; asked = now
            }
            due = shown > 0 ? now + 1 : .infinity
        }
    }
    private enum Step { case blocked, idle, packet(Double) }

    private func run(from start: Double, seconds: Double, seed: UInt64 = 1, _ pace: (Double) -> Step) -> (real: Double, ours: Double, simple: Double) {
        var d = Demuxer(now: start), count = ReadCount(), ours: Int64 = 0, simple = 0.0
        var look = start + 0.13, before = start, idle = false, g = seed, step = 0.0
        while d.now < start + seconds {
            step += 0.01; d.now = start + step
            switch pace(d.now - start) {
            case .blocked: idle = false
            case .idle:
                idle = true
                if d.now >= d.due { d.update() }
            case .packet(let n):
                idle = false
                d.unread += n; d.real += n; d.end += 0.04; d.update()
            }
            if d.now >= look {
                ours += count.next(.init(time: d.now, rate: d.shown, end: d.end == 0 ? nil : d.end, idle: idle))
                simple += Double(d.shown) * (d.now - before); before = d.now
                g = g &* 6364136223846793005 &+ 1442695040888963407
                look = d.now + 0.25 + Double(g >> 33) / Double(1 << 31) * 0.06
            }
        }
        ours += count.finish(at: d.now)
        return (d.real, Double(ours), simple)
    }

    private func check(_ r: (real: Double, ours: Double, simple: Double), _ name: String) {
        #expect(abs(r.ours - r.real) <= r.real * 0.05, "\(name): \(Int(r.ours)) of \(Int(r.real)); speed times time alone \(Int(r.simple))")
    }

    @Test(arguments: [3.0, 40, 8000]) func aFilmReadInOneGo(_ start: Double) {
        check(run(from: start, seconds: 30) { $0 < 20 ? .packet(50_000) : .idle }, "one go from \(start)")
    }
    @Test func changingSpeeds() { check(run(from: 9, seconds: 60) { .packet(50_000 + 45_000 * sin($0 * 2)) }, "changing") }
    /// A full cache tops itself up now and then.
    @Test(arguments: [2.0, 3.5, 11, 47]) func bursts(_ every: Double) {
        check(run(from: 9, seconds: 300) { $0.truncatingRemainder(dividingBy: every) < 0.4 ? .packet(80_000) : .idle }, "bursts every \(every) s")
    }
    /// A slow film: each packet is read, and only every few of them ask the server for more.
    @Test(arguments: [0.5, 2.0, 5, 8]) func aLowRate(_ every: Double) {
        var n = 0
        check(run(from: 9, seconds: 300) { _ in n += 1; return n % 4 != 0 ? .idle : .packet(n % Int(every * 100) == 0 ? 131_072 : 0) }, "low rate, a read every \(every) s")
    }
    @Test func aServerThatHangs() {
        check(run(from: 9, seconds: 200) { $0.truncatingRemainder(dividingBy: 20) < 11 ? .packet(40_000) : .blocked }, "hangs")
    }
    @Test func jumps() {
        check(run(from: 100, seconds: 120) { t in let u = t.truncatingRemainder(dividingBy: 30); return u < 0.3 ? .blocked : u < 9 ? .packet(60_000) : .idle }, "jumps")
    }

    /// Whatever comes: reading, resting, waiting for the server and slow stretches in any order.
    @Test(arguments: 1 ... 40) func anything(_ seed: UInt64) {
        var g = seed &* 0x9e37_79b9_7f4a_7c15
        func dice(_ n: Int) -> Int { g = g &* 6364136223846793005 &+ 1442695040888963407; return Int((g >> 33) % UInt64(n)) }
        var parts: [(from: Double, kind: Int, size: Double)] = [], t = 0.0
        while t < 200 { parts.append((t, dice(5), Double(2000 + dice(200_000)))); t += [0.1, 0.3, 0.8, 2, 6, 20][dice(6)] }
        var i = 0
        let r = run(from: [5, 500, 20_000][dice(3)], seconds: 200, seed: seed) { t in
            while i + 1 < parts.count, parts[i + 1].from <= t { i += 1 }
            return switch parts[i].kind {
            case 0, 1: .packet(parts[i].size * Double(50 + dice(100)) / 100)
            case 2: .idle
            case 3: .blocked
            default: .packet(dice(20) == 0 ? parts[i].size : 0)
            }
        }
        if r.real > 1_000_000 { check(r, "anything \(seed)") }
    }

    /// The phone was asleep: the hour in between brought nothing.
    @Test func anHourAsleep() {
        var c = ReadCount(), n: Int64 = 0
        n += c.next(.init(time: 10, rate: 0, end: 0, idle: false))
        for i in 1 ... 40 { n += c.next(.init(time: 10 + Double(i) / 4, rate: 1_000_000 + Int64(i / 4), end: Double(i), idle: false)) }
        let before = n
        n += c.next(.init(time: 3620, rate: 500_000, end: 41, idle: false))
        #expect(n - before <= 1_000_000)
    }
}
