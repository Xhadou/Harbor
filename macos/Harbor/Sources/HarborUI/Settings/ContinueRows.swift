import HarborKit
import SwiftUI

// What Continue Watching holds, and which services feed it (library-panel/home-tab.tsx).

extension SettingsCatalog {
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
}
