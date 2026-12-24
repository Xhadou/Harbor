import Foundation

public enum Resolution: String, Sendable, CaseIterable {
    case k4 = "4K", p1080 = "1080p", p720 = "720p", p480 = "480p", sd = "SD"
}

public enum HDRFormat: String, Sendable, CaseIterable {
    case hdr10 = "HDR10", hdr10Plus = "HDR10+", dv = "DV", dvHDR10 = "DV+HDR10", hlg = "HLG"
}

public enum Codec: String, Sendable, CaseIterable {
    case hevc = "HEVC", avc = "AVC", av1 = "AV1", vp9 = "VP9", mpeg2 = "MPEG2", other = "Other"
}

public enum AudioCodec: String, Sendable, CaseIterable {
    case atmos = "Atmos", trueHD = "TrueHD", dtsHDMA = "DTS-HD MA", dts = "DTS", ddPlus = "DD+"
    case ac3 = "AC3", aac = "AAC", opus = "Opus", flac = "FLAC", other = "Other"
}

public enum Source: String, Sendable, CaseIterable {
    case bluRay = "BluRay", remux = "REMUX", webDL = "WEB-DL", webRip = "WEBRip", bdRip = "BDRip"
    case hdRip = "HDRip", dvdRip = "DVDRip", hdtv = "HDTV", cam = "CAM", ts = "TS", hdts = "HDTS"
    case tc = "TC", scr = "SCR", other = "Other"

    /// A recording made in a cinema, which no later release of the film should be mistaken for.
    var isTheaterCapture: Bool { self == .cam || self == .ts || self == .hdts || self == .tc }
}

public enum Container: String, Sendable, CaseIterable {
    case mkv, mp4, m4v, avi, webm, mov, ts, wmv
}

public enum Tier: String, Sendable, CaseIterable {
    case k4DV = "4K_DV", k4HDR = "4K_HDR", k4 = "4K", p1080HDR = "1080p_HDR", p1080 = "1080p"
    case p720 = "720p", sd = "SD", rough = "ROUGH"
}

public enum DebridSlug: String, Sendable, CaseIterable, Hashable {
    case rd, tb, ad, pm, dl
}

public struct AudioInfo: Sendable, Hashable {
    public var codec: AudioCodec
    public var channels: Int
    public var bitDepth: Int?
}

/// What an addon sent for one source. Fields keep the meaning they have in the Stremio protocol.
public struct AddonStream: Sendable, Hashable {
    public struct BehaviorHints: Sendable, Hashable {
        public var bingeGroup: String?
        public var videoHash: String?
        public var videoSize: Double?
        public var filename: String?
        public var fileName: String?
        public var notWebReady: Bool?
        /// Kept as received: the order of the keys is part of how two playback links are told apart.
        public var proxyHeaders: JSON.Object?
        public var headers: JSON.Object?

        public init() {}
    }

    public struct Contributor: Sendable, Hashable {
        public var id: String
        public var name: String
        public init(id: String, name: String) {
            self.id = id
            self.name = name
        }
    }

    public var name: String?
    public var title: String?
    public var description: String?
    public var infoHash: String?
    public var fileIdx: Double?
    public var fileMustInclude: String?
    public var url: String?
    public var ytId: String?
    public var externalUrl: String?
    public var nzbUrl: String?
    public var behaviorHints: BehaviorHints?
    public var sources: [String]?
    public var availability: Double?
    public var addonId: String
    public var addonName: String
    public var addonUrl: String?
    public var addonPriority: Double?
    public var addonReturnIdx: Double?
    public var contributors: [Contributor]?

    public init(addonId: String, addonName: String) {
        self.addonId = addonId
        self.addonName = addonName
    }

    /// The hint a file name may be under, in the order the app reads them.
    public var hintedFilename: String? { behaviorHints?.filename ?? behaviorHints?.fileName }
}

extension AddonStream {
    /// Reads a stream as an addon writes it. A field of the wrong type is as good as absent.
    public init(json: JSON) {
        self.init(addonId: json["addonId"]?.string ?? "", addonName: json["addonName"]?.string ?? "")
        name = json["name"]?.string
        title = json["title"]?.string
        description = json["description"]?.string
        infoHash = json["infoHash"]?.string
        fileIdx = json["fileIdx"]?.double
        fileMustInclude = json["fileMustInclude"]?.string
        url = json["url"]?.string
        ytId = json["ytId"]?.string
        externalUrl = json["externalUrl"]?.string
        nzbUrl = json["nzbUrl"]?.string
        sources = json["sources"]?.array?.compactMap(\.string)
        availability = json["availability"]?.double
        addonUrl = json["addonUrl"]?.string
        addonPriority = json["addonPriority"]?.double
        addonReturnIdx = json["addonReturnIdx"]?.double
        contributors = json["contributors"]?.array?.compactMap { c in
            guard let id = c["id"]?.string, let n = c["name"]?.string else { return nil }
            return Contributor(id: id, name: n)
        }
        if let h = json["behaviorHints"]?.object {
            var b = BehaviorHints()
            b.bingeGroup = h["bingeGroup"]?.string
            b.videoHash = h["videoHash"]?.string
            b.videoSize = h["videoSize"]?.double
            b.filename = h["filename"]?.string
            b.fileName = h["fileName"]?.string
            b.notWebReady = h["notWebReady"]?.bool
            b.proxyHeaders = h["proxyHeaders"]?.object
            b.headers = h["headers"]?.object
            behaviorHints = b
        }
    }
}

/// A source with what the app read out of its text.
@dynamicMemberLookup
public struct ParsedStream: Sendable, Hashable {
    public var stream: AddonStream
    /// Where this stream stood in what the pipeline was given. It tells apart two streams that read alike.
    public var ordinal = 0
    public var parsedTitle: String
    public var episodeTitle: String?
    public var resolution: Resolution
    public var hdrFormat: HDRFormat?
    public var codec: Codec
    public var source: Source
    public var audio: AudioInfo
    public var audioLanguages: [String]
    public var size: Double?
    public var seeders: Double?
    public var cached: [DebridSlug: Bool]
    public var cacheVerified: [DebridSlug: Bool] = [:]
    public var inLibrary: [DebridSlug: Bool] = [:]
    public var container: Container?
    public var releaseGroup: String?
    public var releaseGroupNormalized: String?
    public var remux: Bool
    public var edition: String?
    public var year: Int?
    public var yearRange: [Int]?
    public var season: Int?
    public var episode: Int?
    public var episodeEnd: Int?
    public var seasonPack: Bool
    public var discIndex: Double?
    public var repackIteration: Double
    public var proper: Bool
    public var hardcoded: Bool
    public var animeHash: String?
    public var scamScore: Int

    public subscript<T>(dynamicMember path: KeyPath<AddonStream, T>) -> T { stream[keyPath: path] }

    /// Whether any debrid service is known to hold it.
    var isCachedAnywhere: Bool { cached.values.contains(true) }
}

public struct ScoreReason: Sendable, Hashable {
    public var signal: String
    public var delta: Double
}

@dynamicMemberLookup
public struct ScoredStream: Sendable, Hashable {
    public var parsed: ParsedStream
    public var score: Double
    public var reasons: [ScoreReason]
    public var tier: Tier

    public subscript<T>(dynamicMember path: KeyPath<ParsedStream, T>) -> T { parsed[keyPath: path] }
}

public struct RankedPicker: Sendable {
    public var primary: ScoredStream?
    public var byTier: [Tier: ScoredStream]
    public var all: [ScoredStream]
}

public struct Rejection: Sendable {
    public var stream: ParsedStream
    public var reason: String
}
