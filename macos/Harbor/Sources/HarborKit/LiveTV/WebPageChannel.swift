import Foundation

/// A channel whose address is a page to watch on and no stream (YouTube and the like): mpv hands it
/// to yt-dlp, where the Mac has one.
public enum WebPageChannel {
    private static let sites = ["youtube.com", "youtu.be", "twitch.tv", "dailymotion.com", "dai.ly", "vimeo.com", "kick.com", "facebook.com", "ok.ru", "rumble.com"]
    /// Where the package managers put it: an app opened from the Dock knows no search path.
    private static let places = ["/opt/homebrew/bin/yt-dlp", "/usr/local/bin/yt-dlp", "/opt/local/bin/yt-dlp", "~/.local/bin/yt-dlp"]

    public static func isPage(_ address: String) -> Bool {
        guard let u = URL(string: address), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), let host = u.host()?.lowercased() else { return false }
        return !["m3u8", "ts", "mpd", "mp4"].contains(u.pathExtension.lowercased()) && sites.contains { host == $0 || host.hasSuffix(".\($0)") }
    }

    public static func tool(_ exists: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }) -> String? {
        places.map { NSString(string: $0).expandingTildeInPath }.first(where: exists)
    }
}
