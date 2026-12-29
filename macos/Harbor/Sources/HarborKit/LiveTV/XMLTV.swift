import CZlib
import Foundation

/// Reads an XMLTV guide piece by piece as it arrives, plain or gzipped (src/lib/iptv/xmltv.ts): what is held is
/// the unfinished end of the last piece and the packed guide, never the file.
final class XMLTVReader {
    private(set) var guide: GuideBuilder
    private var rest: [UInt8] = []
    private var inflater: Inflater?
    private var started = false
    private var first = Data()
    private var unpacked = 0
    /// A small file can unpack to anything.
    static let maxUnpacked = 2 << 30
    private static let maxBlock = 1 << 20

    init(limits: GuideBuilder.Limits = .init()) { guide = GuideBuilder(limits: limits) }

    func feed(_ data: Data) throws {
        var data = data
        if !started {
            // Two bytes tell a gzipped file.
            first.append(data)
            if first.count < 2 { return }
            data = first
            first = Data()
            started = true
            if data.starts(with: [0x1F, 0x8B]) { inflater = Inflater() }
        }
        guard let inflater else { return take(data) }
        try inflater.feed(data) {
            unpacked += $0.count
            if unpacked > Self.maxUnpacked { throw LiveFailure("EPG exceeds 200MB limit") }
            take($0)
        }
    }

    func finish() { take(first); drain(); rest = [] }

    private func take(_ bytes: some Sequence<UInt8>) {
        rest.append(contentsOf: bytes)
        if rest.count >= 256 << 10 { drain() }
    }

    static func parse(_ text: String, limits: GuideBuilder.Limits = .init()) -> GuideBuilder {
        let r = XMLTVReader(limits: limits)
        r.take(text.utf8)
        r.finish()
        return r.guide
    }

    private typealias Bytes = UnsafeRawBufferPointer

    private func drain() {
        var done = 0
        rest.withUnsafeBytes { b in
            var i = 0
            while let lt = Self.find(b, i, b.count, UInt8(ascii: "<")) {
                i = lt
                done = lt
                if Self.starts(b, i, "<channel ") {
                    guard let end = Self.find(b, i, b.count, "</channel>") else { break }
                    channel(b, i..<end)
                    i = end + 10
                } else if Self.starts(b, i, "<programme") {
                    guard let open = Self.find(b, i, b.count, UInt8(ascii: ">")), let end = Self.find(b, open, b.count, "</programme>") else { break }
                    programme(b, i..<end)
                    i = end + 12
                } else if b.count - i < 10 {
                    break
                } else {
                    i += 1
                }
                done = i
            }
            if Self.find(b, i, b.count, UInt8(ascii: "<")) == nil { done = b.count }
            // A block that never ends is not kept.
            if b.count - done > Self.maxBlock { done += 1 }
        }
        rest.removeFirst(done)
    }

    private func channel(_ b: Bytes, _ r: Range<Int>) {
        guard let id = Self.attribute(b, r, "id=\"") else { return }
        guide.channel(id, name: Self.child(b, r, "<display-name", "</display-name>"), icon: Self.childIcon(b, r))
    }

    private func programme(_ b: Bytes, _ r: Range<Int>) {
        guard let start = Self.attribute(b, r, "start=\""), let stop = Self.attribute(b, r, "stop=\""), let channel = Self.attribute(b, r, "channel=\""),
              let from = Self.time(start), let to = Self.time(stop), guide.wants(startMs: from, endMs: to) else { return }
        guide.add(channel, Programme(
            title: Self.child(b, r, "<title", "</title>") ?? "Untitled", description: Self.child(b, r, "<desc", "</desc>"),
            category: Self.child(b, r, "<category", "</category>"), icon: Self.childIcon(b, r), startMs: from, endMs: to))
    }

    // MARK: Bytes

    private static func starts(_ b: Bytes, _ i: Int, _ s: StaticString) -> Bool {
        b.count - i >= s.utf8CodeUnitCount && memcmp(b.baseAddress! + i, s.utf8Start, s.utf8CodeUnitCount) == 0
    }
    private static func find(_ b: Bytes, _ from: Int, _ to: Int, _ c: UInt8) -> Int? {
        guard from < to, let p = memchr(b.baseAddress! + from, Int32(c), to - from) else { return nil }
        return UnsafeRawPointer(p) - b.baseAddress!
    }
    private static func find(_ b: Bytes, _ from: Int, _ to: Int, _ s: StaticString) -> Int? {
        guard to - from >= s.utf8CodeUnitCount, let p = memmem(b.baseAddress! + from, to - from, s.utf8Start, s.utf8CodeUnitCount) else { return nil }
        return UnsafeRawPointer(p) - b.baseAddress!
    }

    /// `name="…"` where a word starts; `name` with its `="`.
    private static func attribute(_ b: Bytes, _ r: Range<Int>, _ name: StaticString) -> String? {
        var i = r.lowerBound
        while let at = find(b, i, r.upperBound, name) {
            let from = at + name.utf8CodeUnitCount
            let before = at > r.lowerBound ? b[at - 1] : 0x20
            let word = (before >= 0x30 && before <= 0x39) || (before | 0x20 >= 0x61 && before | 0x20 <= 0x7A) || before == 0x5F
            if !word, let end = find(b, from, r.upperBound, UInt8(ascii: "\"")) { return String(decoding: b[from..<end], as: UTF8.self) }
            i = from
        }
        return nil
    }

    private static func child(_ b: Bytes, _ r: Range<Int>, _ open: StaticString, _ close: StaticString) -> String? {
        guard let at = find(b, r.lowerBound, r.upperBound, open), let from = find(b, at, r.upperBound, UInt8(ascii: ">")),
              let to = find(b, from, r.upperBound, close) else { return nil }
        let s = String(decoding: b[(from + 1)..<to], as: UTF8.self)
        return JS.trim(find(b, from, to, UInt8(ascii: "&")) == nil && find(b, from + 1, to, UInt8(ascii: "<")) == nil ? s : decoded(s)).given
    }

    private static func childIcon(_ b: Bytes, _ r: Range<Int>) -> String? {
        guard let at = find(b, r.lowerBound, r.upperBound, "<icon"), let to = find(b, at, r.upperBound, UInt8(ascii: ">")) else { return nil }
        return attribute(b, at..<to, "src=\"")
    }

    private static let cdata = JSRegex(#"<!\[CDATA\[([\s\S]*?)\]\]>"#, "g")
    private static let entity = JSRegex(#"&(?:(lt|gt|quot|apos)|#x([0-9a-fA-F]+)|#(\d+));"#, "g")

    static func decoded(_ s: String) -> String {
        let plain = cdata.replacing(in: s) { h, m in h.string(m.range(1)!) }
        return entity.replacing(in: plain) { h, m in
            if let named = m.range(1) { return ["lt": "<", "gt": ">", "quot": "\"", "apos": "'"][h.string(named)] }
            let code = m.range(2).flatMap { UInt32(h.string($0), radix: 16) } ?? m.range(3).flatMap { UInt32(h.string($0)) }
            return code.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? "\u{FFFD}"
        }.replacingOccurrences(of: "&amp;", with: "&")
    }

    /// `20261223180000 +0530` in milliseconds; without a zone it is UTC.
    static func time(_ s: String) -> Int? {
        let u = Array(s.utf8)
        guard u.count >= 14, u[..<14].allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) else { return nil }
        func n(_ a: Int, _ c: Int) -> Int { u[a..<(a + c)].reduce(0) { $0 * 10 + Int($1 - 0x30) } }
        var i = 14
        while i < u.count, u[i] == 0x20 || (u[i] >= 0x09 && u[i] <= 0x0D) { i += 1 }
        var offset = 0
        if u.count >= i + 5, u[i] == UInt8(ascii: "+") || u[i] == UInt8(ascii: "-"), u[(i + 1)..<(i + 5)].allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) {
            offset = (n(i + 1, 2) * 60 + n(i + 3, 2)) * (u[i] == UInt8(ascii: "-") ? -1 : 1)
        }
        // Days from 1970, months and days past their end carrying over as in JavaScript.
        let month = n(4, 2) - 1
        let year = n(0, 4) + (month < 0 ? -1 : month / 12), m = (month + 12) % 12
        let y = m < 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400, yoe = y - era * 400
        let days = era * 146097 + yoe * 365 + yoe / 4 - yoe / 100 + (153 * ((m + 10) % 12) + 2) / 5 - 719468 + n(6, 2) - 1
        return ((days * 24 + n(8, 2)) * 60 + n(10, 2) - offset) * 60_000 + n(12, 2) * 1000
    }
}

/// A gzip stream, unpacked as it arrives.
private final class Inflater {
    private var z = z_stream()
    private var ended = false
    private var out = [UInt8](repeating: 0, count: 256 << 10)

    init() { inflateInit2_(&z, 15 + 16, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) }
    deinit { inflateEnd(&z) }

    func feed(_ data: Data, _ take: (ArraySlice<UInt8>) throws -> Void) throws {
        if ended { return }
        var input = [UInt8](data)
        try input.withUnsafeMutableBufferPointer { b in
            z.next_in = b.baseAddress
            z.avail_in = UInt32(b.count)
            repeat {
                let (status, made) = out.withUnsafeMutableBufferPointer { o -> (Int32, Int) in
                    z.next_out = o.baseAddress
                    z.avail_out = UInt32(o.count)
                    return (inflate(&z, Z_NO_FLUSH), o.count - Int(z.avail_out))
                }
                try take(out[0..<made])
                if status == Z_STREAM_END {
                    // Files put together from several go on with the next.
                    if z.avail_in == 0 || inflateReset(&z) != Z_OK { ended = z.avail_in > 0; return }
                } else if status == Z_BUF_ERROR {
                    return
                } else if status != Z_OK {
                    throw LiveFailure("The guide is damaged.")
                }
            } while z.avail_in > 0 || z.avail_out == 0
        }
    }
}
