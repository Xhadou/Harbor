import Foundation

// A regular expression engine with the semantics of JavaScript's RegExp, because the rules this app
// ports were written against it and ICU's differ: `\b`, `\w`, `\d` and `\s` mean what they mean in
// JavaScript, matching runs over UTF-16 code units and indexes are UTF-16 offsets, and case folding
// follows the language. Only what those rules use is implemented; a pattern outside that fails loudly
// at first use rather than matching something else.

/// The text a pattern runs over: UTF-16 units, as a JavaScript string is, plus what makes most patterns
/// cheap to rule out. One is made per text and shared by every pattern that runs over it.
public final class JSHaystack {
    public let units: [UInt16]
    fileprivate let scratch = JSScratch()
    private var seen: (UInt64, UInt64)?
    private var bigrams: [UInt64] = []

    public init(_ s: String) { units = Array(s.utf16) }
    public init(units: [UInt16]) { self.units = units }

    public var count: Int { units.count }

    /// The text between two UTF-16 offsets. A lone surrogate, which a String cannot hold, becomes U+FFFD.
    public func string(_ r: Range<Int>) -> String { String(decoding: units[r], as: UTF16.self) }
    public func slice(_ r: Range<Int>) -> [UInt16] { Array(units[r]) }

    private func buildFilters() {
        var lo: UInt64 = 0, hi: UInt64 = 0
        bigrams = [UInt64](repeating: 0, count: 256)
        var prev: UInt32 = 0x80
        for u in units {
            if u >= 128 {
                prev = 0x80
                continue
            }
            var c = UInt32(u)
            if c >= 0x41, c <= 0x5A { c += 0x20 }
            if c < 64 { lo |= 1 << UInt64(c) } else { hi |= 1 << UInt64(c - 64) }
            if prev < 128 {
                let bit = Int(prev << 7 | c)
                bigrams[bit >> 6] |= 1 << UInt64(bit & 63)
            }
            prev = c
        }
        seen = (lo, hi)
    }

    /// Whether the (lowercase ASCII) literal could occur in the text. False means it certainly does not.
    fileprivate func mayContain(_ lit: [UInt8]) -> Bool {
        if seen == nil { buildFilters() }
        let (lo, hi) = seen!
        let first = UInt64(lit[0])
        if first < 64 ? lo & (1 << first) == 0 : hi & (1 << (first - 64)) == 0 { return false }
        if lit.count == 1 { return true }
        for k in 0..<(lit.count - 1) {
            let bit = Int(UInt32(lit[k]) << 7 | UInt32(lit[k + 1]))
            if bigrams[bit >> 6] & (1 << UInt64(bit & 63)) == 0 { return false }
        }
        return true
    }
}

/// The backtracking state a search works in, kept as raw memory because the matcher pushes and pops it millions of
/// times a second and array uniqueness checks showed up as a third of the time. One is held per text and reused.
final class JSScratch {
    var frames = UnsafeMutablePointer<JSRegex.Frame>.allocate(capacity: 256)
    var frameCapacity = 256
    var caps = UnsafeMutablePointer<Int>.allocate(capacity: 16)
    var capCapacity = 16
    var slots = UnsafeMutablePointer<Int>.allocate(capacity: 16)
    var slotCapacity = 16

    deinit {
        frames.deallocate()
        caps.deallocate()
        slots.deallocate()
    }

    func reserve(caps n: Int, slots m: Int) {
        if n > capCapacity {
            caps.deallocate()
            caps = .allocate(capacity: n)
            capCapacity = n
        }
        if m > slotCapacity {
            slots.deallocate()
            slots = .allocate(capacity: m)
            slotCapacity = m
        }
    }
}

struct JSFrameStack {
    var base: UnsafeMutablePointer<JSRegex.Frame>
    var count = 0
    var capacity: Int

    @inline(__always)
    mutating func push(_ f: JSRegex.Frame) {
        if count == capacity { grow() }
        base[count] = f
        count += 1
    }

    @inline(__always)
    mutating func pop() -> JSRegex.Frame {
        count -= 1
        return base[count]
    }

    @inline(never)
    private mutating func grow() {
        let bigger = UnsafeMutablePointer<JSRegex.Frame>.allocate(capacity: capacity * 2)
        bigger.update(from: base, count: count)
        base.deallocate()
        base = bigger
        capacity *= 2
    }
}

public struct JSMatch: Sendable {
    /// Start and end offset of the whole match, then of each group; -1 for a group that did not take part.
    public let caps: [Int]
    public var start: Int { caps[0] }
    public var end: Int { caps[1] }
    public func range(_ group: Int = 0) -> Range<Int>? {
        guard 2 * group + 1 < caps.count, caps[2 * group] >= 0 else { return nil }
        return caps[2 * group]..<caps[2 * group + 1]
    }
}

enum JSSingle: Sendable {
    case char(UInt32)
    /// An ASCII letter, given in lowercase, in either case.
    case charIC(UInt32)
    case char2(UInt32, UInt32)
    case any
    case anyDotAll
    case set(Int)
}

enum JSOp: Sendable {
    case one(JSSingle)
    case rep1(JSSingle, min: Int, max: Int)
    case split(Int, Int)
    case splitFirst(Int, Int, lo: UInt64, hi: UInt64, nonASCII: Bool)
    case jmp(Int)
    case save(Int)
    case resetCaps(Int, Int)
    case markPos(Int)
    case checkProgress(Int)
    case textBegin, textEnd, lineBegin, lineEnd
    case wordBoundary(negated: Bool)
    case look(negated: Bool, behind: Bool, minWidth: Int, maxWidth: Int, next: Int)
    case subEnd
    case match
}

public final class JSRegex: Sendable {
    struct Frame {
        var kind: Int
        var a: Int
        var b: Int
        var c: Int
    }

    let ops: ContiguousArray<JSOp>
    let sets: [JSCharSet]
    public let groupCount: Int
    let slotCount: Int
    let unicode: Bool
    let ignoreCase: Bool
    let wordSet: JSCharSet
    private let firstLo: UInt64
    private let firstHi: UInt64
    private let firstNonASCII: Bool
    private let useFirst: Bool
    /// 1 when the pattern starts with `\b`, 2 when with `\B`: start positions that fail it are skipped without a run.
    private let leadingBoundary: Int
    private let required: [[UInt8]]

    public let source: String

    /// Compiles a pattern given as in a JavaScript regex literal, with flags from `imsu` (and `g`, which
    /// callers apply themselves). A pattern that is invalid or unsupported is a programming error.
    public init(_ pattern: String, _ flags: String = "") {
        source = pattern
        let ic = flags.contains("i"), uni = flags.contains("u")
        let ml = flags.contains("m"), da = flags.contains("s")
        var parser = JSRegexParser(pattern: pattern, unicode: uni, ignoreCase: ic)
        let tree: JSRegexNode
        do { tree = try parser.parse() } catch { fatalError("JSRegex /\(pattern)/\(flags): \(error)") }
        var c = JSRegexCompiler(unicode: uni, ignoreCase: ic, multiline: ml, dotAll: da)
        c.compile(tree, groups: parser.groupCount)
        ops = ContiguousArray(c.ops)
        sets = c.sets
        groupCount = parser.groupCount
        slotCount = c.slotCount
        unicode = uni
        ignoreCase = ic
        wordSet = ic && uni ? JSClassEscapes.wordIgnoringCaseUnicode : JSClassEscapes.word
        let first = c.first(of: tree)
        useFirst = !first.nullable
        if case .wordBoundary(let neg)? = c.ops.first { leadingBoundary = neg ? 2 : 1 } else { leadingBoundary = 0 }
        firstLo = first.lo
        firstHi = first.hi
        firstNonASCII = first.nonASCII
        required = c.required(of: tree) ?? []
    }

    // MARK: Using it

    public func test(_ h: JSHaystack, from: Int = 0) -> Bool { search(h, from: from) != nil }
    public func test(_ s: String) -> Bool { test(JSHaystack(s)) }

    /// The first match at or after `from`, as `exec` of a non-sticky expression finds it.
    public func firstMatch(_ h: JSHaystack, from: Int = 0) -> JSMatch? {
        guard search(h, from: from) != nil else { return nil }
        return JSMatch(caps: Array(UnsafeBufferPointer(start: h.scratch.caps, count: 2 * (groupCount + 1))))
    }

    public func firstMatch(_ s: String) -> JSMatch? { firstMatch(JSHaystack(s)) }

    /// Every match, as `String.prototype.matchAll` or a global `match` finds them.
    public func allMatches(_ h: JSHaystack) -> [JSMatch] {
        var out: [JSMatch] = []
        var from = 0
        while from <= h.count, let m = firstMatch(h, from: from) {
            out.append(m)
            if m.end == m.start {
                from = m.end + (unicode && isPair(h.units, m.end) ? 2 : 1)
            } else {
                from = m.end
            }
        }
        return out
    }

    @inline(__always)
    private func isPair(_ u: [UInt16], _ i: Int) -> Bool {
        i + 1 < u.count && u[i] & 0xFC00 == 0xD800 && u[i + 1] & 0xFC00 == 0xDC00
    }

    /// Whether a pattern that is a single character class, such as `[abc]`, accepts the code point.
    func classContains(_ c: UInt32) -> Bool {
        guard ops.count == 2, case .one(.set(let i)) = ops[0] else { fatalError("JSRegex /\(source)/ is not a single class") }
        return sets[i].contains(c)
    }

    // MARK: Searching

    private func search(_ h: JSHaystack, from: Int) -> Int? {
        let n = h.units.count
        if from > n { return nil }
        if !required.isEmpty {
            var possible = false
            for lit in required where h.mayContain(lit) {
                possible = true
                break
            }
            if !possible { return nil }
        }
        let capCount = 2 * (groupCount + 1)
        let scratch = h.scratch
        scratch.reserve(caps: capCount, slots: slotCount)
        let caps = scratch.caps, slots = scratch.slots
        for k in 0..<slotCount { slots[k] = -1 }
        var frames = JSFrameStack(base: scratch.frames, capacity: scratch.frameCapacity)
        defer {
            scratch.frames = frames.base
            scratch.frameCapacity = frames.capacity
        }
        return h.units.withUnsafeBufferPointer { t -> Int? in
            var s = from
            while s <= n {
                if useFirst {
                    while s < n {
                        let u = t[s]
                        if u < 128 {
                            if u < 64 ? firstLo & (1 << UInt64(u)) != 0 : firstHi & (1 << UInt64(u - 64)) != 0 { break }
                        } else if firstNonASCII {
                            break
                        }
                        s += 1
                    }
                    if s >= n { return nil }
                }
                let step = unicode && s + 1 < n && t[s] & 0xFC00 == 0xD800 && t[s + 1] & 0xFC00 == 0xDC00 ? 2 : 1
                if leadingBoundary != 0 {
                    let before = s > 0 && isWord(t[s - 1])
                    let after = s < n && isWord(t[s])
                    if (before != after) != (leadingBoundary == 1) {
                        s += step
                        continue
                    }
                }
                for k in 0..<capCount { caps[k] = -1 }
                let e = run(t, n, 0, s, 0, -1, &frames, caps, slots)
                if e >= 0 {
                    caps[0] = s
                    caps[1] = e
                    return s
                }
                frames.count = 0
                s += step
            }
            return nil
        }
    }

    // MARK: Matching

    @inline(__always)
    private func matchOne(_ s: JSSingle, _ t: UnsafeBufferPointer<UInt16>, _ n: Int, _ pos: Int) -> Int {
        if pos >= n { return 0 }
        let u = t[pos]
        var c = UInt32(u)
        var w = 1
        if unicode, u & 0xFC00 == 0xD800, pos + 1 < n, t[pos + 1] & 0xFC00 == 0xDC00 {
            c = 0x10000 + ((c - 0xD800) << 10) + UInt32(t[pos + 1] - 0xDC00)
            w = 2
        }
        switch s {
        case .char(let x): return c == x ? w : 0
        case .charIC(let l): return c | 0x20 == l && c < 128 ? w : 0
        case .char2(let x, let y): return c == x || c == y ? w : 0
        case .any: return c == 0x0A || c == 0x0D || c == 0x2028 || c == 0x2029 ? 0 : w
        case .anyDotAll: return w
        case .set(let i): return sets[i].contains(c) ? w : 0
        }
    }

    @inline(__always)
    private func isWord(_ u: UInt16) -> Bool {
        if u < 128 { return (u >= 0x61 && u <= 0x7A) || (u >= 0x41 && u <= 0x5A) || (u >= 0x30 && u <= 0x39) || u == 0x5F }
        return wordSet.contains(UInt32(u))
    }

    @inline(__always)
    private func isLineTerminator(_ u: UInt16) -> Bool { u == 0x0A || u == 0x0D || u == 0x2028 || u == 0x2029 }

    @inline(__always)
    private func stepBack(_ t: UnsafeBufferPointer<UInt16>, _ p: Int, _ minPos: Int) -> Int {
        if unicode, p - 2 >= minPos, t[p - 1] & 0xFC00 == 0xDC00, t[p - 2] & 0xFC00 == 0xD800 { return p - 2 }
        return p - 1
    }

    /// Runs from `startPC` at `startPos` until a match instruction, returning where it ended or -1. Frames
    /// above `base` are this call's; on failure they are all gone.
    private func run(
        _ t: UnsafeBufferPointer<UInt16>, _ n: Int, _ startPC: Int, _ startPos: Int, _ base: Int, _ requireEnd: Int,
        _ frames: inout JSFrameStack, _ caps: UnsafeMutablePointer<Int>, _ slots: UnsafeMutablePointer<Int>
    ) -> Int {
        var pc = startPC
        var pos = startPos
        while true {
            var failed = false
            switch ops[pc] {
            case .one(let s):
                let w = matchOne(s, t, n, pos)
                if w > 0 { pos += w; pc += 1 } else { failed = true }
            case .rep1(let s, let mn, let mx):
                var p = pos, count = 0, minPos = pos
                while count < mx {
                    let w = matchOne(s, t, n, p)
                    if w == 0 { break }
                    p += w
                    count += 1
                    if count == mn { minPos = p }
                }
                if count < mn {
                    failed = true
                } else {
                    if p > minPos { frames.push(Frame(kind: 3, a: pc + 1, b: minPos, c: stepBack(t, p, minPos))) }
                    pos = p
                    pc += 1
                }
            case .split(let x, let y):
                frames.push(Frame(kind: 0, a: y, b: pos, c: 0))
                pc = x
            case .splitFirst(let x, let y, let lo, let hi, let non):
                var enter = false
                if pos < n {
                    let u = t[pos]
                    enter = u < 128 ? (u < 64 ? lo & (1 << UInt64(u)) != 0 : hi & (1 << UInt64(u - 64)) != 0) : non
                }
                if enter {
                    frames.push(Frame(kind: 0, a: y, b: pos, c: 0))
                    pc = x
                } else {
                    pc = y
                }
            case .jmp(let x): pc = x
            case .save(let k):
                frames.push(Frame(kind: 1, a: k, b: caps[k], c: 0))
                caps[k] = pos
                pc += 1
            case .resetCaps(let lo, let hi):
                for k in lo..<hi where caps[k] != -1 {
                    frames.push(Frame(kind: 1, a: k, b: caps[k], c: 0))
                    caps[k] = -1
                }
                pc += 1
            case .markPos(let k):
                frames.push(Frame(kind: 2, a: k, b: slots[k], c: 0))
                slots[k] = pos
                pc += 1
            case .checkProgress(let k):
                if slots[k] == pos { failed = true } else { pc += 1 }
            case .textBegin:
                if pos == 0 { pc += 1 } else { failed = true }
            case .textEnd:
                if pos == n { pc += 1 } else { failed = true }
            case .lineBegin:
                if pos == 0 || isLineTerminator(t[pos - 1]) { pc += 1 } else { failed = true }
            case .lineEnd:
                if pos == n || isLineTerminator(t[pos]) { pc += 1 } else { failed = true }
            case .wordBoundary(let neg):
                let a = pos > 0 && isWord(t[pos - 1])
                let b = pos < n && isWord(t[pos])
                if (a != b) != neg { pc += 1 } else { failed = true }
            case .look(let neg, let behind, let wmin, let wmax, let next):
                let mark = frames.count
                var matched = false
                if !behind {
                    matched = run(t, n, pc + 1, pos, mark, -1, &frames, caps, slots) >= 0
                } else {
                    var w = wmin
                    while w <= wmax, w <= pos {
                        if run(t, n, pc + 1, pos - w, mark, pos, &frames, caps, slots) >= 0 {
                            matched = true
                            break
                        }
                        w += 1
                    }
                }
                if matched {
                    if neg {
                        unwind(&frames, to: mark, caps, slots)
                        failed = true
                    } else {
                        // A lookahead is atomic: its alternatives are dropped, its captures stay.
                        var keep = mark
                        for k in mark..<frames.count where frames.base[k].kind == 1 || frames.base[k].kind == 2 {
                            frames.base[keep] = frames.base[k]
                            keep += 1
                        }
                        frames.count = keep
                        pc = next
                    }
                } else if neg {
                    pc = next
                } else {
                    failed = true
                }
            case .subEnd, .match:
                if requireEnd < 0 || pos == requireEnd { return pos }
                failed = true
            }
            if failed {
                var resumed = false
                while frames.count > base {
                    let f = frames.pop()
                    switch f.kind {
                    case 0:
                        pc = f.a
                        pos = f.b
                        resumed = true
                    case 1: caps[f.a] = f.b
                    case 2: slots[f.a] = f.b
                    default:
                        pc = f.a
                        pos = f.c
                        if f.c > f.b { frames.push(Frame(kind: 3, a: f.a, b: f.b, c: stepBack(t, f.c, f.b))) }
                        resumed = true
                    }
                    if resumed { break }
                }
                if !resumed { return -1 }
            }
        }
    }

    private func unwind(_ frames: inout JSFrameStack, to mark: Int, _ caps: UnsafeMutablePointer<Int>, _ slots: UnsafeMutablePointer<Int>) {
        while frames.count > mark {
            let f = frames.pop()
            if f.kind == 1 { caps[f.a] = f.b } else if f.kind == 2 { slots[f.a] = f.b }
        }
    }
}
