import HarborKit
import SwiftUI

// The catalogue's rows for the local library (library-panel/library-tab.tsx).

extension SettingsCatalog {
    static let localLibrary: [SettingsSection] = [
        SettingsSection(title: trKey("Local library"),
                        subtitle: trKey("Options for the Library → Local tab: folders you scan from your own drive. When you export metadata, Harbor writes a Kodi-style .nfo and downloads artwork next to each file at the sizes below.")),
        SettingsSection(group: trKey("On disk"), rows: [
            SettingsRow(id: "localAutoScan", label: trKey("Keep folders up to date"),
                        desc: trKey("Checks the folders already in your library when you open it and adds anything new it finds. Titles you already have are left alone, including any you corrected with Identify.")),
            SettingsRow(id: "localMinFileSizeMb", label: trKey("Minimum file size"),
                        desc: trKey("Files smaller than this are skipped when scanning a folder, so clips and samples stay out. Set to 0 to include everything."),
                        control: .menu { model in
                            let now = model.setting("localMinFileSizeMb")?.double ?? 50
                            return Set([0, 10, 25, 50, 100, 200, 300, 500, 1000, now]).sorted().map { SettingsOption(value: JSON(Int($0)), label: "\(Int($0)) \(tr("MB"))", plain: true) }
                        }),
        ]),
        SettingsSection(group: trKey("Metadata export"), rows: [
            size("nfoPosterSize", trKey("Poster"), [("w342", trKey("342px (small)")), ("w500", trKey("500px (recommended)")), ("w780", trKey("780px (large)"))],
                 trKey("The resolution Harbor downloads for each image when you export a title's metadata next to the file on disk.")),
            size("nfoBackdropSize", trKey("Backdrop"), [("w780", trKey("780px (small)")), ("w1280", trKey("1280px (recommended)"))]),
            size("nfoLogoSize", trKey("Logo"), [("w300", trKey("300px (small)")), ("w500", trKey("500px (recommended)"))]),
        ]),
    ]

    private static func size(_ id: String, _ label: String, _ options: [(String, String)], _ desc: String? = nil) -> SettingsRow {
        let list = (options + [("original", trKey("Original"))]).map { SettingsOption(value: .string($0.0), label: $0.1) }
        return SettingsRow(id: id, label: label, desc: desc, control: .menu { _ in list })
    }
}
