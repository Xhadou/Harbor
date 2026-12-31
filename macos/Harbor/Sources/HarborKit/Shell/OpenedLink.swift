import Foundation

/// What was opened from outside the app: a link on the web or in a message, or a video in Finder (deep-link.ts).
public enum OpenedLink: Hashable, Sendable {
    /// An invitation to a watch party.
    case party(String)
    /// A title, and the video of it that was meant.
    case title(SharedTitle, video: String?)
    /// A match, by its reminder.
    case match(String)
    /// Someone, by TMDB's number.
    case person(Int)
    /// An addon's address, to be asked about before anything is installed.
    case addon(String)
    case video(URL)
    /// One's own profile, to edit.
    case ownProfile

    /// The files Loaf offers to open; Info.plist names the same.
    public static let videoKinds: Set<String> = ["mkv", "mp4", "avi", "mov", "webm", "m4v"]

    public init?(_ url: URL) {
        if url.isFileURL {
            guard Self.videoKinds.contains(url.pathExtension.lowercased()) else { return nil }
            self = .video(url)
        } else {
            self.init(url.absoluteString)
        }
    }

    public init?(_ text: String) {
        let text = text.trimmed
        if RoomLink(text) != nil { self = .party(text); return }
        guard let m = text.wholeMatch(of: /(?i:(loaf|harbor-mac|harbor|stremio)):\/\/(.*)/) else { return nil }
        let scheme = m.1.lowercased(), rest = String(m.2)
        if let known = Self.detail(rest) { self = known; return }
        if scheme != "stremio", rest == "profile" || rest.hasPrefix("profile/") || rest.hasPrefix("profile?") { self = .ownProfile; return }
        // Sections that are gone, sign-ins, and pages this app doesn't have are no addons.
        let elsewhere = ["mal", "music/", "together", "list/"]
        guard !rest.hasPrefix("detail/"), scheme == "stremio" || !elsewhere.contains(where: rest.hasPrefix), scheme == "stremio" || rest.contains("manifest.json") else { return nil }
        self = .addon("stremio://" + rest)
    }

    /// `detail/series/tt0903747/tt0903747:1:2`
    private static func detail(_ path: String) -> OpenedLink? {
        let parts = path.prefix { $0 != "?" && $0 != "#" }.split(separator: "/").map { $0.removingPercentEncoding ?? String($0) }
        guard parts.count >= 3, parts[0] == "detail", !parts[1].isEmpty, !parts[2].isEmpty else { return nil }
        switch parts[1] {
        case "person": return Int(parts[2]).flatMap { $0 > 0 ? .person($0) : nil }
        case "sports": return .match(parts[2])
        case "manga", "ebook": return nil
        default: return .title(SharedTitle(type: parts[1], id: parts[2]), video: parts.count > 3 ? parts[3] : nil)
        }
    }
}
