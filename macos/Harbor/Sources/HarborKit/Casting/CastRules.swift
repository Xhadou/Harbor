import Foundation

/// What a receiver plays as it is (device-caps.ts).
public struct CastCaps: Equatable, Sendable {
    public var label: String
    public var maxHeight = 1080
    public var hevc = false, av1 = false, dolbyVision = false, hdr10 = false
    public var ac3 = false, eac3 = false, trueHD = false, dts = false, mkv = false

    init(_ label: String, _ maxHeight: Int = 1080, hevc: Bool = false, av1: Bool = false, dolbyVision: Bool = false, hdr10: Bool = false,
         ac3: Bool = false, eac3: Bool = false, trueHD: Bool = false, dts: Bool = false, mkv: Bool = false) {
        self.label = label; self.maxHeight = maxHeight; self.hevc = hevc; self.av1 = av1; self.dolbyVision = dolbyVision; self.hdr10 = hdr10
        self.ac3 = ac3; self.eac3 = eac3; self.trueHD = trueHD; self.dts = dts; self.mkv = mkv
    }

    static let fireTV = CastCaps("Fire TV", 2160, hevc: true, av1: true, dolbyVision: true, hdr10: true, ac3: true, eac3: true, trueHD: true, dts: true, mkv: true)
    static let samsung = #"\b(?:qn|un|gq|ue|qe|ks|ku|mu|ju|hu|eh|tu|au|bu|cu|du|ls)\d{2,3}[a-z]"#
    static let lg = #"\boled\d{2,3}|\bnano\d{2,3}|\bqned\d{2,3}|\b(?:ur|uq|up|um)\d{2,3}"#

    /// `kind` is chromecast, dlna, roku or airplay.
    public static func of(kind: String, name: String, model: String?) -> CastCaps {
        let text = "\(model ?? "") \(name)".lowercased()
        func has(_ rx: String) -> Bool { text.range(of: rx, options: .regularExpression) != nil }
        switch kind {
        case "roku":
            return CastCaps("Roku", 2160, hevc: true, dolbyVision: true, hdr10: true, ac3: true, eac3: true, dts: true, mkv: true)
        case "airplay":
            if has(#"apple\s*tv|appletv"#) { return CastCaps("Apple TV", 2160, hevc: true, dolbyVision: true, hdr10: true, ac3: true, eac3: true) }
            return CastCaps(has("homepod") ? "HomePod" : "AirPlay")
        case "dlna":
            if has(#"fire\s*tv"#) { return fireTV }
            if has("samsung|tizen") || has(samsung) { return CastCaps("Samsung Smart TV", ac3: true) }
            if has(#"\blg\b|webos|thinq"#) || has(lg) { return CastCaps("LG Smart TV", ac3: true) }
            if has("sony|bravia") || has(#"\b(?:kd|xbr|xr|kj)-?\d{2,3}"#) { return CastCaps("Sony Smart TV", ac3: true) }
            return CastCaps("DLNA TV", ac3: true, mkv: true)
        default:
            if has("nest hub max") { return CastCaps("Nest Hub Max") }
            if has("nest hub|home hub") { return CastCaps("Nest Hub", 720) }
            if has("chromecast.*ultra") { return CastCaps("Chromecast Ultra", 2160, hevc: true, hdr10: true, ac3: true, eac3: true) }
            if has("google tv") {
                if has("hd|1080"), !has("4k|2160") { return CastCaps("Chromecast with Google TV (HD)", hevc: true, hdr10: true, ac3: true, eac3: true) }
                return CastCaps("Chromecast with Google TV (4K)", 2160, hevc: true, dolbyVision: true, hdr10: true, ac3: true, eac3: true, trueHD: true, mkv: true)
            }
            if has(#"fire\s*tv|firetv|aftt|aftr|aftm"#) { return fireTV }
            return CastCaps("Chromecast")
        }
    }
}

/// Whether a film goes to a receiver as it is.
public enum CastFit {
    public enum Reason: Equatable, Sendable {
        case tooLarge(Int, Int)
        case format(String)

        /// "2160p above device max 1080p", "HEVC unsupported".
        public var words: (key: String, values: [String: Int]) {
            switch self {
            case let .tooLarge(has, most): (trKey("{resolution}p above device max {maxResolution}p"), ["resolution": has, "maxResolution": most])
            case let .format(key): (key, [:])
            }
        }
    }

    /// `height` is of the picture as it plays here, when it does.
    public static func reasons(_ name: String, height: Int? = nil, on c: CastCaps) -> [Reason] {
        let text = name.lowercased()
        func has(_ rx: String) -> Bool { text.range(of: rx, options: .regularExpression) != nil }
        var out: [Reason] = []
        let r = resolution(name, height: height)
        if r > c.maxHeight { out.append(.tooLarge(r, c.maxHeight)) }
        if has(#"dolby\s*vision|\bdv\b|\bdvhdr\b"#), !c.dolbyVision { out.append(.format(trKey("Dolby Vision unsupported"))) }
        if has(#"\bhdr10\+?\b|hdr10plus"#), !c.hdr10 { out.append(.format(trKey("HDR10 unsupported"))) }
        if has(#"\bav1\b"#), !c.av1 { out.append(.format(trKey("AV1 unsupported"))) }
        if has(#"\b(hevc|h\.?265|x265)\b"#), !c.hevc { out.append(.format(trKey("HEVC unsupported"))) }
        if has(#"\btruehd\b"#), !c.trueHD { out.append(.format(trKey("TrueHD audio unsupported"))) }
        if has(#"\bdts(-?hd|-?ma)?\b"#), !c.dts { out.append(.format(trKey("DTS audio unsupported"))) }
        if has(#"\beac3|e-?ac-?3|ddp\b"#), !c.eac3 { out.append(.format(trKey("E-AC-3 unsupported"))) }
        if has(#"\bac-?3|dd5|\bdolby\s*digital\b"#), !c.ac3 { out.append(.format(trKey("AC-3 audio unsupported"))) }
        if has(#"\b(mkv|matroska)\b"#), !c.mkv { out.append(.format(trKey("MKV container unsupported"))) }
        if !c.ac3, !c.eac3, !c.dts, !c.trueHD, !has(#"\b(aac|mp3|opus|vorbis|flac)\b"#) { out.append(.format(trKey("audio must be re-encoded"))) }
        return out
    }

    public static func resolution(_ name: String, height: Int? = nil) -> Int {
        if let height, height > 0 { return height >= 1800 ? 2160 : height >= 1300 ? 1440 : height >= 900 ? 1080 : height >= 600 ? 720 : 480 }
        let text = name.lowercased()
        func has(_ rx: String) -> Bool { text.range(of: rx, options: .regularExpression) != nil }
        if has(#"\b(2160p|4k|uhd|3840)\b"#) { return 2160 }
        if has(#"\b1440p\b"#) { return 1440 }
        if has(#"\b1080p|fhd\b"#) { return 1080 }
        if has(#"\b720p|hd\b"#) { return 720 }
        if has(#"\b480p|sd\b"#) { return 480 }
        return 1080
    }

    /// The sharpest of the other sources that the receiver plays as it is.
    public static func best(_ list: [ScoredStream], on c: CastCaps) -> ScoredStream? {
        var out: ScoredStream?
        for s in list where reasons(name(s.parsed), on: c).isEmpty {
            if out.map({ resolution(name(s.parsed)) > resolution(name($0.parsed)) }) ?? true { out = s }
        }
        return out
    }

    /// What a source says about itself.
    public static func name(_ p: ParsedStream) -> String {
        [p.parsedTitle, p.stream.name, p.stream.title, p.stream.description, p.stream.behaviorHints?.filename].compactMap(\.self).joined(separator: " ")
    }

    /// Files whose index may stand at the end play reliably only when ffmpeg hands them over.
    public static func needsRepacking(_ url: String, kind: String) -> Bool {
        guard ["chromecast", "dlna", "roku"].contains(kind) else { return false }
        let path = url.split(separator: "?", omittingEmptySubsequences: false)[0].lowercased()
        return ["mp4", "m4v", "mkv", "avi", "mov"].contains { path.hasSuffix(".\($0)") }
    }

    /// The type a receiver is told: from the address, else from the release's name (guessContentType).
    public static func contentType(_ url: String, name: String = "") -> String {
        let types = ["mp4": "video/mp4", "m4v": "video/mp4", "webm": "video/webm", "mkv": "video/x-matroska", "avi": "video/x-msvideo", "mov": "video/quicktime",
                     "m3u8": "application/vnd.apple.mpegurl", "mpd": "application/dash+xml", "ts": "video/mp2t"]
        for text in [url, name] {
            let path = text.split(separator: "?", omittingEmptySubsequences: false)[0].lowercased()
            if let end = path.split(separator: ".").last, let type = types[String(end)] { return type }
        }
        return "video/mp4"
    }
}

/// What went wrong and what to do about it, where Harbor knows (buildActionableCastError). All keys.
public struct CastHelp: Equatable, Sendable {
    public var title: String
    public var message: String
    public var steps: [String]

    static let again = trKey("Come back to Harbor and try casting again.")

    public static func about(_ error: String, kind: String) -> CastHelp? {
        func has(_ rx: String) -> Bool { error.range(of: rx, options: [.regularExpression, .caseInsensitive]) != nil }
        if kind == "roku" {
            if has("ROKU_ECP_BLOCKED|control by mobile apps|network access") {
                return CastHelp(title: trKey("Enable Roku Network Access"),
                    message: trKey("Your Roku is set to block control requests from apps on your network, so Harbor can't reach it. This is a one-time setting on the Roku."),
                    steps: [trKey("On your Roku remote, press Home."), trKey("Open Settings, then System, then Advanced system settings."),
                            trKey(#"Select "Control by mobile apps" and set Network access to "Default"."#), again])
            }
            if has("ROKU_ECP_NOT_FOUND") {
                return CastHelp(title: trKey("Couldn't reach this Roku"),
                    message: trKey("Harbor found something at this address that looked like a Roku, but it didn't respond like one. The device may be offline or another product picked up the same broadcast."),
                    steps: [trKey("Make sure the Roku is powered on and on the same Wi-Fi as your computer."), trKey("Close the cast menu and reopen it to rescan the network."),
                            trKey("If multiple Rokus appear, pick the one matching your TV's name.")])
            }
            if has("ROKU_MEDIA_ASSISTANT_MISSING|media assistant") {
                return CastHelp(title: trKey("Install Media Assistant"),
                    message: trKey("Roku changed its OS to block the built-in Media Player from accepting video from other apps. Media Assistant is a free channel built to take over that job. One-time install on your Roku and casting works."),
                    steps: [trKey("On your Roku, open Streaming Channels from the home screen."), trKey(#"Search for "Media Assistant" (channel ID 782875, free)."#),
                            trKey("Install it."), again])
            }
        }
        return has("ffmpeg") ? converter(message: trKey("Harbor uses ffmpeg to convert streams into formats TVs can play. It's a one-time install and Harbor will pick it up automatically.")) : nil
    }

    public static func converter(message: String) -> CastHelp {
        CastHelp(title: trKey("Install ffmpeg"), message: message,
                 steps: [trKey("Open a terminal and run: brew install ffmpeg"), trKey("Restart Harbor after the install completes."), trKey("Open the cast menu and try this device again.")])
    }
}
