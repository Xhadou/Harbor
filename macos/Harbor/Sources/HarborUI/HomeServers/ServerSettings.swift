import HarborKit
import SwiftUI

// The catalogue's rows for home servers.

extension SettingsCatalog {
    static let homeServers = SettingsTab(id: "homeServers", label: trKey("Home servers"), sections: [
        SettingsSection(title: trKey("Home servers"),
                        subtitle: trKey("Connect Jellyfin, Emby, and Plex libraries on this device. Credentials stay in native secret storage. Each server keeps its own refresh schedule, and cached titles stay available while a server is offline."),
                        rows: [SettingsRow(id: "homeServers.add", label: trKey("Connect home server"), desc: trKey("Add as many Jellyfin, Emby, or Plex servers as you use."))], view: .homeServers),
    ])

    /// General › Playing: what Play does where the title is also at home (play-mode-section.tsx).
    static let playFrom: [SettingsRow] = [
        SettingsRow(id: PlaybackPlace.field, label: trKey("Where Play looks first"),
                    desc: trKey("Choose whether Play asks you, prefers this device, prefers online sources, or goes straight to one of your home servers."),
                    control: .menu { _ in
                        [(.ask, trKey("Ask every time")), (.online, trKey("Prefer online streams")), (.local, trKey("Prefer this device")), (PlaybackPlace.homeServer, trKey("Prefer a home server"))]
                            .map { SettingsOption(value: .string($0.0.rawValue), label: $0.1) }
                    },
                    get: { .string($0.playbackPlace.rawValue) },
                    set: { model, v in 
                        guard let p = v.string.flatMap(PlaybackPlace.init) else { return }
                        // What keeps a download from being played, or lets it.
                        model.change(p.changes.merging(["localPlaybackMode": p == .online ? "stream" : p == .local ? "local" : "ask"]) { $1 })
                     }),
        SettingsRow(id: "preferredMediaServerId", label: trKey("Preferred home server"),
                    desc: trKey("Ask when more than one server has a copy, or always prefer a specific server."),
                    control: .menu { model in
                        [SettingsOption(value: .null, label: trKey("Ask which server"))] + model.servers.enabled.map { SettingsOption(value: .string($0.id), label: $0.name, plain: true) }
                    },
                    shown: { $0.playbackPlace == .homeServer && !$0.servers.enabled.isEmpty },
                    get: { m in .some(m.setting("preferredMediaServerId").flatMap { id in m.servers.enabled.contains { .string($0.id) == id } ? id : nil } ?? .null) }),
    ]
}

extension AppModel {
    var playbackPlace: PlaybackPlace { PlaybackPlace(settings: settings) }
}
