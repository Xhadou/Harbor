import HarborKit
import SwiftUI

// Appearance › Home: its style, and all of Continue Watching (library-panel/home-tab.tsx).

extension SettingsCatalog {
    static let homeStyle = SettingsSection(title: trKey("Home style"), subtitle: trKey("The shape of the whole Home page. Everything below tunes the rows inside it."),
                                           rows: [toggle("homeMode", trKey("Home style"))], view: .choices("homeMode", [
        SettingsChoice(value: "harbor", label: trKey("Harbor curated"), desc: trKey("Hero carousel, Top 10, Trending, In Theaters, per-service rails. Addon catalogs append underneath, deduped.")),
        SettingsChoice(value: "classic", label: trKey("Classic Stremio"), desc: trKey("Continue Watching, then your installed addons. Every catalog renders as its own row, install order, no dedup, no hero.")),
    ]))

    static let homeRowExtras: [SettingsRow] = [
        toggle("homeShowAllAddonRows", trKey("Show every addon row"),
               trKey("By default, addon rails that duplicate the built-in ones (Trending, Popular, Top Rated, etc.) are merged so you don't see the same row twice. Turn this on to show every one, duplicates and all.")),
        toggle("homeNewEpisodes", trKey("New Episodes row"),
               trKey("Adds a row under Continue Watching listing episodes that aired recently for shows you were already watching. Dismiss them one at a time or clear the whole row. Off by default.")),
        smoothScroll,
    ]

    /// "90 days", as the app's language counts them.
    @MainActor private static func days(_ n: Int) -> String {
        let f = DateComponentsFormatter()
        f.unitsStyle = .full
        f.calendar?.locale = Locale(identifier: Words.current.language)
        return f.string(from: n == 365 ? DateComponents(year: 1) : DateComponents(day: n)) ?? "\(n)"
    }

    static let continuePictures = SettingsSection(title: trKey("Continue Watching screenshots"),
        subtitle: trKey("When you back out of a title, Harbor saves a frame so the Continue Watching card looks like the spot you left. Tune how long they stick around, or wipe them all."), rows: [
        SettingsRow(id: "cwSnapshotRetentionDays", label: trKey("Keep frames for"), desc: trKey("Frames older than this are cleared automatically. Default is 30 days."), control: .menu { _ in
            [0, 7, 30, 90, 180, 365].map { n in SettingsOption(value: JSON(n), label: n == 0 ? tr("None") : Self.days(n), plain: true) }
        }),
        toggle("cwSnapshotFullQuality", trKey("Full quality frames"),
               trKey("Save sharper frames instead of light thumbnails. They look crisper on the card but take more space, so fewer are kept before the oldest roll off.")),
        toggle("cwPreferEpisodeStill", trKey("Prefer episode still artwork"),
               trKey("Show the detail page's episode still on the card instead of your saved frame. The saved frame is kept as a fallback when no still exists.")),
    ])

    static let keptFrames = SettingsSection(rows: [toggle("cwSnapshots.clear", trKey("Clear all saved frames"))], view: .made { AnyView(ClearFrames(model: $0)) })
}

private struct ClearFrames: View {
    let model: AppModel
    @State private var count = 0

    var body: some View {
        SettingLines {
            SettingLine(id: "cwSnapshots.clear", title: tr("Clear all saved frames"), desc: count == 0 ? tr("No frames stored yet. They'll appear here as you watch things.") : tr("{n} frames stored. Wiping rebuilds them next time you watch.", ["n": count]), press: clear) {
                Button(tr("Clear"), action: clear).buttonStyle(.setting).disabled(count == 0)
            }
        }
        .onAppear { count = model.frames.kept.count }
    }

    private func clear() {
        guard count > 0 else { return }
        model.center.confirm(tr("Clear all saved frames"), tr("Continue Watching cards go back to the title's own artwork."), tr("Clear")) {
            model.frames.kept.clear()
            withAnimation(Motion.quick) { count = 0 }
            model.framesChanged()
        }
    }
}
