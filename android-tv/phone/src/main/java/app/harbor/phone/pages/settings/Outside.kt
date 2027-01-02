package app.harbor.phone.pages.settings

import androidx.compose.runtime.Composable
import app.harbor.core.base.tr
import app.harbor.phone.base.LocalApp
import app.harbor.phone.look.UpdateCard
import app.harbor.phone.pages.trailers.TrailerSettings
import app.harbor.tv.Tracker

// Pages of Settings other parts of the app make. Each is one line here: put the part's page in, or
// take the line out where the part brings a function of the same name.

/** The pages about the account, its profiles and addons (AccountStops.kt); each opens the next in this same sheet. */
@Composable
private fun Account(stop: AccountStop) {
    val nav = LocalSettingsNav.current
    val parts = LocalApp.current ?: return
    val here = LocalStop.current
    AccountStopPage(parts, stop, AccountWay({ nav.back(here) }, { s -> nav.push(Stop.Own { Account(s) }) }, { nav.go(emptyList()) }))
}

@Composable internal fun ProfilesPage() = Account(AccountStop.Profiles)
@Composable internal fun ProfilePage(id: String) = Account(AccountStop.Profile(id))
@Composable internal fun HarborAccountPage() = Account(AccountStop.Loaf)
@Composable internal fun StremioPage() = Account(AccountStop.Stremio)
@Composable internal fun AddonsPage() = Account(AccountStop.Addons)

/** The services that keep what was watched, and whether each is connected. */
@Composable
internal fun TrackersPage() {
    val nav = LocalSettingsNav.current
    val model = LocalApp.current?.mine?.trackers?.settings
    SetPage(tr("Trackers")) { if (model != null) TrackersList(model) { nav.push(Stop.Page(it)) } }
}

/** What stands beside the way to them: how many are connected, once one is. */
@Composable
internal fun trackersConnected(): String? {
    val model = LocalApp.current?.mine?.trackers?.settings ?: return null
    val all = Tracker.entries.filter { model.offers(it) }.map { model.connected(it) } + model.letterboxdConnected() + model.metaConnected()
    return all.count { it }.takeIf { it > 0 }?.let { tr("{n} of {total} connected", "n" to it, "total" to all.size) }
}

/** Over one tracker's settings: whose sign-in, and the way to connect (`TrackerPart`, `LetterboxdPart`, `PublicMetaPart` of TrackerConnect.kt). */
@Composable
internal fun TrackerTop(id: String) {
    val model = LocalApp.current?.mine?.trackers?.settings ?: return
    when (id) {
        "letterboxd" -> LocalApp.current?.let { LetterboxdPart(model, it.app) }
        "publicmeta" -> PublicMetaPart(model)
        else -> Tracker.entries.firstOrNull { it.name.lowercase() == id }?.let { TrackerPart(model, it) }
    }
}

/** Planned notices of reminders, where they have a line of their own; the iPhone's Settings has none. */
@Composable internal fun ReminderLines() {}

/** Trailers' lines on the Playback page. */
@Composable internal fun TrailerLines() = TrailerSettings()

/** A newer version, at the top of the first page and of About. */
@Composable internal fun UpdateLine() { LocalApp.current?.let { UpdateCard(it.app) } }
