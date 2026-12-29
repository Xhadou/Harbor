import HarborKit

/// What Settings has on Live TV; its keys are among the shortcuts, its lock among the profile's tabs.
extension SettingsCatalog {
    static let liveSection = SettingsSection(group: trKey("Navigation"), rows: [
        toggle("showPlaylistsTab", trKey("Show Playlists tab"),
               trKey("Adds a Playlists item to the navigation for browsing movies and shows from your M3U or Xtream playlists (the same ones you add for Live TV). Off by default to keep the nav tidy.")),
    ], shown: { $0.active?.kid != true })

    static let liveCaches = SettingsSection(rows: [
        SettingsRow(id: "live.clear", label: trKey("Live TV caches"), desc: trKey("Parsed playlists, program guide, and series info. Re-downloads on next open."),
                    control: .button(trKey("Clear")) { model in Task { await model.extras.liveDesk.clearCaches(); model.center.say(tr("Cleared")) } }),
    ], shown: { $0.active?.kid != true })
}
