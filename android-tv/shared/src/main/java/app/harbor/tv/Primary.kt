package app.harbor.tv

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

// A profile made whole in one change, and the primary role handed to another profile
// (profiles.tsx `createProfile` and `setPrimary`, profile-sync/primary-handover.ts).

/** What the new-profile form came to. */
data class ProfileDraft(
    val colour: String,
    val name: String = "",
    /** One of the apps' pictures; null shows the initials, or a picture kept on this device. */
    val avatar: String? = null,
    val kid: Kid? = null,
    val lockedTabs: Set<String> = emptySet(),
    /** On the primary's Stremio login, or one of its own. */
    val shares: Boolean = true,
    val settingsLinked: Boolean = true,
) {
    data class Kid(val age: Int = KID_AGE, val minutes: Int? = null)

    val ready: Boolean get() = name.isNotBlank()
}

fun addProfile(value: JsonObject, syncId: String, d: ProfileDraft, now: Long): JsonObject? {
    var next = addProfile(value, syncId, d.name, d.colour, d.avatar, now) ?: return null
    val kid = d.kid
    if (kid != null) {
        next = setKid(next, syncId, true, now) ?: return null
        next = setKidAge(next, syncId, kid.age, now) ?: return null
        return setDailyLimit(next, syncId, kid.minutes, now)
    }
    // A child stays on the login and the settings of the household: the form shows neither choice for one.
    if (d.lockedTabs.isNotEmpty()) next = setLockedTabs(next, syncId, d.lockedTabs, now) ?: return null
    if (!d.shares && parseRoster(next).firstOrNull { it.syncId == syncId }?.shareWith != null) next = withShare(next, syncId, null, now) ?: return null
    if (!d.settingsLinked) next = setSettingsLinked(next, syncId, false, now) ?: return null
    return next
}

/** The role goes to `syncId`: never to a child, and nobody's Stremio login changes hands with it. */
fun setPrimary(value: JsonObject, syncId: String, now: Long): JsonObject? {
    val list = value["profiles"] as? JsonArray ?: return null
    val household = parseRoster(value)
    val to = household.firstOrNull { it.syncId == syncId } ?: return null
    if (to.isPrimary || to.kid) return null
    return JsonObject(value + ("profiles" to JsonArray(list.map { e ->
        val p = e as? JsonObject ?: return@map e
        // One that was removed keeps what it said.
        val who = household.firstOrNull { it.syncId == idOf(p) }?.takeIf { live(p) } ?: return@map e
        if (who.syncId != syncId && !who.isPrimary) return@map e
        val changes = mapOf("isPrimary" to JsonPrimitive(who.syncId == syncId), "updatedAt" to JsonPrimitive(now))
        JsonObject(p + if (who.syncId == syncId) changes + ("kid" to JsonNull) else changes)
    })))
}

/** The API keys the next primary needs of its own before it has the role. A key it hasn't filled in stays the household's. */
class KeyHandover(fields: List<String>, borrows: (String) -> Boolean, theirs: (String) -> String?, own: (String) -> String?) {
    /** To write into its settings. */
    val write = LinkedHashMap<String, String>()
    /** Keys it had of its own that differ: the old primary keeps its own of these, and follows the new one for the rest. */
    val differ = LinkedHashSet<String>()

    init {
        for (f in fields) {
            val old = theirs(f)?.trim().orEmpty()
            val held = own(f)?.trim().orEmpty()
            val mine = if (borrows(f)) "" else held
            if (mine.isNotEmpty() && mine != old) differ += f
            val next = mine.ifEmpty { old }
            if (next != held) write[f] = next
        }
    }
}

/** The sign-ins every app here uses. */
internal val usedSignins: List<String> = Tracker.entries.map { it.key } + PublicMetaDb.KEY

/**
 * Every sign-in a profile takes from the primary or has of its own. This app doesn't use them all, but
 * they go with the role and are kept with the rest.
 */
internal val signinItems: List<String> = Tracker.entries.map { it.key } +
    listOf("harbor.iptv.playlists.v1", "harbor.sports.api-sports.v1", "harbor.publicmetadb.session.v1", "harbor.letterboxd.session.v1")
