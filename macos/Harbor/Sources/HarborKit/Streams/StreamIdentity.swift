import Foundation

/// What decides whether two results are the same playback.
public enum StreamKey: Sendable, Hashable {
    case key(String)
    /// Nothing says where it plays, so there is no evidence it duplicates anything.
    case unique
}

public enum StreamIdentity {
    /// A hash names a torrent, not a provider's playback endpoint: season-pack links can pick different
    /// episodes without a file index showing it.
    public static func key(_ s: AddonStream) -> StreamKey {
        if JS.truthy(s.url) {
            return .key(
                stringifyArray([
                    .string("url"), .string(s.url!), s.behaviorHints?.proxyHeaders.map(JSON.object) ?? .null,
                    s.behaviorHints?.headers.map(JSON.object) ?? .null,
                ]))
        }
        if JS.truthy(s.infoHash) {
            return .key(
                stringifyArray([
                    .string("hash"), .string(JS.lowercased(s.infoHash!)), s.fileIdx.map { JSON(number: $0) } ?? .null,
                    s.fileMustInclude.map(JSON.string) ?? .null,
                ]))
        }
        if JS.truthy(s.ytId) { return .key("youtube:\(s.ytId!)") }
        if JS.truthy(s.externalUrl) { return .key("external:\(s.externalUrl!)") }
        return .unique
    }

    // MARK: JSON.stringify

    static func stringifyArray(_ items: [JSON]) -> String { "[" + items.map(stringify).joined(separator: ",") + "]" }

    /// `JSON.stringify` of a value that came from `JSON.parse`: the same text, key for key.
    static func stringify(_ j: JSON) -> String {
        switch j {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .number(let n):
            guard let d = Double(n), d.isFinite else { return "null" }
            return JS.string(d)
        case .string(let s): return quote(s)
        case .array(let a): return stringifyArray(a)
        case .object(let o): return "{" + orderedKeys(o).map { quote($0) + ":" + stringify(o[$0]!) }.joined(separator: ",") + "}"
        }
    }

    /// An object lists keys that are array indexes first, in numeric order, then the others as they came.
    private static func orderedKeys(_ o: JSON.Object) -> [String] {
        var indexes: [(UInt32, String)] = []
        var others: [String] = []
        for k in o.keys {
            if let n = arrayIndex(k) { indexes.append((n, k)) } else { others.append(k) }
        }
        return indexes.sorted { $0.0 < $1.0 }.map(\.1) + others
    }

    private static func arrayIndex(_ k: String) -> UInt32? {
        guard !k.isEmpty, k.utf8.count <= 10, k.utf8.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) else { return nil }
        if k.utf8.count > 1, k.utf8.first == 0x30 { return nil }
        guard let n = UInt64(k), n < 4_294_967_295 else { return nil }
        return UInt32(n)
    }

    private static func quote(_ s: String) -> String {
        var out = "\""
        for u in s.unicodeScalars {
            switch u.value {
            case 0x22: out += "\\\""
            case 0x5C: out += "\\\\"
            case 0x08: out += "\\b"
            case 0x0C: out += "\\f"
            case 0x0A: out += "\\n"
            case 0x0D: out += "\\r"
            case 0x09: out += "\\t"
            case 0..<0x20: out += "\\u" + String(format: "%04x", u.value)
            default: out.unicodeScalars.append(u)
            }
        }
        return out + "\""
    }
}

extension JSON {
    /// A number given as a double, in the text JavaScript prints it as.
    init(number d: Double) { self = .number(d.isFinite ? JS.string(d) : "null") }
}
