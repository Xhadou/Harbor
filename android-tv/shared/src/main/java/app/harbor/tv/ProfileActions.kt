package app.harbor.tv

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.base.tr
import app.harbor.core.base.trKey
import kotlinx.serialization.json.JsonObject

/** What one profile brings to another, as the form has it ticked. */
data class ProfileBring(
    val parts: Set<ProfileCopy.Part> = emptySet(),
    val addons: Set<String> = emptySet(),
    val addonsHow: ProfileCopy.How = ProfileCopy.How.Merge,
    val watchlistHow: ProfileCopy.How = ProfileCopy.How.Merge,
) {
    val isEmpty: Boolean get() = parts.isEmpty()

    fun turned(part: ProfileCopy.Part, source: ProfileSource?): ProfileBring {
        val on = part !in parts
        val next = copy(parts = if (on) parts + part else parts - part)
        return when {
            part == ProfileCopy.Part.Addons && on -> next.copy(addons = ProfileCopy.usual(source?.addons.orEmpty()))
            part == ProfileCopy.Part.Addons -> next.copy(addonsHow = ProfileCopy.How.Merge)
            part == ProfileCopy.Part.Watchlist && !on -> next.copy(watchlistHow = ProfileCopy.How.Merge)
            else -> next
        }
    }

    fun turned(addon: String): ProfileBring =
        copy(addons = if (addon in addons) addons - addon else addons + addon, addonsHow = ProfileCopy.How.Merge)
}

/** A saved title, with every id it goes by. */
class SavedTitle(val meta: Meta, val ids: List<String>)

/** What a profile has to give: its addons and its library. */
class ProfileSource(val addons: List<JsonObject> = emptyList(), val saved: List<SavedTitle> = emptyList()) {
    fun overlap(other: ProfileSource): Int {
        val theirs = other.saved.flatMap { it.ids }.toSet()
        return saved.count { s -> s.ids.any { it in theirs } }
    }
}

/** A profile's saved titles, wherever they are kept. */
interface Watchlist {
    suspend fun saved(): List<SavedTitle>
    suspend fun set(m: Meta, on: Boolean)
    suspend fun add(all: List<Meta>)
}

/** What [ProfileActions] needs of the app around it. */
interface Household {
    val profiles: List<TvProfile>
    val active: TvProfile?
    fun allows(what: Capability): Boolean
    /** Once the settings changed so far are saved: what is copied is what they are now. */
    suspend fun settled()
    /** Changes the account's roster; what was sent is in [profiles] by the time it is back. False when the edit was refused. */
    suspend fun editRoster(edit: (JsonObject, Long) -> JsonObject?): Boolean
    /** The addons of the profile `holder`, which holds the login: in Stremio, or in Harbor. */
    fun shelf(holder: String): AddonShelf
    fun watchlist(p: TvProfile): Watchlist
    /** What `p` has watched where its Stremio login keeps it. */
    suspend fun inStremio(p: TvProfile, parts: Set<ProfileCopy.Part>): List<ProfileCopy.Edit>
    /** What `p` keeps in its vault goes to the Stremio login it has. */
    fun intoStremio(p: TvProfile)
    /** Another profile's data, settings or keys reached `p`. */
    fun changed(p: TvProfile)
}

/**
 * What the profile forms do: a whole new profile, one's data to another, the primary role, a picture,
 * tabs, settings of its own. One at a time; [note] has why the last didn't go through.
 */
class ProfileActions internal constructor(
    private val home: Household,
    private val vault: Vault,
    private val trackers: () -> Trackers,
    private val settings: () -> ProfileSettingsStore,
    private val writer: SettingsWriter,
    private val pins: ProfilePins,
    private val pictures: OwnPictures,
    private val switches: android.content.SharedPreferences,
) {
    var note by mutableStateOf<String?>(null)
    var working by mutableStateOf(false)
        private set

    private fun profile(id: String) = home.profiles.firstOrNull { it.syncId == id }
    private fun holder(p: TvProfile) = loginHolder(home.profiles, p.syncId)

    private suspend fun <T> one(ignored: T, act: suspend () -> T): T {
        if (working) return ignored
        working = true
        note = null
        try { home.settled(); return act() } finally { working = false }
    }

    /** Sends one roster change, and says why when it didn't go through. */
    private suspend fun roster(edit: (JsonObject, Long) -> JsonObject?): Boolean {
        try {
            if (home.editRoster(edit)) return true
            note = tr("Couldn't change that profile. It may have changed on another device.")
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            note = (e as? HarborException)?.message ?: tr("Couldn't save the change. Try again.")
        }
        return false
    }

    /** Its own profile, or another's as far as the primary lets it. */
    private fun mayChange(p: TvProfile) =
        home.allows(if (p.syncId == home.active?.syncId) Capability.OwnProfile else Capability.OtherProfiles)

    /**
     * A whole new profile. `picture` is one of its own as [OwnPictures.avatar] makes them, which stays on
     * this device; `opens`: a child's PIN is asked for on the way in too. Null when it couldn't be made.
     */
    suspend fun create(draft: ProfileDraft, picture: ByteArray? = null, pin: String? = null, opens: Boolean = false, bring: ProfileBring = ProfileBring()): TvProfile? = one(null) {
        if (!home.allows(Capability.AddProfiles) || !draft.ready) return@one null
        if (draft.kid != null && !home.allows(Capability.OtherProfiles)) return@one null
        val main = home.profiles.firstOrNull { it.isPrimary }
        // A child, or one on the household's login, has nothing of its own to bring things into.
        val brings = if (draft.kid == null && !draft.shares) bring else ProfileBring()
        val made = if (ProfileCopy.Part.Settings in brings.parts) draft.copy(settingsLinked = false) else draft
        val id = newSyncId()
        if (!roster { v, now -> addProfile(v, id, made, now) }) return@one null
        trackers().startFresh(id, kid = made.kid != null)
        picture?.let { pictures.put(it, id) }
        val p = profile(id) ?: return@one null
        if (!p.settingsLinked && ProfileCopy.Part.Settings !in brings.parts) writer.link(id, on = false, among = home.profiles)
        if (pin != null) {
            pins.set(p, pin)
            if (p.kid && opens) pins.setOpens(p, true)
            pins.send(listOf(p))
        }
        if (main != null && !brings.isEmpty) copyParts(brings, main, p)
        profile(id)
    }

    // ------------------------------------------------------------ from one to another

    suspend fun source(of: TvProfile): ProfileSource {
        var addons = emptyList<JsonObject>()
        var saved = emptyList<SavedTitle>()
        quietly { addons = home.shelf(holder(of)).read(); true }
        quietly { saved = home.watchlist(of).saved(); true }
        return ProfileSource(addons, saved)
    }

    /** Copies what was ticked. What `to` watched itself stays beside what it gets. */
    suspend fun bring(b: ProfileBring, from: TvProfile, to: TvProfile): Boolean =
        one(false) { if (from.syncId == to.syncId || !mayChange(to)) false else copyParts(b, from, to) }

    private suspend fun copyParts(b: ProfileBring, from: TvProfile, to: TvProfile): Boolean {
        var ok = true
        if (ProfileCopy.Part.Settings in b.parts) {
            if (to.settingsLinked) ok = roster { v, now -> setSettingsLinked(v, to.syncId, false, now) }
            if (ok) ok = quietly { writer.copy(from.syncId, to.syncId, home.profiles) }
        }
        val target = profile(to.syncId) ?: to
        ok = quietly {
            var through = true
            if (b.parts.any { it == ProfileCopy.Part.Settings || it == ProfileCopy.Part.Watched || it == ProfileCopy.Part.Places }) {
                through = vault.copy(from.syncId, to.syncId, b.parts, home.inStremio(from, b.parts))
                // One with a login of its own reads its places there.
                if (ProfileCopy.Part.Places in b.parts && vault.stremioKey(target.syncId) != null) home.intoStremio(target)
            }
            if (ProfileCopy.Part.Addons in b.parts && b.addons.isNotEmpty()) bringAddons(b, from, target)
            if (ProfileCopy.Part.Watchlist in b.parts) bringWatchlist(b.watchlistHow, from, target)
            through
        } && ok
        if (!ok) note = note ?: tr("Couldn't reach Harbor. Check your connection and try again.")
        home.changed(target)
        return ok
    }

    private suspend fun bringAddons(b: ProfileBring, from: TvProfile, to: TvProfile) {
        val theirs = home.shelf(holder(from)).read()
        val shelf = home.shelf(holder(to))
        val before = shelf.read()
        // Every Stremio account has some: none means the answer wasn't its list, and writing would replace it.
        check(before.isNotEmpty() || !shelf.stremio) { "no addon list" }
        val next = ProfileCopy.addons(theirs, b.addons, before, b.addonsHow)
        if (next == before) return
        shelf.write(before, next)
        // One switched off there comes switched off; one it had already stays as it was.
        val had = before.mapNotNull(AddonManager::urlOf).toSet()
        val off = AddonSwitches.off(switches, from.syncId)
        for (url in next.mapNotNull(AddonManager::urlOf)) if (url !in had && url in off) AddonSwitches.set(url, false, switches, to.syncId)
    }

    private suspend fun bringWatchlist(how: ProfileCopy.How, from: TvProfile, to: TvProfile) {
        val theirs = home.watchlist(from).saved()
        val mine = home.watchlist(to)
        if (how == ProfileCopy.How.Replace) {
            val keep = theirs.flatMap { it.ids }.toSet()
            for (t in mine.saved()) if (t.ids.none { it in keep }) mine.set(t.meta, false)
        }
        mine.add(theirs.map { it.meta })
    }

    // ------------------------------------------------------------ one that is there

    /** The primary role goes to `p`, with the household's keys and what the others may do; true when it has it. */
    suspend fun makePrimary(p: TvProfile): Boolean = one(false) {
        val old = home.profiles.firstOrNull { it.isPrimary } ?: return@one false
        if (old.syncId == p.syncId || p.kid || !home.allows(Capability.OtherProfiles)) return@one false
        // With the vault closed its keys look like none, and the household would lose them.
        if (vault.status() == VaultStatus.Locked) { note = tr("This device needs your key"); return@one false }
        val failed = trKey("Couldn't save the change. Try again.")
        val t = trackers()
        val keys = KeyHandover(keyFields, { t.borrows(p.syncId, it) }, { vault.sealedSetting(old.syncId, it) }, { vault.sealedSetting(p.syncId, it) })
        for ((field, value) in keys.write.toSortedMap()) {
            if (!quietly { vault.writeSealedSetting(p.syncId, field, value) }) { note = tr(failed); return@one false }
        }
        val grants = settings().read(old.syncId)?.get(SecondaryPrivileges.SETTING)
        if (grants != null && settings().read(p.syncId)?.get(SecondaryPrivileges.SETTING) != grants) {
            if (!quietly { settings().write(p.syncId, mapOf(SecondaryPrivileges.SETTING to grants)) }) { note = tr(failed); return@one false }
        }
        if (!roster { v, now -> setPrimary(v, p.syncId, now) }) return@one false
        t.handOver(old.syncId, p.syncId, keys.differ)
        home.changed(profile(p.syncId) ?: p)
        true
    }

    /** On the household's shared settings, or on a copy of its own. */
    suspend fun linkSettings(p: TvProfile, on: Boolean): Boolean = one(false) {
        if (p.kid || p.settingsLinked == on || !mayChange(p)) return@one false
        if (!roster { v, now -> setSettingsLinked(v, p.syncId, on, now) }) return@one false
        val ok = quietly { writer.link(p.syncId, on, home.profiles) }
        if (!ok) note = tr("Couldn't save the change. Try again.")
        home.changed(profile(p.syncId) ?: p)
        ok
    }

    /** The tabs that ask for the profile's PIN. */
    suspend fun lockTabs(p: TvProfile, tabs: Set<String>): Boolean =
        one(false) { !p.kid && mayChange(p) && roster { v, now -> setLockedTabs(v, p.syncId, tabs, now) } }

    sealed interface Picture {
        /** One of the apps' own, which every device shows. */
        data class Bundled(val address: String) : Picture
        /** From a file, as [OwnPictures.avatar] makes them: only on this device. */
        class Own(val png: ByteArray) : Picture
    }

    /** A picture for a profile that is there; null takes it off. */
    suspend fun wear(p: TvProfile, picture: Picture?): Boolean = one(false) {
        if (!mayChange(p)) return@one false
        if (picture is Picture.Own) return@one pictures.put(picture.png, p.syncId)
        val kept = roster { v, now ->
            if (picture is Picture.Bundled) setProfilePicture(v, p.syncId, picture.address, now) else setProfileColour(v, p.syncId, p.color, now)
        }
        // The one of its own goes only once the other is there to be shown.
        if (kept) pictures.put(null, p.syncId)
        kept
    }
}
