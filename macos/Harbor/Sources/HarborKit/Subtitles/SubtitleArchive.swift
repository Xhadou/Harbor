import CZlib
import Foundation

/// The subtitles inside a downloaded zip (extractSafeSubtitleEntries in subtitles/prepare.ts). The
/// archive comes from a stranger: sizes are counted as it unpacks rather than believed, a path that
/// climbs out or an archive within the archive refuses the whole of it, and nothing is written.
enum SubtitleArchive {
    static let inflatedLimit = 32 << 20, entryLimit = 100, fileLimit = 4 << 20
    static let subtitles: Set<String> = ["srt", "vtt", "ass", "ssa"]
    private static let archives: Set<String> = ["zip", "rar", "7z", "gz", "tgz", "bz2", "xz", "tar"]

    static func isZip(_ d: some Collection<UInt8>) -> Bool {
        let h = Array(d.prefix(4))
        return h.count == 4 && h[0] == 0x50 && h[1] == 0x4B && [[3, 4], [5, 6], [7, 8]].contains([h[2], h[3]])
    }

    static func ext(_ name: String) -> String {
        let base = name.split(maxSplits: 1, omittingEmptySubsequences: false) { $0 == "?" || $0 == "#" }.first.map(String.init) ?? ""
        return base.contains(".") ? base.substringAfterLast(".").lowercased() : ""
    }

    private static func isSafe(_ name: String) -> Bool {
        if name.isEmpty || name.contains("\0") { return false }
        let n = name.replacingOccurrences(of: "\\", with: "/")
        return !n.hasPrefix("/") && !n.contains(/^[A-Za-z]:\//) && !n.split(separator: "/").contains("..")
    }

    static func entries(_ data: Data) throws(SubtitleProblem) -> [(name: String, bytes: Data)] {
        let b = [UInt8](data)
        func u16(_ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 }
        func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
        // The end record, behind at most a comment.
        guard isZip(b), b.count >= 22,
              let end = stride(from: b.count - 22, through: max(0, b.count - 65_557), by: -1).first(where: {
                  b[$0] == 0x50 && b[$0 + 1] == 0x4B && b[$0 + 2] == 5 && b[$0 + 3] == 6 && $0 + 22 + u16($0 + 20) <= b.count
              }) else { throw .badArchive }
        let count = u16(end + 10)
        guard count <= entryLimit else { throw .badArchive }
        var at = u32(end + 16), total = 0
        var out: [(String, Data)] = []
        for _ in 0..<count {
            guard at + 46 <= b.count, u32(at) == 0x0201_4B50 else { throw .badArchive }
            let flags = u16(at + 8), method = u16(at + 10), packed = u32(at + 20), local = u32(at + 42)
            let nameEnd = at + 46 + u16(at + 28)
            guard nameEnd <= b.count else { throw .badArchive }
            let raw = Data(b[(at + 46)..<nameEnd])
            let name = String(validating: raw, as: UTF8.self) ?? String(decoding: raw, as: UTF8.self)
            at = nameEnd + u16(at + 30) + u16(at + 32)
            guard isSafe(name), !archives.contains(ext(name)) else { throw .badArchive }
            guard subtitles.contains(ext(name)) else { continue }
            guard flags & 1 == 0, local + 30 <= b.count, u32(local) == 0x0403_4B50 else { throw .badArchive }
            let from = local + 30 + u16(local + 26) + u16(local + 28)
            guard from + packed <= b.count else { throw .badArchive }
            let body = Data(b[from..<(from + packed)])
            let file: Data
            switch method {
            case 0: file = body
            case 8:
                guard let d = inflate(body, window: -MAX_WBITS, limit: fileLimit) else { throw .tooLarge }
                file = d
            default: throw .badArchive
            }
            total += file.count
            guard file.count <= fileLimit, total <= inflatedLimit else { throw .tooLarge }
            guard !isZip(file) else { throw .badArchive }
            out.append((name, file))
        }
        guard !out.isEmpty else { throw .noSubtitle }
        return out
    }

    /// Unpacked, or nil for damaged data and anything past `limit`. `window` is zlib's: negative for
    /// a zip's bare stream, 31 for gzip.
    static func inflate(_ input: Data, window: Int32, limit: Int) -> Data? {
        var s = z_stream()
        guard inflateInit2_(&s, window, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
        defer { inflateEnd(&s) }
        var src = [UInt8](input), chunk = [UInt8](repeating: 0, count: 64 << 10), out = Data()
        return src.withUnsafeMutableBufferPointer { p -> Data? in
            s.next_in = p.baseAddress
            s.avail_in = UInt32(p.count)
            while true {
                let (code, n) = chunk.withUnsafeMutableBufferPointer { d -> (Int32, Int) in
                    s.next_out = d.baseAddress
                    s.avail_out = UInt32(d.count)
                    let code = CZlib.inflate(&s, Z_NO_FLUSH)
                    return (code, d.count - Int(s.avail_out))
                }
                out.append(contentsOf: chunk[0..<n])
                if out.count > limit { return nil }
                if code == Z_STREAM_END { return out }
                if code != Z_OK || n == 0 && s.avail_in == 0 { return nil }
            }
        }
    }
}
