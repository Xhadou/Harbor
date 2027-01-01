import Foundation
import HarborKit

/// What the first page of Settings holds: the shortcuts, and the tiles by group.
struct SettingsHub {
    struct Group: Equatable { let title: String; let ids: [String] }

    static let shortcuts = ["profiles", "addons", "trackers"]

    static func groups(stremio: Bool, usage: Bool) -> [Group] {
        [
            Group(title: trKey("Watching"), ids: ["playback", "subtitles", "languages", "home", "titles"]),
            Group(title: trKey("Connected"), ids: ["harbor"] + (stremio ? ["stremio"] : []) + ["sources", "metadata"]),
            Group(title: trKey("This device"), ids: (usage ? ["storage", "usage"] : []) + ["advanced", "about"]),
        ]
    }

    /// The tile that takes a whole row, so that the others pair up.
    static func wide(_ ids: [String]) -> String? { ids.count % 2 == 1 ? ids.first : nil }

    static func columns(width: CGFloat, bigText: Bool) -> Int { bigText ? 1 : width >= 700 ? 4 : 2 }

    /// What a tile says under its name: only what is short and true without measuring anything.
    @MainActor static func now(_ id: String, _ app: AppModel) -> String? {
        switch id {
        case "playback": tr(app.setting("instantPlay")?.looseBool == true ? "Instant" : "Pick a source")
        case "subtitles":
            app.setting("subtitlesOffByDefault")?.looseBool == true ? tr("Off")
                : app.setting("preferredSubLangs")?.array?.first?.string.map { SettingsCatalog.languageName($0, app) }
        case "languages": SettingsCatalog.row("uiLanguage")?.get?(app)?.text.flatMap { code in Words.languages.first { $0.code == code }?.nativeLabel }
        case "harbor": app.username.map { "@" + $0.lowercased() }
        case "sources": tr(app.setting("streamSort")?.string == "addon" ? "Addon order" : "Loaf ranking")
        case "metadata": app.browse?.hasKey == true ? "TMDB" : nil
        case "about": AppModel.version
        default: nil
        }
    }
}
