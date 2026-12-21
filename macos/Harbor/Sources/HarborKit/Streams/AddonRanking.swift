import Foundation

/// The parts of an installed addon the stream rules look at.
public struct AddonDescriptor: Sendable, Hashable {
    public var manifestId: String?
    public var manifestName: String?
    /// Resource names: a resource written as a bare string is its own name.
    public var resourceNames: [String]
    public var transportUrl: String

    public init(manifestId: String?, manifestName: String?, resourceNames: [String], transportUrl: String) {
        self.manifestId = manifestId
        self.manifestName = manifestName
        self.resourceNames = resourceNames
        self.transportUrl = transportUrl
    }
}

public enum AddonFamily: String, Sendable {
    case aiostreams, aiostatus, mediafusion, torrentio, comet, other
}

public enum AddonRanking {
    private static let aiostatus = JSRegex(#"aiostatus|aio[\s\-]?status|--status--|stremio[\s\-]?status"#)
    private static let aiostreams = JSRegex(#"aiostreams|aio[\s\-]?streams"#)

    public static func family(_ a: AddonDescriptor) -> AddonFamily {
        let h = JSHaystack(
            "\(JS.lowercased(a.manifestId ?? "")) \(JS.lowercased(a.manifestName ?? "")) \(JS.lowercased(a.transportUrl))")
        if aiostatus.test(h) { return .aiostatus }
        if aiostreams.test(h) { return .aiostreams }
        if JSRegex("mediafusion").test(h) { return .mediafusion }
        if JSRegex("comet").test(h) { return .comet }
        if JSRegex("torrentio").test(h) { return .torrentio }
        return .other
    }

    public static func isRanked(_ a: AddonDescriptor) -> Bool { family(a) == .aiostreams }
    public static func isStatusOnly(_ a: AddonDescriptor) -> Bool { family(a) == .aiostatus }

    /// Stremio's own Local Files addon, which lives on the loopback of Stremio's app and cannot answer here.
    public static func isStremioLocal(_ a: AddonDescriptor) -> Bool {
        JS.lowercased(a.manifestId ?? "") == "org.stremio.local" || JS.lowercased(a.transportUrl).contains("/local-addon/")
    }

    /// TorBox took its hosted addon down; its playback and cache checks go through its API instead.
    public static func isRetiredTorbox(_ a: AddonDescriptor) -> Bool {
        JS.lowercased(a.manifestId ?? "") == "app.torbox.stremio" || JS.lowercased(a.transportUrl).contains("stremio.torbox.app")
    }

    public static func declaresStream(_ a: AddonDescriptor) -> Bool { a.resourceNames.contains("stream") }

    public static func key(_ a: AddonDescriptor) -> String {
        let id = JS.lowercased(JS.trim(a.manifestId ?? ""))
        return id.isEmpty ? "host:\(hostOf(a.transportUrl))" : id
    }

    /// Where each addon stands in the viewer's chosen order; those not in it follow, in their own order.
    public struct Ranker: Sendable {
        let position: [String: Int]
        let base: Int
        public func rank(index: Int, addon: AddonDescriptor) -> Int { position[AddonRanking.key(addon)] ?? base + index }
    }

    public static func resolveRanks(_ addons: [AddonDescriptor], prefs: [String]) -> Ranker? {
        if prefs.isEmpty { return nil }
        if addons.filter(declaresStream).count < 2 { return nil }
        var pos: [String: Int] = [:]
        for (i, k) in prefs.enumerated() { pos[k] = i }
        return Ranker(position: pos, base: prefs.count)
    }

    // MARK: Hosts

    private static let specialPorts: [String: Int?] = ["http": 80, "https": 443, "ws": 80, "wss": 443, "ftp": 21, "file": nil]

    /// `new URL(url).host`, or the text itself when it is not a URL. Hosts are not converted from Unicode to
    /// their ASCII form.
    public static func hostOf(_ url: String) -> String {
        var u = Array(JS.trimURL(url).utf16).filter { $0 != 9 && $0 != 10 && $0 != 13 }
        guard let colon = u.firstIndex(of: 0x3A), colon > 0 else { return url }
        let schemeUnits = u[..<colon]
        guard let first = schemeUnits.first, isAlpha(first), schemeUnits.allSatisfy({ isAlpha($0) || isDigit($0) || $0 == 0x2B || $0 == 0x2D || $0 == 0x2E })
        else { return url }
        let scheme = String(decoding: schemeUnits, as: UTF16.self).lowercased()
        let special = specialPorts.keys.contains(scheme)
        var rest = Array(u[(colon + 1)...])
        if special { rest = rest.map { $0 == 0x5C ? 0x2F : $0 } }
        let hasAuthority = rest.count >= 2 && rest[0] == 0x2F && rest[1] == 0x2F
        if !hasAuthority {
            if !special || scheme == "file" { return "" }
            // `http:example.com` is read as `http://example.com`, after any run of slashes.
            var i = 0
            while i < rest.count, rest[i] == 0x2F { i += 1 }
            rest = Array(rest[i...])
        } else {
            var i = 0
            if special, scheme != "file" { while i < rest.count, rest[i] == 0x2F { i += 1 } } else { i = 2 }
            rest = Array(rest[i...])
        }
        u = rest
        var end = u.count
        for (i, c) in u.enumerated() where c == 0x2F || c == 0x3F || c == 0x23 {
            end = i
            break
        }
        var authority = Array(u[..<end])
        if let at = authority.lastIndex(of: 0x40) { authority = Array(authority[(at + 1)...]) }
        var host = authority
        var port: [UInt16] = []
        if let c = authority.lastIndex(of: 0x3A), !(authority.first == 0x5B && !authority[..<c].contains(0x5D)) {
            if authority.first == 0x5B, let close = authority.lastIndex(of: 0x5D), close > c {
                host = authority
            } else {
                host = Array(authority[..<c])
                port = Array(authority[(c + 1)...])
            }
        }
        if special, scheme != "file", host.isEmpty { return url }
        if !port.isEmpty {
            guard port.allSatisfy(isDigit), let n = Int(String(decoding: port, as: UTF16.self)), n <= 65535 else { return url }
            if let def = specialPorts[scheme], def == n { port = [] } else { port = Array(String(n).utf16) }
        }
        var hostText = String(decoding: host, as: UTF16.self)
        if special {
            hostText = hostText.lowercased()
            let forbidden: Set<Character> = [" ", "#", "%", "/", ":", "<", ">", "?", "@", "[", "\\", "]", "^", "|"]
            let bracketed = hostText.hasPrefix("[") && hostText.hasSuffix("]")
            if !bracketed, hostText.contains(where: { forbidden.contains($0) || $0.asciiValue.map { $0 < 0x20 || $0 == 0x7F } == true }) {
                return url
            }
        }
        return port.isEmpty ? hostText : hostText + ":" + String(decoding: port, as: UTF16.self)
    }

    private static func isAlpha(_ c: UInt16) -> Bool { (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) }
    private static func isDigit(_ c: UInt16) -> Bool { c >= 0x30 && c <= 0x39 }
}

/// Moves what the viewer ranked ahead of what scored well, when they asked for that.
public enum StreamPriority {
    private static let maxSafe = 9_007_199_254_740_991.0
    private static func pri(_ s: ScoredStream) -> Double { s.addonPriority ?? maxSafe }

    /// Streams are told apart by `ordinal`, so those given must have distinct ones.
    public static func apply(_ picker: RankedPicker, active: Bool, activeDebrids: [DebridSlug]) -> RankedPicker {
        if !active { return picker }
        let all = StreamScoring.stableSorted(picker.all) { pri($0) - pri($1) }
        if zip(all, picker.all).allSatisfy({ $0.parsed.ordinal == $1.parsed.ordinal }) { return picker }
        return RankedPicker(
            primary: promote(picker.primary, all, activeDebrids), byTier: rebuildTiers(all, activeDebrids), all: all)
    }

    private static func rebuildTiers(_ all: [ScoredStream], _ debrids: [DebridSlug]) -> [Tier: ScoredStream] {
        var out: [Tier: ScoredStream] = [:]
        for s in all where out[s.tier] == nil && StreamCached.isCached(s.parsed, debrids) { out[s.tier] = s }
        for s in all where out[s.tier] == nil { out[s.tier] = s }
        return out
    }

    private static func promote(_ current: ScoredStream?, _ all: [ScoredStream], _ debrids: [DebridSlug]) -> ScoredStream? {
        guard let current else { return nil }
        let target = pri(current)
        let needCached = StreamCached.isCached(current.parsed, debrids)
        for s in all {
            if pri(s) >= target { return current }
            if s.source.isTheaterCapture { continue }
            if needCached, !StreamCached.isCached(s.parsed, debrids) { continue }
            return s
        }
        return current
    }
}
