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

    /** Whose addons a change is for: the profile that is on when it is asked for, whoever is on by its turn. */
    private class Mine(val profile: String, val shelf: AddonShelf)
    private fun mine(): Mine? = profile()?.let { me -> shelf()?.let { Mine(me, it) } }

    /** Those on this device alone; the ones the account holds by now are its own again and aren't kept twice. */
    private fun outside(list: List<JsonObject>?): List<JsonObject> {
        val me = profile() ?: return emptyList()
        val kept = DeviceAddons.list(secrets, me)
        if (kept.isEmpty() || list == null) return kept
        val left = DeviceAddons.outside(list, kept)
        if (left.size != kept.size) DeviceAddons.set(left, secrets, me)
        return left
    }

    /** What is asked for titles and sources: the account's and this device's, without those switched off. */
    internal fun inUse(on: AddonShelf, list: List<JsonObject>?): List<JsonObject> {
        val switchedOff = profile()?.let { AddonSwitches.off(secrets, it) }.orEmpty()
        return (list.orEmpty() + outside(list)).filter { AddonManager.urlOf(it) !in switchedOff }
    }

    /** `list` is what `on` holds now; what is shown follows it while that shelf is still the profile's. */
    internal fun took(on: AddonShelf, list: List<JsonObject>) {
        if (shelf()?.id != on.id) return
        of = on.id
        account = list
        here = outside(list)
        off = profile()?.let { AddonSwitches.off(secrets, it) }.orEmpty()
        unreadable = false
    }

    /** Reads the profile's list. False when it couldn't be. */
    suspend fun read(): Boolean {
        val on = shelf() ?: return false
        if (of != on.id) forget()
        off = profile()?.let { AddonSwitches.off(secrets, it) }.orEmpty()
        val ok = quietly { took(on, on.read()); true }
        if (!ok && shelf()?.id == on.id && account == null) { unreadable = true; here = outside(null) }
        if (ok) settle()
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
    private suspend fun change(mine: Mine, edit: (List<JsonObject>) -> List<JsonObject>?): Boolean = turn.withLock {
        val on = mine.shelf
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
            val kept = next.mapNotNull(AddonManager::urlOf).toSet()
            for (a in before) if (AddonManager.urlOf(a) !in kept) dropHere(mine.profile, a)
            if (shelf()?.id == on.id) {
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
     * are set again. A new one the account wouldn't take stays on this device. Null: not installed.
     */
    suspend fun install(found: JsonObject, managed: String? = null): Kept? {
        val url = AddonManager.urlOf(found) ?: return null
        val mine = mine() ?: return null
        if (url in busy) return null
        // What it had when this was asked for: by its turn another profile's may be shown.
        val known = account.orEmpty()
        busy = busy + url
        try {
            var there = false
            val done = change(mine) { list ->
                val m = AddonInstall.match(found, list, managed)
                there = m == AddonInstall.Match.There
                AddonInstall.apply(found, m, list)
            }
            if (done || there) { dropHere(mine.profile, found, managed); return Kept.Shelf }
            if (AddonInstall.match(found, known, managed) != AddonInstall.Match.New) return null
            writeHere(mine.profile) { DeviceAddons.put(found, it, managed) }
            return Kept.Here
        } finally { busy = busy - url }
    }

    /** `found` stays on this device: the account can't be written now. */
    internal fun keep(found: JsonObject, managed: String? = null) {
        profile()?.let { me -> writeHere(me) { DeviceAddons.put(found, it, managed) } }
    }

    /**
     * What waits on this device goes into Harbor's own list, once that can be written, as if it were installed now:
     * the same addon with other options is replaced, so none is there twice. A Stremio account's is left as it is.
     */
    suspend fun settle() {
        val mine = mine()?.takeIf { !it.shelf.stremio } ?: return
        if (DeviceAddons.list(secrets, mine.profile).isEmpty()) return
        change(mine) { list ->
            DeviceAddons.list(secrets, mine.profile).fold(list) { l, a ->
                // Another addon from the same place stays: nobody said this one is instead of it.
                val m = AddonInstall.match(a, l).let { if (it is AddonInstall.Match.Replace) AddonInstall.Match.New else it }
                AddonInstall.apply(a, m, l) ?: l
            }
        }
    }

    /** What came of an address: `found` null when nothing there answers as an addon, `kept` null when it couldn't be installed. */
    class Added(val found: JsonObject?, val kept: Kept?)

    /**
     * Installs what is at `url` now, or `known` where nobody answers. It is for the profile that is on when this is
     * asked for: with another one in by the time it is read, nothing is installed. Null then, and while `url` is busy.
     */
    suspend fun add(url: String, known: JsonObject? = null, managed: String? = null): Added? {
        val me = profile() ?: return null
        if (url in busy) return null
        busy = busy + url
        val found = try {
            if (account == null) read()
            look(url) ?: known
        } finally { busy = busy - url }
        if (profile() != me) return null
        return Added(found ?: return Added(null, null), install(found, managed))
    }

    /** False when it couldn't be taken off. */
    suspend fun remove(a: JsonObject): Boolean {
        val url = AddonManager.urlOf(a) ?: return false
        val mine = mine() ?: return false
        val me = mine.profile
        if (url in busy) return false
        if (isHere(url)) {
            dropHere(me, a)
            AddonSwitches.set(url, true, secrets, me)
            off = AddonSwitches.off(secrets, me)
            return true
        }
        busy = busy + url
        try {
            if (!change(mine) { AddonManager.remove(it, url, keepProtected = mine.shelf.stremio) }) return false
            AddonSwitches.set(url, true, secrets, me)
            if (profile() == me) off = AddonSwitches.off(secrets, me)
            return true
        } finally { busy = busy - url }
    }

    // ------------------------------------------------------------ on this device alone

    private fun dropHere(me: String, a: JsonObject, managed: String? = null) {
        val url = AddonManager.urlOf(a)
        fun gone(k: JsonObject) = AddonManager.urlOf(k).let { it == url || (managed != null && it == managed) }
        if (DeviceAddons.list(secrets, me).any(::gone)) writeHere(me) { l -> l.filterNot(::gone) }
    }

    private fun writeHere(me: String, edit: (List<JsonObject>) -> List<JsonObject>) {
        val next = edit(DeviceAddons.list(secrets, me))
        DeviceAddons.set(next, secrets, me)
        if (profile() != me) return
        here = next
        shelf()?.let { changed(it.id, account) }
    }

    /** Another order for those on this device alone. */
    fun orderHere(next: List<JsonObject>) {
        writeHere(profile() ?: return) { AddonOrder.apply(it, next.mapNotNull(AddonManager::urlOf)) }
    }

    /** Everything on this device alone goes to the end of the account's list. Throws [DeviceAddons.Failed]. */
    suspend fun moveToAccount(step: suspend (AddonOrder.Step) -> Unit = {}): DeviceAddons.Moved {
        val mine = mine()?.takeIf { it.shelf.stremio } ?: throw DeviceAddons.Failed(DeviceAddons.Failure.Unreachable)
        val me = mine.profile
        return turn.withLock {
            val before = DeviceAddons.list(secrets, me)
            val m = DeviceAddons.move(before, mine.shelf, ask, step) { AddonOrder.backUp(it, secrets, me, now()) }
            // One that came to this device meanwhile stays with those that couldn't go.
            val gone = (before - m.left.toSet()).mapNotNull(AddonManager::urlOf).toSet()
            DeviceAddons.set(DeviceAddons.list(secrets, me).filter { AddonManager.urlOf(it) !in gone }, secrets, me)
            if (profile() == me) read()
            shelf()?.let { changed(it.id, account) }
            m
        }
    }

    // ------------------------------------------------------------ the order

    fun backups(): List<AddonOrder.Backup> = profile()?.let { AddonOrder.backups(secrets, it) }.orEmpty()

    /**
     * Saves the account's addons in another order. `baseline`: the list as it was when the page opened,
     * which must still be the account's. Throws [AddonOrder.Failed] when it isn't, or couldn't be written.
     */
    suspend fun saveOrder(baseline: List<JsonObject>, next: List<JsonObject>, step: suspend (AddonOrder.Step) -> Unit = {}) {
        val mine = mine() ?: throw AddonOrder.Failed(AddonOrder.Failure.Unreachable)
        turn.withLock {
            AddonOrder.save(mine.shelf, baseline, next, step) { AddonOrder.backUp(baseline, secrets, mine.profile, now()) }
            took(mine.shelf, next)
            changed(mine.shelf.id, next)
        }
    }
}
