import Foundation

/// What a source's text says about whether a debrid service holds it, and which transport it is.
public enum StreamCached {
    static let uncachedMarker = JSRegex(
        #"\b(?:rd|ad|pm|dl|tb|oc)\s*download\b|\buncached\b|[\#u{2B07}\#u{23F3}\#u{231B}\#u{23EC}\#u{1F53D}\#u{2601}]"#, "iu")
    static let cachedMarker = JSRegex(#"[\#u{26A1}\#u{2705}]"#, "u")
    static let debridTag = JSRegex(
        #"\[(?:realdebrid|real-debrid|torbox|alldebrid|all-debrid|premiumize|debridlink|debrid-link|easydebrid|offcloud|rd|ad|pm|dl|tb|trb|oc|ed|putio)(?:\+|\#u{26A1}|\#u{2705}|\#u{2B07}|\#u{23F3}|\]|\s)"#,
        "iu")

    static func text(_ s: AddonStream) -> JSHaystack {
        JSHaystack("\(s.name ?? "") \(s.title ?? "") \(s.description ?? "")")
    }

    public static func hasUncachedMarker(_ s: AddonStream) -> Bool { uncachedMarker.test(text(s)) }
    public static func hasCachedMarker(_ s: AddonStream) -> Bool { cachedMarker.test(text(s)) }
    public static func hasDebridMarker(_ s: AddonStream) -> Bool {
        let h = text(s)
        return debridTag.test(h) || uncachedMarker.test(h) || cachedMarker.test(h)
    }

    /// Whether it plays at once: a link that is not marked as waiting, or held by an active debrid service.
    public static func isCached(_ s: ParsedStream, _ active: [DebridSlug]) -> Bool {
        (s.stream.url != nil && !hasUncachedMarker(s.stream)) || active.contains { s.cached[$0] == true }
    }

    /// A torrent with no sign of a debrid service behind it.
    public static func isP2p(_ s: AddonStream, cached: [DebridSlug: Bool]?) -> Bool {
        if !JS.truthy(s.infoHash) { return false }
        if let cached, cached.values.contains(true) { return false }
        let h = text(s)
        return !debridTag.test(h) && !cachedMarker.test(h)
    }
}

public enum StreamMode: String, Sendable {
    case both, addons, p2p
}

/// Anything a transport preference can be applied to: a stream as an addon sent it, or as it was parsed.
public protocol StreamModeCandidate {
    var addonStream: AddonStream { get }
    var cachedFlags: [DebridSlug: Bool]? { get }
}

extension AddonStream: StreamModeCandidate {
    public var addonStream: AddonStream { self }
    public var cachedFlags: [DebridSlug: Bool]? { nil }
}

extension ParsedStream: StreamModeCandidate {
    public var addonStream: AddonStream { stream }
    public var cachedFlags: [DebridSlug: Bool]? { cached }
}

public enum StreamModes {
    private static let videoFileExtension = JSRegex(
        #"\.(?:mkv|mp4|avi|mov|m4v|webm|ts|m3u8|mpd|flv|wmv|m2ts|mpg|mpeg|ogv|3gp)(?:[?#]|$)"#, "i")
    private static let httpURL = JSRegex(#"^(?:https?:)?\/\/"#, "i")

    public static func hasVideoFileExtension(_ value: String?) -> Bool {
        videoFileExtension.test(JS.trim(value ?? ""))
    }

    private static func hasProxyHeaders(_ v: JSON.Object?) -> Bool {
        guard let v else { return false }
        return (v["request"]?.object?.isEmpty == false) || (v["response"]?.object?.isEmpty == false)
    }

    /// Whether a result that is not a torrent carries enough to be played inside the app. A plain web link
    /// proves nothing: addons sometimes put a watch page where a media file belongs.
    public static func hasDirectMediaEvidence(_ c: some StreamModeCandidate) -> Bool {
        let stream = c.addonStream
        let hints = stream.behaviorHints
        let url = JS.trim(stream.url ?? "")
        let filename = hints?.filename ?? hints?.fileName
        if hasVideoFileExtension(url) || hasVideoFileExtension(filename) { return true }
        if let size = hints?.videoSize, size.isFinite, size > 0 { return true }
        if hints?.notWebReady == true || hasProxyHeaders(hints?.proxyHeaders) || hints?.headers?.isEmpty == false {
            return true
        }
        if !url.isEmpty, url != "#", !httpURL.test(url) { return true }
        return JS.truthy(stream.infoHash) && !StreamCached.isP2p(stream, cached: c.cachedFlags)
    }

    /// Applies the transport preference without letting external results hide valid torrents. When the
    /// preferred transport has nothing, everything stays visible so the picker is never empty for it.
    public static func filter<T: StreamModeCandidate>(_ streams: [T], mode: String?) -> [T] {
        if mode == "p2p" {
            let p2p = streams.filter { StreamCached.isP2p($0.addonStream, cached: $0.cachedFlags) }
            return p2p.isEmpty ? streams : p2p
        }
        if mode != "addons" { return streams }
        let nonP2p = streams.filter { !StreamCached.isP2p($0.addonStream, cached: $0.cachedFlags) }
        return nonP2p.contains(where: { hasDirectMediaEvidence($0) }) ? nonP2p : streams
    }
}
