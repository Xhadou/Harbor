package app.harbor.phone.pages.settings

import androidx.compose.runtime.Composable
import androidx.compose.runtime.snapshotFlow
import app.harbor.core.base.tr
import app.harbor.phone.base.PhoneParts
import app.harbor.phone.base.SettingsDoor
import app.harbor.phone.look.Line
import app.harbor.phone.look.Lines
import app.harbor.phone.look.Says
import app.harbor.phone.pages.start.said
import app.harbor.tv.AccountEdits
import app.harbor.tv.AppModel
import app.harbor.tv.ProfileActions
import app.harbor.tv.TvProfile
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.JsonObject

/** The pages of Settings about the account, its profiles and their addons. */
sealed interface AccountStop {
    data object Harbor : AccountStop
    data object Stremio : AccountStop
    data object Profiles : AccountStop
    data class Profile(val id: String) : AccountStop
    data class Picture(val id: String) : AccountStop
    data class Bring(val id: String) : AccountStop
    data object Heir : AccountStop
    data object Addons : AccountStop
    data object AddonOrder : AccountStop
    data object Directory : AccountStop
    /** One of the profile's own, or one of the directory's. */
    data class OneAddon(val descriptor: JsonObject) : AccountStop
}

/** How a page moves on within Settings. `top`: back to the first page, as after the profile's own standing has changed. */
class AccountWay(val back: () -> Unit, val go: (AccountStop) -> Unit, val top: () -> Unit)

/** One of these pages. Nothing of any is drawn for a child, wherever the way to it came from. */
@Composable
fun AccountStopPage(parts: PhoneParts, stop: AccountStop, way: AccountWay) {
    if (SettingsDoor.of(parts.app.active, held = false) == SettingsDoor.Shut) return
    when (stop) {
        AccountStop.Harbor -> HarborPage(parts, way.back)
        AccountStop.Stremio -> StremioPage(parts, way.back)
        AccountStop.Profiles -> ProfilesPage(parts, way)
        is AccountStop.Profile -> ProfilePage(parts, stop.id, way)
        is AccountStop.Picture -> ProfilePicturePage(parts, stop.id, way.back)
        is AccountStop.Bring -> BringPage(parts, stop.id, way.back)
        AccountStop.Heir -> HeirPage(parts, way)
        AccountStop.Addons -> AddonsPage(parts, way)
        AccountStop.AddonOrder -> AddonOrderPage(parts, way.back)
        AccountStop.Directory -> DirectoryPage(parts, way)
        is AccountStop.OneAddon -> AddonPage(parts, stop.descriptor, way.back)
    }
}

// ------------------------------------------------------------ what all of them say and ask

/** What went wrong, in a word over the page. */
internal fun unsaid(note: String?) = Says.say(said(note) ?: tr("Couldn't save the change. Try again."), "exclamationmark.triangle")
internal fun unreachable() = Says.say(tr("Couldn't reach Harbor. Check your connection and try again."), "exclamationmark.triangle")

/** One change after another. The model turns away whatever comes while it is at one, so a second one waits here instead. */
class Turns {
    private val one = Mutex()
    /** `busy`: the model is at something else. */
    suspend fun <T> take(busy: () -> Boolean, does: suspend () -> T): T = one.withLock {
        snapshotFlow(busy).first { !it }
        does()
    }
}

private val turns = Turns()
internal suspend fun <T> AppModel.inTurn(does: suspend () -> T): T = turns.take({ accountEdits.working || profileActions.working }, does)

/** One change to the roster, and whether it went through; why not is said. */
internal suspend fun AppModel.edit(change: (JsonObject, Long) -> JsonObject?): Boolean = inTurn {
    var done = false
    accountEdits.change(change) { done = true }
    accountEdits.settled()
    if (!done) unsaid(accountEdits.note)
    done
}

/** One of the profile forms' deeds, for the profile as it is by then; why not is said. */
internal suspend fun AppModel.act(id: String, go: suspend ProfileActions.(TvProfile) -> Boolean): Boolean = inTurn {
    val p = profiles.firstOrNull { it.syncId == id } ?: return@inTurn false
    profileActions.go(p).also { if (!it) unsaid(profileActions.note) }
}

/** Waits for what the account's edits are at. */
internal suspend fun AccountEdits.settled() { snapshotFlow { working }.first { !it } }

/** A page's whole content where the profile may not use it, and the way to one that may. */
@Composable
fun Restricted(app: AppModel, text: String) = Lines(head = tr("Accessible for primary profile"), foot = text) { Line(tr("Switch profile")) { app.switchProfile() } }
