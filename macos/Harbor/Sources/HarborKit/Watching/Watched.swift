import CZlib
import Foundation

/// Stremio's watched-episodes field on a series' library item (stremio-core WatchedBitField;
/// the Mac's stremio-watched.ts): "anchorVideoId:anchorLength:base64(zlib(bits))". Bit i is
/// the i-th video ordered by (season, episode, released); matching that order is what keeps
/// ticks on the same episodes in Stremio, on the Mac and here. Keys are "season:episode".
public enum WatchedBits {
    private static let maxBytes = 64 * 1024

    private static func releasedMs(_ v: Video) -> Int { v.released.flatMap(ISODate.instantMs) ?? .min }

    private static func ordered(_ videos: [Video]) -> [Video] {
        videos.map { ($0, releasedMs($0)) }
            .sorted { a, b in
                (a.0.season, a.0.episode, a.1) < (b.0.season, b.0.episode, b.1)
            }
            .map(\.0)
    }

    /// The watched episodes, or null when the field can't be read. With `strict`, also null
    /// when it can't be lined up with this episode list: a write built on that would move
    /// ticks to the wrong episodes.
    public static func decode(_ field: String?, _ videos: [Video], strict: Bool = false) -> Set<String>? {
        guard let field, !field.isEmpty, !videos.isEmpty else { return [] }
        let parts = field.split(on: ":")
        if parts.count < 3 { return nil }
        guard let anchorLength = Int32(parts[parts.count - 2]).map(Int.init), anchorLength > 0 else { return nil }
        let anchorVideoId = parts[0..<parts.count - 2].joined(separator: ":")
        guard let raw = base64(parts[parts.count - 1]), let bytes = try? inflate(raw) else { return nil }
        let sorted = ordered(videos)
        let anchorIdx = sorted.firstIndex { $0.id == anchorVideoId } ?? -1
        if strict && (anchorIdx < 0 || anchorLength > bytes.count * 8) { return nil }
        let offset = anchorLength - anchorIdx - 1
        func bit(_ i: Int) -> Bool { i >= 0 && i < bytes.count * 8 && (bytes[i >> 3] & (1 << UInt8(i & 7))) != 0 }
        return Set(sorted.indices.filter { bit($0 + offset) }.map { "\(sorted[$0].season):\(sorted[$0].episode)" })
    }

    public static func encode(_ keys: Set<String>, _ videos: [Video]) -> String? {
        if videos.isEmpty { return nil }
        let sorted = ordered(videos)
        var bytes = [UInt8](repeating: 0, count: (sorted.count + 7) / 8)
        var last = -1
        for (i, v) in sorted.enumerated() where keys.contains("\(v.season):\(v.episode)") {
            bytes[i >> 3] |= 1 << UInt8(i & 7)
            last = i
        }
        let anchor = max(0, last)
        guard let packed = try? deflate(bytes) else { return nil }
        return "\(sorted[anchor].id):\(anchor + 1):\(Data(packed).base64EncodedString())"
    }

    /// The field with `videoId` ticked; the field as it was when it already is; null when it can't be read.
    public static func withWatched(_ field: String?, _ videos: [Video], videoId: String) -> String? {
        guard let v = videos.first(where: { $0.id == videoId }), var keys = decode(field, videos, strict: true) else { return nil }
        return keys.insert("\(v.season):\(v.episode)").inserted ? encode(keys, videos) : field
    }

    /// Java's decoder doesn't need the padding.
    private static func base64(_ text: String) -> Data? {
        let pad = (4 - text.utf8.count % 4) % 4
        return Data(base64Encoded: text.contains("=") ? text : text + String(repeating: "=", count: pad))
    }

    struct ZlibError: Error {}

    /// zlib as Java's Inflater reads it: a stream that stops short gives what it held; bad data throws.
    static func inflate(_ input: Data) throws -> [UInt8] {
        var s = z_stream()
        guard inflateInit_(&s, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw ZlibError() }
        defer { inflateEnd(&s) }
        var out: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: 1024)
        var input = [UInt8](input)
        return try input.withUnsafeMutableBufferPointer { src in
            s.next_in = src.baseAddress
            s.avail_in = UInt32(src.count)
            while true {
                let (code, n) = chunk.withUnsafeMutableBufferPointer { dst -> (Int32, Int) in
                    s.next_out = dst.baseAddress
                    s.avail_out = UInt32(dst.count)
                    let code = CZlib.inflate(&s, Z_NO_FLUSH)
                    return (code, dst.count - Int(s.avail_out))
                }
                if code == Z_DATA_ERROR || code == Z_MEM_ERROR || code == Z_STREAM_ERROR { throw ZlibError() }
                out.append(contentsOf: chunk[0..<n])
                if out.count > maxBytes { throw ZlibError() }
                if code == Z_STREAM_END { return out }
                if n == 0 { return out }
            }
        }
    }

    static func deflate(_ input: [UInt8]) throws -> [UInt8] {
        var dest = [UInt8](repeating: 0, count: Int(compressBound(UInt(input.count))))
        var destLen = UInt(dest.count)
        guard compress2(&dest, &destLen, input, UInt(input.count), Z_DEFAULT_COMPRESSION) == Z_OK else { throw ZlibError() }
        return Array(dest[0..<Int(destLen)])
    }
}
