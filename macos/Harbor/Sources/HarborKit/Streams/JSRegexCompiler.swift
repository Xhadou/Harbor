import Foundation

/// Turns a syntax tree into instructions, and works out from it what a match must start with and
/// contain, so most patterns are ruled out without running.
struct JSRegexCompiler {
    let unicode: Bool
    let ignoreCase: Bool
    let multiline: Bool
    let dotAll: Bool

    var ops: [JSOp] = []
    var sets: [JSCharSet] = []
    var slotCount = 0

    init(unicode: Bool, ignoreCase: Bool, multiline: Bool, dotAll: Bool) {
        self.unicode = unicode
        self.ignoreCase = ignoreCase
        self.multiline = multiline
        self.dotAll = dotAll
    }

    mutating func compile(_ tree: JSRegexNode, groups: Int) {
        emit(tree)
        ops.append(.match)
    }

    // MARK: Case

    /// The other characters that match `c` when case is ignored.
    func caseVariants(_ c: UInt32) -> [UInt32] {
        guard ignoreCase else { return [] }
        var out: [UInt32] = []
        if c < 128 {
            if (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) { out.append(c ^ 0x20) }
            // With `u`, case folding is Unicode's simple folding, which joins these to ASCII letters.
            if unicode {
                if c == 0x73 || c == 0x53 { out.append(0x17F) }
                if c == 0x6B || c == 0x4B { out.append(0x212A) }
            }
            return out
        }
        guard let sc = Unicode.Scalar(c) else { return [] }
        let s = String(sc)
        for mapped in [s.lowercased(), s.uppercased()] {
            let us = Array(mapped.unicodeScalars)
            guard us.count == 1 else { continue }
            let v = us[0].value
            if v == c { continue }
            // Without `u`, a character never matches an ASCII one through case.
            if !unicode, v < 128 || v > 0xFFFF || c > 0xFFFF { continue }
            out.append(v)
        }
        if unicode {
            if c == 0x17F { out += [0x73, 0x53] }
            if c == 0x212A { out += [0x6B, 0x4B] }
        }
        return out
    }

    func folded(_ s: JSCharSet) -> JSCharSet {
        var r = s
        if ignoreCase {
            for c in UInt32(0)..<128 where s.hasASCII(c) {
                for v in caseVariants(c) { r.add(v) }
            }
            for range in s.ranges where range.count <= 8192 {
                for c in range {
                    for v in caseVariants(c) { r.add(v) }
                }
            }
        }
        r.seal()
        return r
    }

    private mutating func single(_ n: JSRegexNode) -> JSSingle? {
        switch n {
        case .char(let c):
            let v = caseVariants(c)
            if v.isEmpty { return .char(c) }
            if c < 128, v.count == 1 { return .charIC(c | 0x20) }
            if v.count == 1 { return .char2(c, v[0]) }
            var s = JSCharSet()
            s.add(c)
            for x in v { s.add(x) }
            s.seal()
            sets.append(s)
            return .set(sets.count - 1)
        case .any:
            return dotAll ? .anyDotAll : .any
        case .set(let s):
            sets.append(folded(s))
            return .set(sets.count - 1)
        default:
            return nil
        }
    }

    // MARK: Emitting

    private mutating func emit(_ n: JSRegexNode) {
        switch n {
        case .empty: break
        case .char, .any, .set:
            ops.append(.one(single(n)!))
        case .seq(let xs):
            for x in xs { emit(x) }
        case .alt(let branches):
            var jumps: [Int] = []
            for (k, b) in branches.enumerated() {
                if k < branches.count - 1 {
                    let s = ops.count
                    ops.append(.split(0, 0))
                    emit(b)
                    jumps.append(ops.count)
                    ops.append(.jmp(0))
                    ops[s] = .split(s + 1, ops.count)
                } else {
                    emit(b)
                }
            }
            for j in jumps { ops[j] = .jmp(ops.count) }
        case .group(let b, let index):
            if let index {
                ops.append(.save(2 * index))
                emit(b)
                ops.append(.save(2 * index + 1))
            } else {
                emit(b)
            }
        case .rep(let b, let mn, let mx, let greedy):
            emitRep(b, mn, mx, greedy)
        case .begin: ops.append(multiline ? .lineBegin : .textBegin)
        case .end: ops.append(multiline ? .lineEnd : .textEnd)
        case .wordBoundary(let neg): ops.append(.wordBoundary(negated: neg))
        case .look(let body, let behind, let neg):
            var wmin = 0, wmax = 0
            if behind {
                let w = widths(body)
                guard w.max != Int.max else { fatalError("JSRegex: variable-length lookbehind is not supported") }
                wmin = w.min
                wmax = w.max
            }
            let at = ops.count
            ops.append(.look(negated: neg, behind: behind, minWidth: wmin, maxWidth: wmax, next: 0))
            emit(body)
            ops.append(.subEnd)
            ops[at] = .look(negated: neg, behind: behind, minWidth: wmin, maxWidth: wmax, next: ops.count)
        }
    }

    private mutating func emitRep(_ body: JSRegexNode, _ mn: Int, _ mx: Int, _ greedy: Bool) {
        if mx == 0 { return }
        precondition(mn <= 1000 && (mx == Int.max || mx <= 1000), "JSRegex: repeat count too large")
        if greedy {
            switch body {
            case .char, .any, .set:
                ops.append(.rep1(single(body)!, min: mn, max: mx))
                return
            default: break
            }
        }
        let caps = captureRange(body)
        func iteration(_ c: inout JSRegexCompiler) {
            if let (lo, hi) = caps { c.ops.append(.resetCaps(2 * lo, 2 * hi + 2)) }
            c.emit(body)
        }
        for _ in 0..<mn { iteration(&self) }
        if mx == Int.max {
            let l = ops.count
            ops.append(.split(0, 0))
            let bodyStart = ops.count
            var slot = -1
            if widths(body).min == 0 {
                slot = slotCount
                slotCount += 1
                ops.append(.markPos(slot))
            }
            iteration(&self)
            if slot >= 0 { ops.append(.checkProgress(slot)) }
            ops.append(.jmp(l))
            let exit = ops.count
            ops[l] = greedy ? .split(bodyStart, exit) : .split(exit, bodyStart)
        } else if mx > mn {
            var splits: [Int] = []
            for _ in 0..<(mx - mn) {
                splits.append(ops.count)
                ops.append(.split(0, 0))
                iteration(&self)
            }
            let exit = ops.count
            for s in splits { ops[s] = greedy ? .split(s + 1, exit) : .split(exit, s + 1) }
        }
    }

    private func captureRange(_ n: JSRegexNode) -> (Int, Int)? {
        var lo = Int.max, hi = -1
        func walk(_ n: JSRegexNode) {
            switch n {
            case .seq(let xs), .alt(let xs): xs.forEach(walk)
            case .group(let b, let i):
                if let i {
                    lo = min(lo, i)
                    hi = max(hi, i)
                }
                walk(b)
            case .rep(let b, _, _, _): walk(b)
            case .look(let b, _, _): walk(b)
            default: break
            }
        }
        walk(n)
        return hi < 0 ? nil : (lo, hi)
    }

    /// The fewest and most UTF-16 units the node can match; the most is Int.max when unbounded.
    func widths(_ n: JSRegexNode) -> (min: Int, max: Int) {
        switch n {
        case .empty, .begin, .end, .wordBoundary, .look: return (0, 0)
        case .char(let c): return (c > 0xFFFF ? 2 : 1, c > 0xFFFF ? 2 : 1)
        case .any, .set: return unicode ? (1, 2) : (1, 1)
        case .seq(let xs):
            var lo = 0, hi = 0
            for x in xs {
                let w = widths(x)
                lo += w.min
                hi = hi == Int.max || w.max == Int.max ? Int.max : hi + w.max
            }
            return (lo, hi)
        case .alt(let bs):
            var lo = Int.max, hi = 0
            for b in bs {
                let w = widths(b)
                lo = min(lo, w.min)
                hi = max(hi, w.max)
            }
            return (lo, hi)
        case .group(let b, _): return widths(b)
        case .rep(let b, let mn, let mx, _):
            let w = widths(b)
            let hi = mx == Int.max ? (w.max == 0 ? 0 : Int.max) : (w.max == Int.max ? Int.max : w.max * mx)
            return (w.min * mn, hi)
        }
    }

    // MARK: What a match starts with, and must contain

    func first(of n: JSRegexNode) -> (lo: UInt64, hi: UInt64, nonASCII: Bool, nullable: Bool) {
        switch n {
        case .empty, .begin, .end, .wordBoundary, .look: return (0, 0, false, true)
        case .char(let c):
            var lo: UInt64 = 0, hi: UInt64 = 0, non = false
            for v in [c] + caseVariants(c) {
                if v >= 128 { non = true } else if v < 64 { lo |= 1 << UInt64(v) } else { hi |= 1 << UInt64(v - 64) }
            }
            return (lo, hi, non, false)
        case .any: return (~0, ~0, true, false)
        case .set(let s):
            let f = folded(s)
            let bits = f.asciiBits
            return (bits.0, bits.1, f.mayHaveNonASCII, false)
        case .seq(let xs):
            var lo: UInt64 = 0, hi: UInt64 = 0, non = false
            for x in xs {
                let f = first(of: x)
                lo |= f.lo
                hi |= f.hi
                non = non || f.nonASCII
                if !f.nullable { return (lo, hi, non, false) }
            }
            return (lo, hi, non, true)
        case .alt(let bs):
            var lo: UInt64 = 0, hi: UInt64 = 0, non = false, nullable = false
            for b in bs {
                let f = first(of: b)
                lo |= f.lo
                hi |= f.hi
                non = non || f.nonASCII
                nullable = nullable || f.nullable
            }
            return (lo, hi, non, nullable)
        case .group(let b, _): return first(of: b)
        case .rep(let b, let mn, _, _):
            let f = first(of: b)
            return (f.lo, f.hi, f.nonASCII, f.nullable || mn == 0)
        }
    }

    private func literalByte(_ c: UInt32) -> UInt8? {
        guard c < 128 else { return nil }
        if unicode, ignoreCase, [0x73, 0x53, 0x6B, 0x4B].contains(c) { return nil }
        return UInt8(c >= 0x41 && c <= 0x5A ? c + 0x20 : c)
    }

    /// Lowercase ASCII strings of which at least one must occur in any text the pattern matches.
    func required(of n: JSRegexNode) -> [[UInt8]]? {
        switch n {
        case .char(let c):
            return literalByte(c).map { [[$0]] }
        case .seq(let xs):
            var best: [[UInt8]]?
            var bestScore = 0
            var run: [UInt8] = []
            func consider(_ r: [[UInt8]]) {
                let score = (r.map(\.count).min() ?? 0) * 8 - r.count
                if score > bestScore {
                    best = r
                    bestScore = score
                }
            }
            for x in xs {
                switch x {
                case .char(let c) where literalByte(c) != nil:
                    run.append(literalByte(c)!)
                case .begin, .end, .wordBoundary, .look, .empty:
                    continue
                default:
                    if !run.isEmpty { consider([run]) }
                    run = []
                    if let r = required(of: x) { consider(r) }
                }
            }
            if !run.isEmpty { consider([run]) }
            return best
        case .alt(let bs):
            var all: [[UInt8]] = []
            for b in bs {
                guard let r = required(of: b) else { return nil }
                all += r
            }
            return all.count <= 12 ? all : nil
        case .group(let b, _): return required(of: b)
        case .rep(let b, let mn, _, _): return mn >= 1 ? required(of: b) : nil
        default: return nil
        }
    }
}
