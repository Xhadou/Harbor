import Foundation

/// Why a picked source can't be opened, in plain words (streams/resolve.ts, picker-utils.ts translatePickerError).
public enum PickTrouble {
    /// What the source itself says, before anything is opened; nil: it may be tried. `services`: the profile has a
    /// key for one. `peers`: torrents may come from other viewers.
    public static func code(_ s: AddonStream, services: Bool, peers: Bool) -> String? {
        if let url = s.url, !url.isEmpty { return url == "#" ? "addon-not-configured" : nil }
        if s.opensPage { return "external-url-only" }
        if s.ytId?.isEmpty == false { return nil }
        if s.nzbUrl?.isEmpty == false { return "nzb-needs-external-player" }
        if s.infoHash?.isEmpty != false { return "no-source" }
        return services || peers ? nil : "direct-torrent-disabled"
    }

    /// A file for a download program: it can be listed, and never played.
    public static func isNzb(_ s: AddonStream) -> Bool { s.nzbUrl?.isEmpty == false && [s.url, s.ytId, s.infoHash, s.externalUrl].allSatisfy { $0?.isEmpty != false } }

    public static func key(_ code: String) -> String {
        switch code {
        case "no-debrid-configured": trKey("Add a debrid provider in Settings first.")
        case "remote-server-unreachable-strict": trKey("Remote streaming server unreachable. Strict mode is on, so local fallback is disabled.")
        case "remote-server-unreachable": trKey("Remote streaming server unreachable. Check the address in Settings > P2P & servers and that the server machine is online.")
        case "engine-no-peers": trKey("Couldn't prepare this P2P source. It may not have reachable peers. Try again or choose another source.")
        case "engine-not-ready": trKey("Harbor's peer-to-peer engine is warming up. This clears on its own in a few seconds, then Play works.")
        case "direct-torrent-disabled": trKey("Direct torrent streaming is turned off. Turn it on in Settings > P2P & servers to stream torrents without a debrid.")
        case "no-source": trKey("This stream has no playable source.")
        case "addon-not-configured": trKey("This addon isn't fully configured. Open its setup page and finish the wizard.")
        case "external-url-only": trKey("This source only opens in an external browser, not in Harbor's player.")
        case "youtube-only": trKey("This is a YouTube link, not a video file. Open it in a browser instead.")
        case "nzb-needs-external-player": trKey("This is a raw NZB file. It needs SABnzbd or NZBGet to download first, then play.")
        case "stream-proxy-start-failed": trKey("Could not start the local stream proxy. Pick another stream.")
        case "debrid-source-not-ready": trKey("This source isn't ready on your debrid yet. Try it again in a moment or pick another.")
        default: DebridWords.key(code)
        }
    }
}
