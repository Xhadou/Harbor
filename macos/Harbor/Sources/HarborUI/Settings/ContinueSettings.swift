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

    static let continueRows = SettingsSection(title: trKey("Continue Watching"), rows: [
        toggle("cwAdvanceNext", trKey("Advance Continue Watching to the next episode"),
               trKey("When you finish an episode, the Home Continue Watching card moves on to the next episode instead of sitting at 0 minutes left.")),
        toggle("cwHideCaughtUp", trKey("Remove shows once you're caught up"),
               trKey("On by default: once you've watched every episode that has aired, the show leaves Continue Watching and returns when a new episode drops. Turn it off to keep caught-up shows on the row.")),
        segments("animeCwEnd", trKey("When the latest episode ends"), trKey("Hide until the next episode airs, or keep showing a countdown to when it drops."),
                 [("hide", trKey("Hide")), ("timer", trKey("Timer"))]),
        toggle("cwPlayUnreleased", trKey("Allow playing unreleased episodes"),
               trKey("On by default: Continue Watching lets you play the next episode even when its release date is still in the future. Turn this off to block Play until it airs. The countdown and Upcoming label stay visible either way.")),
        toggle("animeOnlyInAnimeRoom", trKey("Keep anime in the Anime room only"),
               trKey("Hides anime from the Home Continue Watching row. It still appears in the Anime tab's own Continue Watching.")),
        toggle("cwPerProfile", trKey("Keep Continue Watching private to each profile"),
               trKey("Only show Continue Watching for the profile that's active. Each profile sees just its own progress, so what you watch stays hidden from the other profiles that share this Stremio account.")),
    ])

    private static let alone: @MainActor (AppModel) -> Bool = { $0.flag("cwPerProfile") }
    private static let aloneWords = trKey("Unavailable while Continue Watching is kept private to each profile.")

    private static func source(_ key: String, _ label: String, _ desc: String, on: Bool, alone why: String? = nil) -> SettingsRow {
        var row = toggle("cwSources.\(key)", label, desc)
        row.get = { .bool($0.setting("cwSources")?.object?[key]?.bool ?? on) }
        row.set = { m, v in
            var all = m.setting("cwSources")?.object ?? [:]
            all[key] = v
            m.change("cwSources", .object(all))
        }
        return why.map { locked(row, $0, alone) } ?? row
    }

    static let continueSources = SettingsSection(title: trKey("Continue Watching sources"),
        subtitle: trKey("Choose which services feed your Continue Watching row. Turn on as many as you like and Harbor merges them, keeping the most recent progress for each title. What you watch is still scrobbled to every connected service regardless of what you pick here."), rows: [
        source("library", trKey("Harbor library"), trKey("Your own Harbor account progress. The primary source for almost everyone."), on: true, alone: aloneWords),
        source("local", trKey("Downloads"), trKey("Titles you are part-way through in your local downloads, even offline."), on: true),
        source("trakt", trKey("Trakt progress"), trKey("Pulls what you have part-watched on Trakt into the row, marked with the Trakt logo. Requires a connected Trakt account."), on: false,
               alone: trKey("Unavailable while Continue Watching is kept private to each profile, because Trakt progress is shared across every profile on this account.")),
        source("simkl", trKey("Simkl progress"), trKey("Pulls what you have part-watched on Simkl into the row, marked with the Simkl logo. Requires a connected Simkl account."), on: false,
               alone: trKey("Unavailable while Continue Watching is kept private to each profile, because Simkl progress is shared across every profile on this account.")),
        source("publicmetadb", trKey("PublicMetaDB progress"), trKey("Pulls what you have part-watched on PublicMetaDB into the row, marked with the PublicMetaDB logo. Requires a connected PublicMetaDB account."), on: false, alone: aloneWords),
        locked(toggle("cwClearProviderProgress", trKey("Also clear provider playback progress"),
                         trKey("When you dismiss a Continue Watching card, also delete its saved playback position from every connected provider. Watch history, ratings, and watchlist statuses are unchanged.")), aloneWords, alone),
    ])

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
