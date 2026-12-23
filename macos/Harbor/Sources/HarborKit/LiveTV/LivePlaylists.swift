import Foundation

/// The playlists added to Live TV. They hold sign-ins, so they are kept and travel as one: in the Keychain
/// here and in the profile's vault, each profile its own or the primary's (account-signins.ts).
public enum LivePlaylists {
    /// The released apps' key, whose value is the list as JSON text.
    public static let key = "harbor.iptv.playlists.v1"
    /// Profiles made since then start on their own (OWN_BY_DEFAULT_SINCE).
    public static let ownSinceMs = 1_796_688_000_000

    /// The list, and the entries nobody here can read, which are written back as they were.
    static func read(_ text: String?) -> [JSON] { text.flatMap { try? JSON(parsing: $0) }?.array ?? [] }
}

extension Trackers {
    /// The profile's playlists, or the primary's when it uses those.
    public func playlists(_ profile: String, createdAt: Int? = nil) -> [PlaylistSource] {
        if let createdAt, createdAt >= LivePlaylists.ownSinceMs { startOnOwn(profile, LivePlaylists.key) }
        return LivePlaylists.read(kept(playlistOwner(profile), LivePlaylists.key)).compactMap(PlaylistSource.init)
    }

    public func playlistOwner(_ profile: String) -> String {
        source(profile, LivePlaylists.key) == "primary" ? primaryProfile ?? profile : profile
    }

    /// Whether the profile shows the primary's playlists, which aren't its to change.
    public func borrowsPlaylists(_ profile: String) -> Bool { playlistOwner(profile) != profile }

    /// Changes the profile's list; entries this app can't read keep their place at the end. A borrowed one only learns
    /// where its guide is.
    public func editPlaylists(_ profile: String, _ change: @Sendable ([PlaylistSource]) -> [PlaylistSource]) {
        let owner = playlistOwner(profile)
        let raw = LivePlaylists.read(kept(owner, LivePlaylists.key))
        let had = raw.compactMap(PlaylistSource.init)
        let next = change(had).filter { !$0.isLocal }
        if next == had { return }
        let unread = raw.filter { PlaylistSource($0) == nil }
        keep(owner, LivePlaylists.key, JSON.array(next.map { .object($0.raw) } + unread).serialized)
    }
}
