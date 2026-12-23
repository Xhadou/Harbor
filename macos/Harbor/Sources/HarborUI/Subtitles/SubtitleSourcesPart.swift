import AppKit
import HarborKit
import SwiftUI

/// Settings › Subtitles › Sources: where Harbor looks, and the keys some of them ask for (sub-sources-panel.tsx).
struct SubtitleSourcesPart: View {
    let model: AppModel

    static let opensubtitles = KeyRow(
        field: "opensubtitlesApiKey", label: trKey("OpenSubtitles API key"),
        desc: trKey("Searching works without a key. Adding one lets Harbor line subtitles up with the audio on its own."),
        placeholder: trKey("Paste your OpenSubtitles API key"))
    static let subdl = KeyRow(field: "subdlApiKey", label: trKey("SUBDL API key"), desc: trKey("SUBDL returns nothing until a key is saved here."), placeholder: trKey("Paste your SUBDL API key"))
    static let subsource = KeyRow(
        field: "subsourceApiKey", label: trKey("Subsource API key"), desc: trKey("Subsource returns nothing until a key is saved here."),
        placeholder: trKey("Paste your Subsource API key"))

    /// What search finds here.
    static let rows: [SettingsRow] = [
        SettingsRow(id: "subProvidersEnabled.opensubtitles", label: trKey("OpenSubtitles")), SettingsRow(id: opensubtitles.field, label: opensubtitles.label),
        SettingsRow(id: "subProvidersEnabled.wyzie", label: trKey("Wyzie")), SettingsRow(id: "subProvidersEnabled.addons", label: trKey("Subtitle addons")),
        SettingsRow(id: "subProvidersEnabled.subdl", label: trKey("SUBDL")), SettingsRow(id: subdl.field, label: subdl.label),
        SettingsRow(id: "subProvidersEnabled.subsource", label: trKey("Subsource")), SettingsRow(id: subsource.field, label: subsource.label),
    ]

    var body: some View {
        let addons = model.subtitleAddons
        VStack(alignment: .leading, spacing: 34) {
            group(tr("Built into Harbor")) {
                provider("opensubtitles", tr("OpenSubtitles"),
                         tr("Harbor's built-in OpenSubtitles search, on by default. If you install an OpenSubtitles addon, this steps aside automatically so your results are never duplicated."), logo: "opensubtitles")
                if on("opensubtitles") { keyed(Self.opensubtitles, tr("Get a free key at opensubtitles.com"), "https://www.opensubtitles.com/consumers") }
                provider("wyzie", tr("Wyzie"), tr("A fast community subtitle index. Off by default; turn it on for extra coverage on newer or niche releases."), logo: "wyzie")
            }
            group(tr("From your addons")) {
                provider("addons", tr("Subtitle addons"),
                         addons.isEmpty ? tr("Any Stremio subtitle addons you have installed are searched here too.") : tr("{count} installed. Their results are merged in with everything else.", ["count": addons.count]),
                         symbol: "puzzlepiece.extension")
                SettingNest {
                    SettingLine(id: "subtitles.addons", title: tr("Installed addons"),
                                desc: addons.isEmpty ? tr("No subtitle addons installed yet.") : addons.map(\.name).joined(separator: " · "),
                                press: { model.center.show(page: "account", tab: "stremio") }) { SettingChevron() }
                }
            }
            group(tr("Needs an API key")) {
                provider("subdl", tr("SUBDL"), tr("Search SUBDL for subtitles in multiple languages. Requires an API key."), logo: "subdl", key: Self.subdl.field)
                if on("subdl") { keyed(Self.subdl, tr("Get a free key at subdl.com"), "https://subdl.com/panel/api") }
                provider("subsource", tr("Subsource"), tr("Search the Subsource community database. Requires an API key."), logo: "subsource", key: Self.subsource.field)
                if on("subsource") { keyed(Self.subsource, tr("Get your key at subsource.net"), "https://subsource.net") }
            }
        }
        .padding(.top, 14)
        .animation(Motion.quick, value: model.setting("subProvidersEnabled"))
    }

    private func group(_ title: String, @ViewBuilder _ rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingHeading(group: title)
            SettingLines(content: rows)
        }
    }

    private func on(_ id: String) -> Bool { model.setting("subProvidersEnabled")?.object?[id]?.looseBool ?? ["opensubtitles", "addons"].contains(id) }

    private func flip(_ id: String) {
        var all = model.setting("subProvidersEnabled")?.object ?? .init()
        all[id] = .bool(!on(id))
        model.change("subProvidersEnabled", .object(all))
    }

    private func provider(_ id: String, _ title: String, _ desc: String, logo: String? = nil, symbol: String? = nil, key: String? = nil) -> some View {
        SettingLine(id: "subProvidersEnabled.\(id)", title: title, desc: desc, press: { flip(id) }, step: { if ($0 > 0) != on(id) { flip(id) } }) {
            Group {
                if let logo { SubtitleSourceLogo(name: logo) } else { Image(systemName: symbol ?? "circle").font(.system(size: 17)).foregroundStyle(Theme.inkMuted) }
            }
            .frame(width: 24, height: 24)
        } control: {
            HStack(spacing: 14) {
                if let key, on(id), (model.key(key) ?? "").isEmpty {
                    Text(tr("Add an API key to use this source.")).font(.system(size: 13)).foregroundStyle(Theme.danger).transition(.opacity)
                }
                WhiteSwitch(on: on(id)) { flip(id) }
            }
        }
    }

    private func keyed(_ row: KeyRow, _ link: String, _ url: String) -> some View {
        SettingNest {
            VStack(alignment: .leading, spacing: 0) {
                KeysPart(model: model, rows: [row]).padding(.horizontal, 14)
                SettingLink(text: link, url: url).padding(.leading, 14).padding(.bottom, 14)
            }
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

/// Rows that belong to the one above them.
struct SettingNest<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content.padding(.leading, 38)
    }
}

struct SettingChevron: View {
    var body: some View {
        Image(systemName: "chevron.forward").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkSubtle).accessibilityHidden(true)
    }
}

/// Opens a page of a service's own in the browser.
struct SettingLink: View {
    let text: String
    let url: String
    @State private var hovered = false

    var body: some View {
        Button { URL(string: url).map { _ = NSWorkspace.shared.open($0) } } label: {
            HStack(spacing: 5) {
                Text(text).underline(hovered)
                Image(systemName: "arrow.up.forward").font(.system(size: 10, weight: .semibold))
            }
            .font(.system(size: 13, weight: .medium)).foregroundStyle(hovered ? Theme.ink : Theme.inkMuted)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.15), value: hovered)
        .accessibilityAddTraits(.isLink)
    }
}

/// A provider's own mark, as the released app shows it.
private struct SubtitleSourceLogo: View {
    let name: String

    var body: some View {
        if let file = Bundle.main.resourceURL?.appending(path: "sources/\(name).png"), let image = NSImage(contentsOf: file) {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
        } else {
            Image(systemName: "captions.bubble").foregroundStyle(Theme.inkMuted)
        }
    }
}

/// The order of the languages is on the first tab; this leads there.
struct SubtitleOrderPart: View {
    let model: AppModel

    var body: some View {
        SettingLines {
            SettingLine(id: "subtitles.order", title: tr("Subtitle language order"),
                        desc: tr("Pick which languages Harbor looks for first, and which ones it falls back to."), press: { model.center.show(tab: "languages") }) {
                Image(systemName: "character.bubble").font(.system(size: 17)).foregroundStyle(Theme.inkMuted).frame(width: 24, height: 24)
            } control: { SettingChevron() }
        }
    }
}
