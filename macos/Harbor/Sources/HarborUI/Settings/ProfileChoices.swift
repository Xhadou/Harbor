import HarborKit
import SwiftUI

// What the active profile chose, as pages ask for it.

/// Whether a download is played before anything is asked or streamed. Two of the released app's
/// settings say it between them: where Play looks first, and `localPlaybackMode`.
enum PlaysFirst: String { case ask, stream, local }

extension AppModel {
    /// A profile on the primary's Stremio login sees that account only when the primary lets it.
    var seesStremio: Bool { Permissions.topicShown(active, center.privileges, .addons) }

    var playbackPlace: PlaybackPlace { PlaybackPlace(settings: settings) }

    func choose(_ p: PlaybackPlace) {
        // What keeps a download from being played, or lets it.
        change(p.changes.merging(["localPlaybackMode": p == .online ? "stream" : p == .local ? "local" : "ask"]) { $1 })
    }

    var playsFirst: PlaysFirst {
        switch playbackPlace {
        case .ask: .ask
        case .homeServer: .stream
        case .online, .local: setting("localPlaybackMode") == "stream" ? .stream : .local
        }
    }
}
