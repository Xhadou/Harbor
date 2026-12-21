import Foundation

/// A viewer's own filter over the sources: every part that is set has to hold.
public struct CustomStreamFilter: Sendable, Hashable {
    public var id: String
    public var name: String
    public var resolution: [String]?
    public var source: [String]?
    public var codec: [String]?
    public var audio: [String]?
    public var requireHdr: Bool?
    public var cachedOnly: Bool?
    public var minSeeders: Double?
    public var maxSizeGb: Double?

    public init(
        id: String, name: String, resolution: [String]? = nil, source: [String]? = nil, codec: [String]? = nil,
        audio: [String]? = nil, requireHdr: Bool? = nil, cachedOnly: Bool? = nil, minSeeders: Double? = nil,
        maxSizeGb: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.resolution = resolution
        self.source = source
        self.codec = codec
        self.audio = audio
        self.requireHdr = requireHdr
        self.cachedOnly = cachedOnly
        self.minSeeders = minSeeders
        self.maxSizeGb = maxSizeGb
    }
}

public enum CustomStreamFilters {
    private static func isPositive(_ v: Double?) -> Bool { v.map { $0 > 0 } ?? false }
    private static func set(_ v: [String]?) -> Bool { v.map { !$0.isEmpty } ?? false }

    public static func isEmpty(_ f: CustomStreamFilter) -> Bool {
        !(set(f.resolution) || set(f.source) || set(f.codec) || set(f.audio) || f.requireHdr == true || f.cachedOnly == true
            || isPositive(f.minSeeders) || isPositive(f.maxSizeGb))
    }

    public static func matches(_ s: ParsedStream, _ f: CustomStreamFilter) -> Bool {
        if set(f.resolution), !f.resolution!.contains(s.resolution.rawValue) { return false }
        if set(f.source), !f.source!.contains(s.source.rawValue) { return false }
        if set(f.codec), !f.codec!.contains(s.codec.rawValue) { return false }
        if set(f.audio), !f.audio!.contains(s.audio.codec.rawValue) { return false }
        if f.requireHdr == true, s.hdrFormat == nil { return false }
        if f.cachedOnly == true, !(s.cached.values.contains(true) || s.inLibrary.values.contains(true)) { return false }
        if isPositive(f.minSeeders), s.seeders == nil || s.seeders! < f.minSeeders! { return false }
        if isPositive(f.maxSizeGb), let size = s.size, size > f.maxSizeGb! * 1_073_741_824 { return false }
        return true
    }

    private static func summarize(_ values: [String]?) -> String? {
        guard let values, !values.isEmpty else { return nil }
        return values.count == 1 ? values[0] : "\(values[0]) +\(values.count - 1)"
    }

    public static func summary(_ f: CustomStreamFilter) -> String {
        if isEmpty(f) { return "Any" }
        var parts: [String] = []
        for v in [f.resolution, f.source, f.codec, f.audio] {
            if let text = summarize(v), !text.isEmpty { parts.append(text) }
        }
        if f.requireHdr == true { parts.append("HDR") }
        if f.cachedOnly == true { parts.append("Cached") }
        if isPositive(f.minSeeders) { parts.append("\(JS.string(f.minSeeders!))+ seeds") }
        if isPositive(f.maxSizeGb) { parts.append("<= \(JS.string(f.maxSizeGb!)) GB") }
        return parts.joined(separator: " / ")
    }
}
