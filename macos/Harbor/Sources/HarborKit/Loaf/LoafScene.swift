import Foundation

/// What of the cat moves (docs/identity/v2/rig.js has the same names).
enum LoafChannel: String, CaseIterable, Sendable {
    /// Jump, squash, the gaps between the slices, their lift and tilt, how far each score is cut.
    case y, sq, g0, g1, g2, l0, l1, l2, l3, r0, r1, r2, r3, s0, s1, s2
    /// The head: its place and tilt, which way it looks, ears, lids, a happy face, a yawn.
    case hx, hy, hr, yaw, pitch, earL, earR, lid, happy, yawn
    /// The paws, the tail (lift, curl, wave) and the crumbs.
    case plx, ply, pl, prx, pry, pr, ta, tc, tw, crumbs

    var atRest: Double {
        switch self {
        case .s0, .s1, .s2: 1
        case .lid: 0.42
        case .ta: 0.25
        case .tc: 0.35
        default: 0
        }
    }

    fileprivate var index: Int { Self.places[self]! }
    private static let places = Dictionary(uniqueKeysWithValues: allCases.enumerated().map { ($1, $0) })
}

public struct LoafPose: Sendable, Equatable {
    private var values = LoafChannel.allCases.map(\.atRest)

    public static let rest = LoafPose()

    subscript(c: LoafChannel) -> Double {
        get { values[c.index] }
        set { values[c.index] = newValue }
    }

    /// `share` of the way from this pose to another.
    func mixed(_ other: LoafPose, _ share: Double) -> LoafPose {
        var p = self
        for i in values.indices { p.values[i] += (other.values[i] - values[i]) * share }
        return p
    }
}

/// A performance of the cat. Its keys are played, then ears, tail and slices go through springs, so that their lag
/// comes from the movement itself.
public struct LoafScene: Sendable {
    public static let rate = 60
    /// Seconds.
    public let length: Double
    /// The poses one after the other, `rate` a second. A loop's last meets its first.
    public let poses: [LoafPose]

    /// Dozing on the bar: the crust is cut, it stretches and comes apart in slices, wakes, and closes again.
    public static let loafing = LoafScene("loafing")
    /// The bar opens into the film, and the cat rides up on its upper half, looking over the edge.
    public static let ride = LoafScene("ride")

    public func pose(at time: Double) -> LoafPose {
        poses[min(poses.count - 1, max(0, Int(time.truncatingRemainder(dividingBy: length) * Double(Self.rate))))]
    }

    /// This one taken up from wherever the cat is: a film is ready when it is ready.
    public func taken(from pose: LoafPose, over seconds: Double = 0.3) -> LoafScene {
        var first = pose
        // The tail's wave goes on from where it is; only its beat is the new scene's.
        let ahead = first[.tw] - poses[0][.tw]
        let blended = poses.enumerated().map { i, to in
            var to = to
            to[.tw] += ahead
            first[.tw] = to[.tw]
            let t = min(1, Double(i) / Double(Self.rate) / seconds)
            return first.mixed(to, 1 - pow(1 - t, 3))
        }
        return LoafScene(length: length, poses: blended)
    }

    private init(length: Double, poses: [LoafPose]) { (self.length, self.poses) = (length, poses) }

    // MARK: From the keys

    private struct Key: Decodable {
        let time, value: Double
        let ease: String

        init(from decoder: any Decoder) throws {
            var c = try decoder.unkeyedContainer()
            (time, value) = (try c.decode(Double.self), try c.decode(Double.self))
            ease = try c.decodeIfPresent(String.self) ?? "io"
        }

        /// How far along, for a share of the time.
        func eased(_ t: Double) -> Double {
            switch ease {
            case "o": 1 - pow(1 - t, 3.4)
            case "i": pow(t, 2.6)
            case "l": t
            case "h": t < 1 ? 0 : 1
            default: t < 0.5 ? 4 * t * t * t : 1 - pow(2 - 2 * t, 3) / 2
            }
        }
    }
    private struct Script: Decodable {
        let length, wave, breaths, phase: Double
        let once: Bool
        let keys: [String: [Key]]
    }
    private static let scripts = (try? JSONDecoder().decode([String: Script].self, from: Data(written.utf8))) ?? [:]

    private static func value(_ keys: [Key], _ t: Double) -> Double {
        guard t > keys[0].time else { return keys[0].value }
        for (from, to) in zip(keys, keys.dropFirst()) where t <= to.time {
            return from.value + (to.value - from.value) * to.eased((t - from.time) / max(to.time - from.time, 1e-9))
        }
        return keys[keys.count - 1].value
    }

    private static let springs: [(LoafChannel, stiffness: Double, damping: Double)] = [
        (.earL, 420, 17), (.earR, 360, 16), (.ta, 70, 9), (.tc, 60, 9), (.hr, 520, 34), (.r0, 330, 15), (.r1, 300, 14), (.r2, 330, 15), (.r3, 330, 15),
    ]

    private init(_ name: String) {
        guard let script = Self.scripts[name] else { self.init(length: 1, poses: [.rest]); return }
        let fine = 2 * Self.rate, count = Int((script.length * Double(fine)).rounded()), dt = 1 / Double(fine)
        let keys: [(LoafChannel, [Key])] = script.keys.compactMap { name, keys in LoafChannel(rawValue: name).map { ($0, keys) } }
        // Without the springs, once per step: the drive below asks for the speed as well.
        let plain = (0..<count).map { f in
            var p = LoafPose.rest
            for (c, k) in keys { p[c] = Self.value(k, Double(f) * dt) }
            return p
        }
        var state = Self.springs.map { (at: plain[0][$0.0], speed: 0.0) }, out: [LoafPose] = []
        out.reserveCapacity(count / 2)
        // The first pass only settles the springs of a loop, so that its last pose meets its first.
        for pass in 0..<(script.once ? 1 : 2) {
            for f in 0..<count {
                var p = plain[f]
                func speed(_ c: LoafChannel) -> Double { f == 0 ? 0 : (plain[f][c] - plain[f - 1][c]) / dt }
                func held(_ v: Double, _ a: Double, _ b: Double) -> Double { min(b, max(a, v)) }
                let up = speed(.y) * 0.1 - speed(.hy) * 0.16 - speed(.sq) * 9, across = speed(.hx) * 0.09 + speed(.yaw) * 0.012
                for (i, (c, k, d)) in Self.springs.enumerated() {
                    let drive: Double = switch c {
                    case .earL: held(-up - across, -30, 14)
                    case .earR: held(-up + across, -30, 14)
                    case .ta: held(-speed(.y) * 0.004 + speed(.sq) * 0.25, -0.6, 0.6)
                    case .r0: held(speed(.g0) * 0.035, -9, 9)
                    case .r1: held(speed(.g1) * 0.03, -7, 7)
                    case .r2: held(speed(.g2) * 0.025, -6, 6)
                    default: 0
                    }
                    state[i].speed += (k * (p[c] + drive - state[i].at) - d * state[i].speed) * dt
                    state[i].at += state[i].speed * dt
                    p[c] = state[i].at
                }
                let turn = Double(f) * dt / script.length * 2 * .pi
                p[.sq] += sin(turn * script.breaths) * 0.011
                p[.tw] = turn * script.wave + script.phase
                if f % 2 == 0, script.once || pass == 1 { out.append(p) }
            }
        }
        self.init(length: script.length, poses: out)
    }
}
