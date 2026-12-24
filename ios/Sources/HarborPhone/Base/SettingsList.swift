import HarborKit
import SwiftUI

/// The phone's Settings: the same rows as the Mac's (`SettingsRow`), on pages of its own.
enum SettingsCatalog {
    static let pages: [SettingsPage] = [SettingsPage(id: "profile", label: trKey("Profile"), symbol: "person.crop.circle", tabs: [SettingsTab(id: "profile", label: trKey("Profile"), sections: [])])]
    static let trackerTabs: [SettingsTab] = []
    static func page(_ id: String) -> SettingsPage? { pages.first { $0.id == id } }

    /// What Simkl's own settings go back to once it is disconnected.
    static let simklUsual: [String: JSON?] = [
        "useSimklAvatar": false, "simklScrobbleEnabled": true, "simklEnableUserRatings": true, "simklHomeRailsEnabled": false,
        "simklUpNextRailEnabled": false, "simklTrendingRailEnabled": false, "showSimklBadge": true,
        "simklGranularFilters": ["movies": ["plantowatch": true], "shows": ["watching": true, "plantowatch": true], "anime": ["watching": true, "plantowatch": true]],
    ]
}
