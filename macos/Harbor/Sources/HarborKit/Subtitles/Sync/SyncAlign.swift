import Foundation

/// The same dialogue in two languages, line by line and in order (autosync/monotonic-align.ts). The
/// words can't be compared, so what can is: where in the film a line is, how long it stands, the
/// pauses around it, its length, and the numbers and names in it.
struct SyncAlign: Equatable {
    struct Match: Equatable {
        var target, pivot: Range<Int>
        var cost, confidence: Double
    }

    var matches: [Match] = []
    var anchors: [SyncAnchor] = []
    var coverage = 0.0
    var pivotCoverage = 0.0
    /// How much of the beginning, middle and end was matched.
    var regions = [0.0, 0, 0]
    var averageCost = Double.infinity
    var confidence = 0.0
    var notes: [String] = []

    private static let band = 0.24, skip = 0.92, merge = 0.14, minConfidence = 0.24, epsilon = 1e-9

    private struct Group {
        var center, duration, before, after, progress: Double
        var lines, length, marks: Int
        var numbers, names: Set<String>
        var hasDigit, hasName: Bool
    }

    private static let number = JSRegex(#"\p{N}+(?:[.:/]\p{N}+)*"#, "u"), name = JSRegex(#"[a-z][a-z0-9'-]{2,}"#, "iu")
    private static let digit = JSRegex(#"\p{N}"#, "u"), letters = JSRegex(#"[a-z]{3}"#, "iu"), space = JSRegex(#"\s"#, "u"), newline = JSRegex(#"\r?\n"#, "u")
    private static let marks = [JSRegex(#"[?؟]"#, "u"), JSRegex("!", "u"), JSRegex(#"(?:\.{3}|…)"#, "u"), JSRegex(#"[()[\]{}]"#, "u")]

    private static func valid(_ cues: [SubCue]) -> [SubCue] {
        cues.filter { $0.start.isFinite && $0.end.isFinite && $0.end > $0.start && !JS.trim($0.text).isEmpty }
            .stableSorted { a, b in
                if a.start != b.start { return a.start - b.start }
                if a.end != b.end { return a.end - b.end }
                return Double(a.text.localizedCompare(b.text).rawValue)
            }
    }

    private static func groups(_ cues: [SubCue], of size: Int) -> [Group] {
        guard cues.count >= size else { return [] }
        let begin = cues[0].start, span = max(1, cues[cues.count - 1].end - begin)
        return (0...(cues.count - size)).map { i in
            let part = cues[i..<(i + size)], text = part.map(\.text).joined(separator: " "), start = part.first!.start, end = part.last!.end
            let low = JS.lowercased(text), center = (start + end) / 2
            return Group(center: center, duration: max(0.05, end - start), before: i > 0 ? max(0, start - cues[i - 1].end) : 0,
                         after: i + size < cues.count ? max(0, cues[i + size].start - end) : 0, progress: SyncMath.unit((center - begin) / span),
                         lines: part.reduce(0) { $0 + newline.split($1.text).count }, length: space.replacingAll(in: text, with: "").unicodeScalars.count,
                         marks: marks.enumerated().reduce(0) { $0 | ($1.element.test(text) ? 1 << $1.offset : 0) },
                         numbers: found(number, low), names: found(name, low),
                         hasDigit: digit.test(text), hasName: letters.test(text))
        }
    }

    private static func found(_ r: JSRegex, _ text: String) -> Set<String> {
        let h = JSHaystack(text)
        return Set(r.allMatches(h).map { h.string($0.start..<$0.end) })
    }

    private static func apart(_ a: Set<String>, _ b: Set<String>) -> Double {
        if a.isEmpty, b.isEmpty { return 0 }
        let both = a.intersection(b).count
        return 1 - Double(both) / Double(max(1, a.count + b.count - both))
    }

    private static func ratio(_ a: Double, _ b: Double) -> Double { min(1.5, abs(log((a + 0.1) / (b + 0.1)))) }

    private static func cost(_ a: Group, _ b: Group) -> Double {
        let numbers = apart(a.numbers, b.numbers), names = apart(a.names, b.names)
        let shared = numbers > 0 || a.hasDigit || b.hasDigit || names > 0 || a.hasName || b.hasName
        var c = min(1.2, abs(a.progress - b.progress) * 3.2)
        c += ratio(a.duration, b.duration) * 0.34
        c += ratio(Double(a.length), Double(b.length)) * 0.12
        c += Double(min(2, abs(a.lines - b.lines))) * 0.07
        c += (ratio(a.before, b.before) + ratio(a.after, b.after)) * 0.08
        c += a.marks == b.marks ? 0 : 0.08
        return c + (shared ? numbers * 0.32 + names * 0.24 : 0)
    }

    init(_ target: [SubCue], _ pivot: [SubCue]) {
        let t = Self.valid(target), p = Self.valid(pivot), n = t.count, m = p.count
        guard n > 0, m > 0 else { notes = ["no-valid-cues"]; return }
        let t1 = Self.groups(t, of: 1), t2 = Self.groups(t, of: 2), p1 = Self.groups(p, of: 1), p2 = Self.groups(p, of: 2)
        let width = m + 1, margin = Self.band + 2 / Double(max(3, min(n, m)))
        var back = [UInt8](repeating: 0, count: (n + 1) * width)
        func allowed(_ i: Int, _ j: Int) -> Bool {
            i == 0 && j == 0 || i == n && j == m || abs(Double(i) / Double(n) - Double(j) / Double(m)) <= margin
        }
        var older = [Double](repeating: .infinity, count: width), last = older
        last[0] = 0
        for j in 1...m where allowed(0, j) && last[j - 1].isFinite { last[j] = last[j - 1] + Self.skip; back[j] = 5 }
        for i in 1...n {
            var now = [Double](repeating: .infinity, count: width)
            for j in 0...m where allowed(i, j) {
                var best = Double.infinity, step: UInt8 = 0
                // Offered from the likeliest step on, so an equal one never replaces an earlier one.
                func offer(_ c: Double, _ s: UInt8) { if c < best - Self.epsilon { best = c; step = s } }
                if j >= 1, last[j - 1].isFinite { offer(last[j - 1] + Self.cost(t1[i - 1], p1[j - 1]), 1) }
                if j >= 2, last[j - 2].isFinite { offer(last[j - 2] + Self.cost(t1[i - 1], p2[j - 2]) + Self.merge, 2) }
                if i >= 2, j >= 1, older[j - 1].isFinite { offer(older[j - 1] + Self.cost(t2[i - 2], p1[j - 1]) + Self.merge, 3) }
                if last[j].isFinite { offer(last[j] + Self.skip, 4) }
                if j >= 1, now[j - 1].isFinite { offer(now[j - 1] + Self.skip, 5) }
                if step != 0 { now[j] = best; back[i * width + j] = step }
            }
            older = last
            last = now
        }
        guard last[m].isFinite else { notes = ["alignment-band-has-no-path"]; return }

        var i = n, j = m
        while i > 0 || j > 0 {
            let step = back[i * width + j]
            switch step {
            case 1, 2, 3:
                let a = step == 3 ? 2 : 1, b = step == 2 ? 2 : 1
                let c = Self.cost(a == 1 ? t1[i - 1] : t2[i - 2], b == 1 ? p1[j - 1] : p2[j - 2]) + (step == 1 ? 0 : Self.merge)
                matches.append(Match(target: (i - a)..<i, pivot: (j - b)..<j, cost: c, confidence: SyncMath.unit(1 - c / (Self.skip * 2))))
                i -= a; j -= b
            case 4: i -= 1
            case 5: j -= 1
            default: matches = []; notes = ["alignment-backtrace-failed"]; return
            }
        }
        matches.reverse()

        let good = matches.filter { $0.confidence >= Self.minConfidence }
        let own = Set(good.flatMap(\.target)), other = Set(good.flatMap(\.pivot))
        anchors = good.map { x in
            SyncAnchor((x.target.count == 1 ? t1 : t2)[x.target.lowerBound].center, (x.pivot.count == 1 ? p1 : p2)[x.pivot.lowerBound].center, weight: max(0.1, x.confidence))
        }
        coverage = Double(own.count) / Double(n)
        pivotCoverage = Double(other.count) / Double(m)
        regions = (0..<3).map { r in
            let part = (r * n / 3)..<((r + 1) * n / 3)
            return Double(part.count(where: own.contains)) / Double(max(1, part.count))
        }
        if !good.isEmpty { averageCost = good.reduce(0) { $0 + $1.cost } / Double(good.count) }
        let quality = averageCost.isFinite ? SyncMath.unit(1 - averageCost / (Self.skip * 2)) : 0
        confidence = SyncMath.unit(coverage * 0.35 + pivotCoverage * 0.2 + regions.reduce(0, +) / 3 * 0.2 + quality * 0.25)
        if anchors.count < 6 { notes.append("sparse-anchors") }
        if regions.min()! < 0.2 { notes.append("missing-timeline-region") }
        if coverage < 0.5 { notes.append("low-target-coverage") }
    }
}
