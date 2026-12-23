import Foundation

enum SyncMath {
    static func clamp(_ v: Double, _ low: Double, _ high: Double) -> Double { min(high, max(low, v)) }
    static func unit(_ v: Double) -> Double { clamp(v, 0, 1) }
    static func round3(_ v: Double) -> Double { JS.round(v * 1000) / 1000 }

    static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let s = values.sorted(), m = s.count / 2
        return s.count % 2 == 1 ? s[m] : (s[m - 1] + s[m]) / 2
    }

    /// The median distance from the median.
    static func spread(_ values: [Double]) -> Double {
        let m = median(values)
        return median(values.map { abs($0 - m) })
    }

    static func range(_ values: [Double]) -> Double { (values.max() ?? -.infinity) - (values.min() ?? .infinity) }

    static func logOdds(_ p: Double) -> Double {
        let c = probability(p)
        return log(c / (1 - c))
    }

    static func probability(_ p: Double) -> Double { p.isFinite ? clamp(p, 1e-4, 1 - 1e-4) : 0.5 }

    static func sigmoid(_ x: Double) -> Double {
        if x >= 0 { return 1 / (1 + exp(-x)) }
        let e = exp(x)
        return e / (1 + e)
    }

    /// Rates a film's subtitles are made for, one over another.
    static let ratios: [Double] = [1, 25 / 24, 24 / 25, 25 / 23.976, 23.976 / 25, 24 / 23.976, 23.976 / 24, 30 / 29.97, 29.97 / 30]
}

extension Array {
    /// JavaScript's sort: `by` is the difference, and equals keep their order.
    func stableSorted(_ by: (Element, Element) -> Double) -> [Element] {
        enumerated().sorted { let d = by($0.element, $1.element); return d != 0 ? d < 0 : $0.offset < $1.offset }.map(\.element)
    }

    /// The first difference that isn't zero.
    func stableSorted(_ keys: ((Element) -> Double)...) -> [Element] {
        stableSorted { a, b in
            for k in keys { let d = k(a) - k(b); if d != 0 { return d } }
            return 0
        }
    }
}
