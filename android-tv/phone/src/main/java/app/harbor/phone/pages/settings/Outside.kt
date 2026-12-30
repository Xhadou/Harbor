package app.harbor.phone.pages.settings

import androidx.compose.runtime.Composable
import app.harbor.phone.base.LocalApp
import app.harbor.phone.look.UpdateCard
import app.harbor.phone.pages.trailers.TrailerSettings

// Pages of Settings other parts of the app make. Each is one line here: put the part's page in, or
// take the line out where the part brings a function of the same name.

/** Profiles (ProfilePages.kt): the list, with what the primary lets the others do. */
@Composable internal fun ProfilesPage() = SetPage(app.harbor.core.base.tr("Profiles")) {}

/** One profile (ProfilePages.kt): its name, picture, PIN and the rest. */
@Composable internal fun ProfilePage(id: String) = SetPage(app.harbor.core.base.tr("Profiles")) {}

/** The Harbor account: sessions, devices, recovery, deletion (AccountPages.kt). */
@Composable internal fun HarborAccountPage() = SetPage(app.harbor.core.base.tr("Harbor account")) {}

/** The Stremio account of the profile (AccountPages.kt). */
@Composable internal fun StremioPage() = SetPage(app.harbor.core.base.tr("Stremio")) {}

/** The addons, their order and the directory (AddonsPage.kt). */
@Composable internal fun AddonsPage() = SetPage(app.harbor.core.base.tr("Addons")) {}

/** Over one tracker's settings: whose sign-in, and the way to connect (`TrackerPart`, `LetterboxdPart`, `PublicMetaPart` of TrackerConnect.kt). */
@Composable internal fun TrackerTop(id: String) {}

/** Planned notices of reminders, where they have a line of their own; the iPhone's Settings has none. */
@Composable internal fun ReminderLines() {}

/** Trailers' lines on the Playback page. */
@Composable internal fun TrailerLines() = TrailerSettings()

/** A newer version, at the top of the first page and of About. */
@Composable internal fun UpdateLine() { LocalApp.current?.let { UpdateCard(it.app) } }
