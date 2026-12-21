import Foundation

/// The time and the zone a page is drawn in, so what changes by the day or the hour can be tested.
public struct BrowseClock: Sendable {
    public var now: @Sendable () -> Int
    public var zone: TimeZone

    public init(now: @escaping @Sendable () -> Int = nowMs, zone: TimeZone = .current) { self.now = now; self.zone = zone }

    /// A moment as the clock on the wall shows it.
    public struct Wall: Hashable, Sendable {
        public var year: Int, month: Int, day: Int, hour: Int, minute: Int
        /// "2026-12-22"
        public var date: String { "\(pad(year, 4))-\(pad(month, 2))-\(pad(day, 2))" }
    }

    public func wall(_ ms: Int? = nil) -> Wall {
        let t = ms ?? now()
        let local = t + zone.secondsFromGMT(for: Date(timeIntervalSince1970: Double(t) / 1000)) * 1000
        let day = Int((Double(local) / Double(dayLength)).rounded(.down))
        let rest = local - day * dayLength
        let c = ISODate.civil(fromDays: day)
        return Wall(year: c.year, month: c.month, day: c.day, hour: rest / 3_600_000, minute: rest / 60_000 % 60)
    }

    /// When a day begins here.
    func start(year: Int, month: Int, day: Int) -> Int {
        let utc = ISODate.days(year: year, month: month, day: day) * dayLength
        func offset(_ ms: Int) -> Int { zone.secondsFromGMT(for: Date(timeIntervalSince1970: Double(ms) / 1000)) * 1000 }
        // Asked again at the first answer: the offset may change that very day.
        return utc - offset(utc - offset(utc))
    }

    /// Today here: "2026-12-22".
    public var today: String { wall().date }

    /// The day `days` from now in UTC, as TMDB's date filters take it.
    func utcDate(_ days: Int = 0) -> String { ISODate.instantText(now() + days * dayLength).take(10) }

    /// tags.ts `dayIndex`: whole days since 1970, in UTC.
    var dayIndex: Int { now() / dayLength }

    /// tags.ts `dailySeed`: 20261222.
    var dailySeed: Int { let w = wall(); return w.year * 10000 + w.month * 100 + w.day }

    /// 1 on the first of January.
    var dayOfYear: Int {
        let w = wall()
        return ISODate.days(year: w.year, month: w.month, day: w.day) - ISODate.days(year: w.year, month: 1, day: 1) + 1
    }
}

let dayLength = 86_400_000

func pad(_ n: Int, _ width: Int) -> String {
    let s = String(abs(n))
    return (n < 0 ? "-" : "") + String(repeating: "0", count: max(0, width - s.count)) + s
}

// The Mac's repeatable chance (tags.ts, daily-rows-types.ts): the same day gives the same page
// here as there, so the arithmetic is JavaScript's, on 32 bits.

enum Chance {
    static func imul(_ a: UInt32, _ b: UInt32) -> UInt32 { a &* b }

    static func mixSeed(_ base: UInt32, _ salt: UInt32) -> UInt32 { base &* 2_654_435_761 &+ salt }

    /// FNV-1a over the UTF-16 units.
    static func hash(_ s: String) -> UInt32 {
        var h: UInt32 = 2_166_136_261
        for u in s.utf16 { h = (h ^ UInt32(u)) &* 16_777_619 }
        return h
    }

    /// `mulberry32(seed)`: each call gives the next number in 0..<1.
    struct Numbers {
        var s: UInt32
        init(_ seed: UInt32) { s = seed }
        init(_ base: UInt32, _ salt: String) { s = Chance.mixSeed(base, Chance.hash(salt)) }

        mutating func next() -> Double {
            s = s &+ 0x6D2B_79F5
            var t = s
            t = (t ^ (t >> 15)) &* (t | 1)
            t ^= t &+ ((t ^ (t >> 7)) &* (t | 61))
            return Double(t ^ (t >> 14)) / 4_294_967_296
        }

        mutating func index(_ n: Int) -> Int { Int(next() * Double(n)) }

        mutating func shuffled<T>(_ list: [T]) -> [T] {
            var a = list
            var i = a.count - 1
            while i > 0 { a.swapAt(i, index(i + 1)); i -= 1 }
            return a
        }
    }

    /// tags.ts `pickRandom`. The product passes 2^53, so it is rounded as a JavaScript number is
    /// before the low 31 bits are taken.
    static func pick<T>(_ list: [T], _ n: Int, seed: Int) -> [T] {
        var a = list
        var s = seed
        var i = a.count - 1
        while i > 0 {
            let product = Double(s) * 1_103_515_245 + 12_345
            s = Int(product.truncatingRemainder(dividingBy: 4_294_967_296)) & 0x7FFF_FFFF
            a.swapAt(i, s % (i + 1))
            i -= 1
        }
        return Array(a.prefix(n))
    }

    /// daily-rows-select.ts `weightedPickWithoutReplacement`.
    static func weighted<T>(_ values: [T], _ n: Int, _ numbers: Numbers, weight: (T) -> Double) -> [T] {
        var numbers = numbers
        var pool = values.map { (value: $0, weight: max(0, weight($0))) }
        var out: [T] = []
        while out.count < n, !pool.isEmpty {
            let total = pool.reduce(0) { $0 + $1.weight }
            var at = 0
            if total <= 0 { at = numbers.index(pool.count) } else {
                var r = numbers.next() * total
                for i in pool.indices { r -= pool[i].weight; if r <= 0 { at = i; break } }
            }
            out.append(pool.remove(at: at).value)
        }
        return out
    }
}
