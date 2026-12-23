import Foundation

/// A channel the search box found, and whose playlist it is in.
public struct ChannelHit: Identifiable, Equatable, Sendable {
    public var channel: LiveChannel
    public var playlistId: String
    public var playlist: String
    public var id: String { "\(playlistId):\(channel.id)" }
    /// "News · My playlist".
    public var note: String { [channel.group, playlist].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ") }
}

/// Channels in the global search (search.ts): the first few that fit, in playlist order, one per address.
public enum ChannelSearch {
    public static let limit = 8

    public static func find(_ query: String, in playlists: [(source: PlaylistSource, playlist: LivePlaylist)], limit: Int = limit) -> [ChannelHit] {
        let q = JS.lowercased(JS.trim(query))
        guard q.utf16.count >= 2 else { return [] }
        var hits: [ChannelHit] = [], seen = Set<String>()
        for (s, p) in playlists where s.kind != .epg {
            for ch in p.channels where !seen.contains(ch.url) {
                guard ArabicText.matches("\(ch.name) \(ch.group ?? "")", q) else { continue }
                seen.insert(ch.url)
                hits.append(ChannelHit(channel: ch, playlistId: s.id, playlist: s.name))
                if hits.count >= limit { return hits }
            }
        }
        return hits
    }
}
