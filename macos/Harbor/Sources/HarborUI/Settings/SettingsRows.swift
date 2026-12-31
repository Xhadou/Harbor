import HarborKit
import SwiftUI

// What Settings is made of: pages, tabs, rows and how a row is changed.

struct SettingsPage: Identifiable {
    let id: String
    let label: String
    let symbol: String
    /// Its group on "More settings"; nil is a page of the sidebar's.
    var under: SettingsGroup?
    /// What it is for, said there.
    var about: String?
    /// Said beside the page's name, with a green dot.
    var says: (@MainActor (AppModel) -> String?)?
    let tabs: [SettingsTab]
}

/// What the pages behind "More settings" are sorted by.
enum SettingsGroup: CaseIterable {
    case playback, sources, look, system, help

    var label: String {
        switch self {
        case .playback: trKey("Playback")
        case .sources: trKey("Sources")
        case .look: trKey("Appearance")
        case .system: trKey("System")
        case .help: trKey("Help")
        }
    }
}

struct SettingsTab: Identifiable {
    let id: String
    let label: String
    let sections: [SettingsSection]
    /// A picture among the bundled ones, before the label.
    var logo: String?
    /// A green dot after it: what the tab is about is connected.
    var dot: @MainActor (AppModel) -> Bool = { _ in false }
    var shown: @MainActor (AppModel) -> Bool = { _ in true }
}

struct SettingsSection {
    var title: String?
    var subtitle: String?
    /// Words that fill the subtitle's gaps, looked up too.
    var filled: [String: String] = [:]
    /// A quiet name over some of a section's rows.
    var group: String?
    var rows: [SettingsRow] = []
    /// Drawn by a view of its own; `rows` are then only what search finds in it.
    var view: SettingsPart?
    var shown: @MainActor (AppModel) -> Bool = { _ in true }
}

/// The parts that aren't plain rows.
enum SettingsPart {
    case you, profiles, harborAccount, stremio, addons, letterboxd
    case appLanguage, homeRows, pageLayouts, streamPriority, streamFilters, subtitlePreview, savedLooks, subtitleFonts
    case dials, mpvOptions, shortcuts, homeServers
    case subtitleSources, subtitleOrder, subtitleSync, communitySync
    case keys([KeyRow])
    case languages(String, original: Bool)
    case homeLanguages, metaSources
    case about
    /// One of a few, each with what it means.
    case choices(String, [SettingsChoice])
    case note(String)
    case shaderPacks([String]), anime4k, torrentEngine, relay
    /// A part drawn beside its rows' own file.
    case made(@MainActor (AppModel) -> AnyView)
    case backup, repair, licences, credits, plugins, pluginRepos
    case debridKeys([KeyRow]), usenet, streamingCatalogs
    case player(PlayerPart)
}

struct SettingsChoice {
    let value: String
    let label: String
    var desc: String?
    var recommended = false
    /// Said after it, where that is another word.
    var tag: String?
}

struct KeyRow {
    let field: String
    let label: String
    let desc: String
    let placeholder: String
    /// Where one is made, and the words for it.
    var page: (words: String, address: String)?
    /// What taking it out is called, and what is said when it couldn't be saved.
    var clear = "common.remove"
    var failure: String?
}

struct SettingsOption: Hashable {
    let value: JSON
    let label: String
    /// Shown as it is, not looked up.
    var plain = false
    /// In a small box after it, in a menu.
    var tag: String?
}

enum SettingsControl {
    case toggle
    /// Two or three choices side by side.
    case segments([SettingsOption])
    case menu(@MainActor (AppModel) -> [SettingsOption])
    case slider(ClosedRange<Double>, step: Double, unit: SettingsUnit)
    case color
    case text(String)
    /// A folder, by the setting that names it; `usual` is where things go while none is named.
    case folder(usual: (@MainActor () -> String)?)
    case button(String, danger: Bool = false, @MainActor (AppModel) -> Void)
    /// How something stands; nothing to change.
    case value(String)
    /// One of a long list, with a field to look in it by.
    case pick(String, @MainActor (AppModel) -> [PickPill<String>.Option])
}

enum SettingsUnit { case plain, percent, times, wholePercent, points, milliseconds }

struct SettingsRow: Identifiable {
    /// The settings field, or a name of the row's own.
    let id: String
    let label: String
    var desc: String?
    var control: SettingsControl = .toggle
    var shown: @MainActor (AppModel) -> Bool = { _ in true }
    var get: (@MainActor (AppModel) -> JSON?)?
    var set: (@MainActor (AppModel, JSON) -> Void)?
    /// Said in `desc`'s place: what the row stands at. Shown as it is.
    var says: (@MainActor (AppModel) -> String?)?
    /// Seen but not to be changed: another setting has to go first.
    var rests: @MainActor (AppModel) -> Bool = { _ in false }
}

// MARK: Pieces

extension SettingsCatalog {
    static func toggle(
        _ id: String, _ label: String, _ desc: String? = nil, shown: @escaping @MainActor (AppModel) -> Bool = { _ in true }
    ) -> SettingsRow {
        SettingsRow(id: id, label: label, desc: desc, shown: shown)
    }

    static func segments(
        _ id: String, _ label: String, _ desc: String? = nil, _ options: [(JSON, String)], shown: @escaping @MainActor (AppModel) -> Bool = { _ in true }
    ) -> SettingsRow {
        SettingsRow(id: id, label: label, desc: desc, control: .segments(options.map { SettingsOption(value: $0.0, label: $0.1) }), shown: shown)
    }

    static func menu(
        _ id: String, _ label: String, _ desc: String? = nil, _ options: [(JSON, String)], shown: @escaping @MainActor (AppModel) -> Bool = { _ in true }
    ) -> SettingsRow {
        let list = options.map { SettingsOption(value: $0.0, label: $0.1) }
        return SettingsRow(id: id, label: label, desc: desc, control: .menu { _ in list }, shown: shown)
    }

    /// Seen but not to be changed while `when`, with the reason in its explanation's place.
    static func locked(_ row: SettingsRow, _ why: String, _ when: @escaping @MainActor (AppModel) -> Bool) -> SettingsRow {
        var r = row
        let says = row.says, rests = row.rests
        r.says = { when($0) ? tr(why) : says?($0) }
        r.rests = { when($0) || rests($0) }
        return r
    }

    static func slider(
        _ id: String, _ label: String, _ desc: String? = nil, _ range: ClosedRange<Double>, step: Double, unit: SettingsUnit = .plain,
        shown: @escaping @MainActor (AppModel) -> Bool = { _ in true }
    ) -> SettingsRow {
        SettingsRow(id: id, label: label, desc: desc, control: .slider(range, step: step, unit: unit), shown: shown)
    }

    static func color(_ id: String, _ label: String, _ desc: String, shown: @escaping @MainActor (AppModel) -> Bool = { _ in true }) -> SettingsRow {
        SettingsRow(id: id, label: label, desc: desc, control: .color, shown: shown)
    }

    static func seconds(_ n: Int) -> SettingsOption {
        SettingsOption(value: JSON(n), label: n == 1 ? tr("1 second") : tr("{n} seconds", ["n": n]), plain: true)
    }

    static func step(_ id: String, _ label: String, _ desc: String) -> SettingsRow {
        SettingsRow(id: id, label: label, desc: desc, control: .menu { _ in [1, 3, 5, 10, 15, 30, 60, 90].map(seconds) })
    }

    static func point(_ id: String, _ label: String, _ desc: String) -> SettingsRow {
        SettingsRow(id: id, label: label, desc: desc, control: .menu { _ in
            [SettingsOption(value: .null, label: trKey("Automatic"))]
                + [50, 55, 60, 65, 70, 75, 80, 85, 90, 95, 100].map { SettingsOption(value: JSON($0), label: "\($0)%", plain: true) }
        })
    }
}

/// The parts of Settings the player's own pages bring.
enum PlayerPart { case advisory, speedTest, layouts, clock, seekPreview, seekColor, seekBarImage, seekDotImage }
