import HarborKit
import SwiftUI

/// Looking for subtitles as the profile set it up (Settings › Subtitles › Sources).
extension AppModel {
    private static let providers = SubtitleProviderMemory()

    /// Test runs ask a stand-in, never the real services.
    var subtitleHTTP: URLSessionSubtitleHTTP { URLSessionSubtitleHTTP(standIn: environment["HARBOR_DEV_OUTSIDE"].flatMap { $0.isEmpty ? nil : $0 }) }

    var subtitleKeys: SubtitleKeys {
        SubtitleKeys(subdl: key("subdlApiKey"), subsource: key("subsourceApiKey"), openSubtitles: key("opensubtitlesApiKey"))
    }

    var onlineSubtitles: OnlineSubtitles {
        OnlineSubtitles(prefs: SubtitleSourcePrefs(settings: settings, keys: subtitleKeys), memory: Self.providers, http: subtitleHTTP)
    }

    /// Fetches one it found: out of its archive, in UTF-8, with its provider's key where it takes one.
    var subtitleDownload: SubtitleDownload { SubtitleDownload(http: subtitleHTTP, keys: subtitleKeys) }

    var subtitleAddons: [Addon] { addons.filter { $0.has("subtitles") } }
}
