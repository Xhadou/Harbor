package app.harbor.tv

import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.JsonObject

/**
 * The profile's own addons as the Addons pages show and change them: the account's in order, then those
 * on this device alone. Each change reads the list fresh and applies itself to that, so what another
 * device changed isn't written over.
 */
class AddonDesk internal constructor(
    /** Addresses can hold keys: these lie with the secrets. */
    private val secrets: SharedPreferences,
    private val profile: () -> String?,
    private val shelf: () -> AddonShelf?,
    private val adult: () -> Boolean,
    private val ask: suspend (String) -> JsonObject?,
    private val now: () -> Long = System::currentTimeMillis,
    /** The list in use may be another now; `account` is the shelf's, as far as it is known. */
    private val changed: (shelf: String, account: List<JsonObject>?) -> Unit,
) {
    /** The account's; null until it is read. */
    var account by mutableStateOf<List<JsonObject>?>(null)
        private set
    /** On this device alone. */
    var here by mutableStateOf<List<JsonObject>>(emptyList())
        private set
    /** Switched off on this device, by address. */
    var off by mutableStateOf<Set<String>>(emptySet())
        private set
    /** By address, while each is installed or taken off. */
    var busy by mutableStateOf<Set<String>>(emptySet())
        private set
    /** The account's list couldn't be read. */
    var unreadable by mutableStateOf(false)
        private set
    private var of: String? = null
    private val turn = Mutex()

    val stremio: Boolean get() = shelf()?.stremio == true
    val all: List<JsonObject> get() = account.orEmpty() + here

    /** What the page lists: neither what never belongs there, nor adult addons unless they are asked for. */
    val installed: List<JsonObject> get() = all.filter { !AddonManager.isAlwaysHidden(it) && (adult() || !AddonManager.isAdult(it)) }

    fun isHere(url: String): Boolean = here.any { AddonManager.urlOf(it) == url }
    fun own(id: String?): JsonObject? = id?.let { i -> all.firstOrNull { AddonManager.idOf(it) == i } }
    fun isOn(url: String): Boolean = url !in off

    /** Another profile, or another login: what is shown is not its own. */
    internal fun forget() {
        account = null
        here = emptyList()
        off = emptySet()
        of = null
        unreadable = false
    }

    /** Those on this device alone; the ones the account holds by now are its own again and aren't kept twice. */
    private fun outside(on: AddonShelf, list: List<JsonObject>?): List<JsonObject> {
        val me = profile() ?: return emptyList()
        if (!on.stremio) return emptyList()
        val kept = DeviceAddons.list(secrets, me)
        if (kept.isEmpty() || list == null) return kept
        val left = DeviceAddons.outside(list, kept)
        if (left.size != kept.size) DeviceAddons.set(left, secrets, me)
        return left
    }

    /** What is asked for titles and sources: the account's and this device's, without those switched off. */
    internal fun inUse(on: AddonShelf, list: List<JsonObject>?): List<JsonObject> {
        val switchedOff = profile()?.let { AddonSwitches.off(secrets, it) }.orEmpty()
        return (list.orEmpty() + outside(on, list)).filter { AddonManager.urlOf(it) !in switchedOff }
    }

    /** `list` is what `on` holds now; what is shown follows it while that shelf is still the profile's. */
    internal fun took(on: AddonShelf, list: List<JsonObject>) {
        if (shelf()?.id != on.id) return
        of = on.id
        account = list
        here = outside(on, list)
        off = profile()?.let { AddonSwitches.off(secrets, it) }.orEmpty()
        unreadable = false
    }

    /** Reads the profile's list. False when it couldn't be. */
    suspend fun read(): Boolean {
        val on = shelf() ?: return false
        if (of != on.id) forget()
        off = profile()?.let { AddonSwitches.off(secrets, it) }.orEmpty()
        val ok = quietly { took(on, on.read()); true }
        if (!ok && shelf()?.id == on.id && account == null) { unreadable = true; here = outside(on, null) }
        return ok
    }

    fun turn(url: String, on: Boolean) {
        val me = profile() ?: return
        AddonSwitches.set(url, on, secrets, me)
        off = AddonSwitches.off(secrets, me)
        shelf()?.let { changed(it.id, account) }
    }

    /** An addon as it describes itself at `url` now; null when nothing there answers as one. */
    suspend fun look(url: String): JsonObject? {
        var found: JsonObject? = null
        quietly { found = ask(url); true }
        return found
    }

    /**
     * One change to the list where it is kept, after those before it. `change` gives null when there is
     * nothing to do. True once it is saved.
     */
    private suspend fun change(edit: (List<JsonObject>) -> List<JsonObject>?): Boolean = turn.withLock {
        val on = shelf() ?: return@withLock false
        var done = false
        quietly {
            val before = on.read()
            // Every Stremio account has some: none means the answer wasn't its list, and writing would replace it.
            check(before.isNotEmpty() || !on.stremio) { "no addon list" }
            val next = edit(before)
            if (next == null || next == before) { took(on, before); return@quietly true }
            on.write(before, next)
            done = true
            // What was taken off doesn't come back from this device's own list.
            if (shelf()?.id == on.id) {
                val kept = next.mapNotNull(AddonManager::urlOf).toSet()
                for (a in before) if (AddonManager.urlOf(a) !in kept) dropHere(a)
                took(on, next)
                changed(on.id, next)
            }
            true
        }
        done
    }

    /** Where an addon is after it was installed. */
    enum class Kept { Shelf, Here }

    /**
     * Installs `found`, or its new options; there already included. `managed`: the address whose options
     * are set again. A new one the Stremio account wouldn't take stays on this device. Null: not installed.
     */
    suspend fun install(found: JsonObject, managed: String? = null): Kept? {
        val url = AddonManager.urlOf(found) ?: return null
        val on = shelf() ?: return null
        if (url in busy) return null
        busy = busy + url
        try {
            var there = false
            val done = change { list ->
                val m = AddonInstall.match(found, list, managed)
                there = m == AddonInstall.Match.There
                AddonInstall.apply(found, m, list)
            }
            if (shelf()?.id != on.id) return if (done || there) Kept.Shelf else null
            if (done || there) { dropHere(found, managed); return Kept.Shelf }
            if (!on.stremio || AddonInstall.match(found, account.orEmpty(), managed) != AddonInstall.Match.New) return null
            writeHere { DeviceAddons.put(found, it, managed) }
            return Kept.Here
        } finally { busy = busy - url }
    }

    /** False when it couldn't be taken off. */
    suspend fun remove(a: JsonObject): Boolean {
        val url = AddonManager.urlOf(a) ?: return false
        val me = profile() ?: return false
        if (url in busy) return false
        if (isHere(url)) {
            dropHere(a)
            AddonSwitches.set(url, true, secrets, me)
            off = AddonSwitches.off(secrets, me)
            return true
        }
        busy = busy + url
        try {
            if (!change { AddonManager.remove(it, url, keepProtected = stremio) }) return false
            AddonSwitches.set(url, true, secrets, me)
            if (profile() == me) off = AddonSwitches.off(secrets, me)
            return true
        } finally { busy = busy - url }
    }

    // ------------------------------------------------------------ on this device alone

    private fun dropHere(a: JsonObject, managed: String? = null) {
        val url = AddonManager.urlOf(a)
        fun gone(k: JsonObject) = AddonManager.urlOf(k).let { it == url || (managed != null && it == managed) }
        val me = profile() ?: return
        if (DeviceAddons.list(secrets, me).any(::gone)) writeHere { l -> l.filterNot(::gone) }
    }

    private fun writeHere(edit: (List<JsonObject>) -> List<JsonObject>) {
        val me = profile() ?: return
        val next = edit(DeviceAddons.list(secrets, me))
        DeviceAddons.set(next, secrets, me)
        here = next
        shelf()?.let { changed(it.id, account) }
    }

    /** Another order for those on this device alone. */
    fun orderHere(next: List<JsonObject>) = writeHere { AddonOrder.apply(it, next.mapNotNull(AddonManager::urlOf)) }

    /** Everything on this device alone goes to the end of the account's list. Throws [DeviceAddons.Failed]. */
    suspend fun moveToAccount(step: suspend (AddonOrder.Step) -> Unit = {}): DeviceAddons.Moved = turn.withLock {
        val on = shelf()?.takeIf { it.stremio } ?: throw DeviceAddons.Failed(DeviceAddons.Failure.Unreachable)
        val me = profile() ?: throw DeviceAddons.Failed(DeviceAddons.Failure.Unreachable)
        val m = DeviceAddons.move(DeviceAddons.list(secrets, me), on, ask, step) { AddonOrder.backUp(it, secrets, me, now()) }
        DeviceAddons.set(m.left, secrets, me)
        if (profile() == me) read()
        shelf()?.let { changed(it.id, account) }
        m
    }

    // ------------------------------------------------------------ the order

    fun backups(): List<AddonOrder.Backup> = profile()?.let { AddonOrder.backups(secrets, it) }.orEmpty()

    /**
     * Saves the account's addons in another order. `baseline`: the list as it was when the page opened,
     * which must still be the account's. Throws [AddonOrder.Failed] when it isn't, or couldn't be written.
     */
    suspend fun saveOrder(baseline: List<JsonObject>, next: List<JsonObject>, step: suspend (AddonOrder.Step) -> Unit = {}) = turn.withLock {
        val on = shelf() ?: throw AddonOrder.Failed(AddonOrder.Failure.Unreachable)
        val me = profile() ?: throw AddonOrder.Failed(AddonOrder.Failure.Unreachable)
        AddonOrder.save(on, baseline, next, step) { AddonOrder.backUp(baseline, secrets, me, now()) }
        took(on, next)
        changed(on.id, next)
    }
}
