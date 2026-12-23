import Foundation

/// What the profile's services add to a list of sources.
public struct SourceServices: Sendable {
    public var slugs: [DebridSlug]
    public var holdings: [DebridHoldings]
    /// Their own torrents that hold the title.
    public var library: [AddonStream]

    public init(slugs: [DebridSlug] = [], holdings: [DebridHoldings] = [], library: [AddonStream] = []) {
        self.slugs = slugs; self.holdings = holdings; self.library = library
    }
}

/// Where a torrent comes from: the viewer's services, or other viewers' computers (streams/resolve.ts,
/// use-pick-handler.ts).
public enum SourceRoute: Hashable, Sendable {
    case peers
    /// The addon says no service has it, so peers are quicker; the services after them.
    case peersFirst
    case services(orPeers: Bool)

    public static func of(_ s: ParsedStream, by services: [DebridSlug], torrents: TorrentRules) -> SourceRoute {
        if services.isEmpty { return .peers }
        let held = isHeld(s, by: services), peers = !held && torrents.allows(s)
        return peers && StreamCached.hasUncachedMarker(s.stream) ? .peersFirst : .services(orPeers: peers)
    }

    /// A download takes its time anyway: what no service holds comes from peers where they are allowed.
    public static func ofDownload(_ s: ParsedStream, held: Bool, by services: [DebridSlug], torrents: TorrentRules) -> SourceRoute {
        if services.isEmpty { return .peers }
        return !held && torrents.allows(s) && StreamCached.isP2p(s.stream, cached: nil) ? .peers : .services(orPeers: false)
    }

    /// One of the services has it.
    public static func isHeld(_ s: ParsedStream, by services: [DebridSlug]) -> Bool {
        services.contains { s.cached[$0] == true || s.inLibrary[$0] == true }
    }

    /// It may start by itself: a link, what a service holds, and from peers only where the profile said so.
    public static func startsItself(_ s: ParsedStream, by services: [DebridSlug], torrents: TorrentRules, consent: Bool) -> Bool {
        TorrentSource(s.stream) == nil || isHeld(s, by: services) || (consent && torrents.allows(s))
    }

    /// Picked by hand it would come from peers, which is asked about first.
    public static func asks(_ s: ParsedStream, by services: [DebridSlug], torrents: TorrentRules, consent: Bool) -> Bool {
        guard TorrentSource(s.stream) != nil, !consent else { return false }
        return switch of(s, by: services, torrents: torrents) {
        case .peers, .peersFirst: true
        case .services: false
        }
    }
}

extension AddonStream {
    /// It is a page to look at, not a film.
    public var isPage: Bool { (url ?? "").isEmpty && (infoHash ?? "").isEmpty && !(externalUrl ?? "").isEmpty }

    /// What "Copy link" takes along: the link, or a magnet link for a torrent (copy-link-button.tsx).
    public var link: String? {
        for l in [url, externalUrl] { if let l, !l.isEmpty { return l } }
        guard let t = TorrentSource(self) else { return nil }
        var fields = [("xt", "urn:btih:\(t.infoHash)")]
        if let name = behaviorHints?.filename, !name.isEmpty { fields.append(("dn", name)) }
        return "magnet:?" + (fields + t.trackers.map { ("tr", $0) }).map { "\($0.0)=\($0.1.queryEncoded)" }.joined(separator: "&")
    }

    /// The address to show in a browser.
    public var webAddress: URL? {
        [url, externalUrl].compactMap(\.self).first { !$0.isEmpty }.flatMap(URL.init(string:)).flatMap { ["http", "https"].contains($0.scheme?.lowercased()) ? $0 : nil }
    }
}
