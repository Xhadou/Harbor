import Foundation

/// JSON as it was read: keys keep their order and numbers keep their digits, so a document can be
/// edited in one place and written back without disturbing what this app doesn't know about.
public enum JSON: Hashable, Sendable {
    case null
    case bool(Bool)
    /// The number as written ("1", "1.50"), as another device may be particular about it.
    case number(String)
    case string(String)
    case array([JSON])
    case object(Object)

    public struct Object: Hashable, Sendable, Sequence {
        public private(set) var keys: [String] = []
        private var values: [String: JSON] = [:]

        public init() {}
        public init(_ pairs: [(String, JSON)]) { for (k, v) in pairs { self[k] = v } }

        public subscript(key: String) -> JSON? {
            get { values[key] }
            set {
                if let newValue {
                    if values.updateValue(newValue, forKey: key) == nil { keys.append(key) }
                } else if values.removeValue(forKey: key) != nil {
                    keys.removeAll { $0 == key }
                }
            }
        }

        public var count: Int { keys.count }
        public var isEmpty: Bool { keys.isEmpty }

        public func makeIterator() -> AnyIterator<(key: String, value: JSON)> {
            var i = keys.makeIterator()
            return AnyIterator { i.next().map { ($0, values[$0]!) } }
        }

        /// The same object with `other`'s fields set over it.
        public func merging(_ other: Object) -> Object {
            var out = self
            for (k, v) in other { out[k] = v }
            return out
        }

        /// The order of the keys is kept but, as in JSON, means nothing.
        public static func == (a: Object, b: Object) -> Bool { a.values == b.values }
        public func hash(into h: inout Hasher) { h.combine(values) }
    }
}

// MARK: - Reading

extension JSON {
    public var string: String? { if case .string(let s) = self { s } else { nil } }
    public var bool: Bool? { if case .bool(let b) = self { b } else { nil } }
    public var array: [JSON]? { if case .array(let a) = self { a } else { nil } }
    public var object: Object? { if case .object(let o) = self { o } else { nil } }
    public var isNull: Bool { self == .null }
    public var double: Double? { if case .number(let n) = self { Double(n) } else { nil } }
    /// Whole numbers only; "3.0" is one.
    public var int: Int? {
        guard case .number(let n) = self else { return nil }
        return Int(n) ?? Double(n).flatMap { Int(exactly: $0) }
    }
    /// A string, number or boolean as text: ids are written both ways.
    public var text: String? {
        switch self {
        case .string(let s), .number(let s): s
        case .bool(let b): b ? "true" : "false"
        default: nil
        }
    }

    public subscript(key: String) -> JSON? { object?[key] }
    public subscript(index: Int) -> JSON? { array.flatMap { $0.indices.contains(index) ? $0[index] : nil } }
}

// MARK: - Building

extension JSON: ExpressibleByStringLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral,
    ExpressibleByFloatLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral, ExpressibleByNilLiteral
{
    public init(stringLiteral v: String) { self = .string(v) }
    public init(booleanLiteral v: Bool) { self = .bool(v) }
    public init(integerLiteral v: Int) { self = .number(String(v)) }
    public init(floatLiteral v: Double) { self = JSON(v) }
    public init(arrayLiteral v: JSON...) { self = .array(v) }
    public init(dictionaryLiteral v: (String, JSON)...) { self = .object(Object(v)) }
    public init(nilLiteral: ()) { self = .null }

    public init(_ v: Int) { self = .number(String(v)) }
    public init(_ v: Bool) { self = .bool(v) }
    public init(_ v: String) { self = .string(v) }
    public init(_ v: String?) { self = v.map(JSON.string) ?? .null }
    /// Written as JavaScript would: 2, not 2.0; not a number becomes null.
    public init(_ v: Double) {
        if !v.isFinite { self = .null } else if let i = Int(exactly: v) { self = .number(String(i)) } else { self = .number("\(v)") }
    }
}

// MARK: - Text

extension JSON {
    public struct SyntaxError: Error { public let at: Int }

    public init(parsing text: String) throws { try self.init(parsing: Array(text.utf8)) }
    public init(parsing data: Data) throws { try self.init(parsing: Array(data)) }
    public init(parsing bytes: [UInt8]) throws {
        self = try bytes.withUnsafeBufferPointer { b in
            var p = Reader(b: b)
            let v = try p.value(depth: 0)
            p.space()
            guard p.i == b.count else { throw SyntaxError(at: p.i) }
            return v
        }
    }

    public var data: Data { Data(written) }
    public var serialized: String { String(decoding: written, as: UTF8.self) }

    /// Written as bytes: a String grown piece by piece takes several times as long.
    private var written: [UInt8] {
        var out: [UInt8] = []
        write(into: &out)
        return out
    }

    private func write(into out: inout [UInt8]) {
        switch self {
        case .null: out.append(contentsOf: "null".utf8)
        case .bool(let b): out.append(contentsOf: (b ? "true" : "false").utf8)
        case .number(let n): out.append(contentsOf: n.utf8)
        case .string(let s): JSON.quote(s, into: &out)
        case .array(let a):
            out.append(UInt8(ascii: "["))
            for (i, v) in a.enumerated() {
                if i > 0 { out.append(UInt8(ascii: ",")) }
                v.write(into: &out)
            }
            out.append(UInt8(ascii: "]"))
        case .object(let o):
            out.append(UInt8(ascii: "{"))
            var first = true
            for (k, v) in o {
                if !first { out.append(UInt8(ascii: ",")) }
                first = false
                JSON.quote(k, into: &out)
                out.append(UInt8(ascii: ":"))
                v.write(into: &out)
            }
            out.append(UInt8(ascii: "}"))
        }
    }

    /// Only ASCII is escaped, so what lies between two escapes is copied as it is.
    private static func quote(_ s: String, into out: inout [UInt8]) {
        out.append(UInt8(ascii: "\""))
        var s = s
        s.withUTF8 { b in
            var from = 0
            for i in 0..<b.count where b[i] < 0x20 || b[i] == UInt8(ascii: "\"") || b[i] == UInt8(ascii: "\\") {
                out.append(contentsOf: b[from..<i])
                from = i + 1
                out.append(UInt8(ascii: "\\"))
                switch b[i] {
                case 0x0a: out.append(UInt8(ascii: "n"))
                case 0x0d: out.append(UInt8(ascii: "r"))
                case 0x09: out.append(UInt8(ascii: "t"))
                case 0x08: out.append(UInt8(ascii: "b"))
                case 0x0c: out.append(UInt8(ascii: "f"))
                case 0x00..<0x20:
                    let hex = Array("0123456789abcdef".utf8)
                    out.append(contentsOf: "u00".utf8)
                    out.append(hex[Int(b[i] >> 4)])
                    out.append(hex[Int(b[i] & 0xf)])
                default: out.append(b[i])
                }
            }
            out.append(contentsOf: b[from..<b.count])
        }
        out.append(UInt8(ascii: "\""))
    }

    private struct Reader {
        let b: UnsafeBufferPointer<UInt8>
        var i = 0
        static let deepest = 256

        mutating func space() { while i < b.count, b[i] == 0x20 || b[i] == 0x0a || b[i] == 0x0d || b[i] == 0x09 { i += 1 } }

        func fail() -> SyntaxError { SyntaxError(at: i) }

        mutating func word(_ w: StaticString, _ v: JSON) throws -> JSON {
            let n = w.utf8CodeUnitCount
            guard i + n <= b.count, (0..<n).allSatisfy({ b[i + $0] == w.utf8Start[$0] }) else { throw fail() }
            i += n
            return v
        }

        mutating func value(depth: Int) throws -> JSON {
            space()
            guard i < b.count, depth < Reader.deepest else { throw fail() }
            switch b[i] {
            case UInt8(ascii: "{"): return try object(depth)
            case UInt8(ascii: "["): return try list(depth)
            case UInt8(ascii: "\""): return .string(try text())
            case UInt8(ascii: "t"): return try word("true", .bool(true))
            case UInt8(ascii: "f"): return try word("false", .bool(false))
            case UInt8(ascii: "n"): return try word("null", .null)
            default: return try number()
            }
        }

        mutating func object(_ depth: Int) throws -> JSON {
            i += 1
            var o = Object()
            space()
            if i < b.count, b[i] == UInt8(ascii: "}") { i += 1; return .object(o) }
            while true {
                space()
                guard i < b.count, b[i] == UInt8(ascii: "\"") else { throw fail() }
                let k = try text()
                space()
                guard i < b.count, b[i] == UInt8(ascii: ":") else { throw fail() }
                i += 1
                o[k] = try value(depth: depth + 1)
                space()
                guard i < b.count else { throw fail() }
                i += 1
                if b[i - 1] == UInt8(ascii: "}") { return .object(o) }
                guard b[i - 1] == UInt8(ascii: ",") else { i -= 1; throw fail() }
            }
        }

        mutating func list(_ depth: Int) throws -> JSON {
            i += 1
            var a: [JSON] = []
            space()
            if i < b.count, b[i] == UInt8(ascii: "]") { i += 1; return .array(a) }
            while true {
                a.append(try value(depth: depth + 1))
                space()
                guard i < b.count else { throw fail() }
                i += 1
                if b[i - 1] == UInt8(ascii: "]") { return .array(a) }
                guard b[i - 1] == UInt8(ascii: ",") else { i -= 1; throw fail() }
            }
        }

        mutating func number() throws -> JSON {
            let start = i
            func digits(_ j: inout Int) -> Bool {
                let s = j
                while j < b.count, b[j] >= 0x30, b[j] <= 0x39 { j += 1 }
                return j > s
            }
            var j = i
            if j < b.count, b[j] == UInt8(ascii: "-") { j += 1 }
            guard digits(&j) else { throw fail() }
            if j < b.count, b[j] == UInt8(ascii: ".") { j += 1; guard digits(&j) else { throw fail() } }
            if j < b.count, b[j] | 0x20 == UInt8(ascii: "e") {
                j += 1
                if j < b.count, b[j] == UInt8(ascii: "+") || b[j] == UInt8(ascii: "-") { j += 1 }
                guard digits(&j) else { throw fail() }
            }
            i = j
            return .number(String(decoding: b[start..<j], as: UTF8.self))
        }

        mutating func text() throws -> String {
            i += 1
            let start = i
            while i < b.count, b[i] != UInt8(ascii: "\""), b[i] != UInt8(ascii: "\\") { i += 1 }
            guard i < b.count else { throw fail() }
            if b[i] == UInt8(ascii: "\"") {
                defer { i += 1 }
                return String(decoding: b[start..<i], as: UTF8.self)
            }
            var out = Array(b[start..<i])
            while i < b.count {
                let c = b[i]
                i += 1
                if c == UInt8(ascii: "\"") { return String(decoding: out, as: UTF8.self) }
                guard c == UInt8(ascii: "\\") else { out.append(c); continue }
                guard i < b.count else { throw fail() }
                let e = b[i]
                i += 1
                switch e {
                case UInt8(ascii: "n"): out.append(0x0a)
                case UInt8(ascii: "r"): out.append(0x0d)
                case UInt8(ascii: "t"): out.append(0x09)
                case UInt8(ascii: "b"): out.append(0x08)
                case UInt8(ascii: "f"): out.append(0x0c)
                case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): out.append(e)
                case UInt8(ascii: "u"): out.append(contentsOf: Array(String(try escaped()).utf8))
                default: throw fail()
                }
            }
            throw fail()
        }

        mutating func hex4() throws -> UInt32 {
            guard i + 4 <= b.count, let v = UInt32(String(decoding: b[i..<i + 4], as: UTF8.self), radix: 16) else { throw fail() }
            i += 4
            return v
        }

        /// One character, from one `\u` or a surrogate pair; half a pair becomes the replacement mark.
        mutating func escaped() throws -> Character {
            let hi = try hex4()
            if (0xD800..<0xDC00).contains(hi), i + 1 < b.count, b[i] == UInt8(ascii: "\\"), b[i + 1] == UInt8(ascii: "u") {
                let back = i
                i += 2
                let lo = try hex4()
                if (0xDC00..<0xE000).contains(lo) {
                    return Character(Unicode.Scalar(0x10000 + (hi - 0xD800) << 10 + (lo - 0xDC00))!)
                }
                i = back
            }
            return Character(Unicode.Scalar(hi) ?? "\u{FFFD}")
        }
    }
}
