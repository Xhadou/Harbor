package app.harbor.tv

import app.harbor.core.base.tr
import app.harbor.core.base.trKey
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive

/*
 * Changes to the household's profiles, made on the roster document (the `profiles` section) as
 * the Mac's profile editor makes them (src/lib/profile-sync/roster.ts `toWire`): only the profile
 * changed is touched, stamped with the time, and every field this build doesn't know is kept.
 * Each returns the new document, or null when the change can't be made.
 */

/** The Mac's profile colours (profiles.tsx PROFILE_COLORS), named for the TV. */
val PROFILE_COLOURS = listOf(
    "#7dd3fc" to "Sky", "#60a5fa" to "Blue", "#a78bfa" to "Violet", "#f472b6" to "Pink", "#fb7185" to "Rose",
    "#fb923c" to "Orange", "#fbbf24" to "Amber", "#a3e635" to "Lime", "#34d399" to "Green", "#22d3ee" to "Cyan",
)

/** A kid profile's daily limits, as the Mac offers them (kids-setup-panel.tsx). */
val DAILY_LIMITS: List<Int?> = listOf(null, 30, 60, 90, 120, 180)

/** The ages the Mac offers for a kid profile (kids-setup-panel.tsx). */
val KID_AGES: List<Int> = listOf(3, 5, 7, 9, 12)

fun dailyLimitLabel(minutes: Int?): String = when (minutes) {
    null -> tr("No limit")
    60 -> "1 hour a day"
    90 -> "1½ hours a day"
    else -> if (minutes % 60 == 0) "${minutes / 60} hours a day" else "$minutes minutes a day"
}

/** The first of the Mac's colours no profile has yet, as the Mac picks one. */
internal fun freeColour(taken: Collection<String>): String =
    PROFILE_COLOURS.map { it.first }.firstOrNull { it !in taken } ?: PROFILE_COLOURS[taken.size % PROFILE_COLOURS.size].first

fun colourName(hex: String): String = PROFILE_COLOURS.firstOrNull { it.first.equals(hex, ignoreCase = true) }?.second ?: "Your own"

/** A new profile's id, in the Mac's shape (roster.ts `newSyncId`). */
internal fun newSyncId(): String = "s_${java.util.UUID.randomUUID()}"

private const val NAME_MAX = 32
internal const val KID_AGE = 7

internal fun idOf(e: JsonElement) = (e as? JsonObject)?.get("syncId")?.let { it as? JsonPrimitive }?.contentOrNull

internal fun live(e: JsonElement): Boolean {
    val d = (e as? JsonObject)?.get("deletedAt") ?: return true
    return d is JsonNull
}

private fun profilesOf(value: JsonObject): List<JsonElement> = (value["profiles"] as? JsonArray).orEmpty()

private fun cleanName(name: String): String? = name.trim().take(NAME_MAX).takeIf { it.isNotEmpty() }

/** The document with `syncId`'s live profile changed by `change` (null refuses) and stamped `now`. */
private fun editOne(value: JsonObject, syncId: String, now: Long, change: (JsonObject) -> Map<String, JsonElement>?): JsonObject? {
    val list = profilesOf(value)
    val target = list.firstOrNull { idOf(it) == syncId && live(it) } as? JsonObject ?: return null
    val changes = change(target) ?: return null
    val next = JsonArray(list.map { e -> if (e === target) JsonObject(target + changes + ("updatedAt" to JsonPrimitive(now))) else e })
    return JsonObject(value + ("profiles" to next))
}

/**
 * Adds a profile, as the Mac's `createProfile`: not the primary, on the login the primary uses,
 * not a kid. The first profile on an account with none is its primary.
 */
internal fun addProfile(value: JsonObject, syncId: String, name: String, colour: String, avatar: String?, now: Long): JsonObject? {
    val clean = cleanName(name) ?: return null
    val list = profilesOf(value)
    if (list.any { idOf(it) == syncId }) return null
    val household = parseRoster(value)
    val login = household.firstOrNull { it.isPrimary }?.let { loginHolder(household, it.syncId) }
    val first = list.none(::live)
    val profile = buildMap<String, JsonElement> {
        put("syncId", JsonPrimitive(syncId))
        put("name", JsonPrimitive(clean))
        put("avatar", avatar?.let(::JsonPrimitive) ?: JsonNull)
        put("color", JsonPrimitive(colour))
        put("isPrimary", JsonPrimitive(first))
        put("kid", JsonNull)
        put("hideContent", JsonNull)
        put("lockedTabs", JsonNull)
        put("settingsLinked", JsonPrimitive(true))
        if (!first && login != null) put("shareStremioWith", JsonPrimitive(login))
        put("createdAt", JsonPrimitive(now))
        put("updatedAt", JsonPrimitive(now))
        put("deletedAt", JsonNull)
    }
    return JsonObject(value + ("profiles" to JsonArray(list + JsonObject(profile))))
}

fun renameProfile(value: JsonObject, syncId: String, name: String, now: Long): JsonObject? {
    val clean = cleanName(name) ?: return null
    return editOne(value, syncId, now) { mapOf("name" to JsonPrimitive(clean)) }
}

/** A colour of its own: the picture goes, and the profile shows its initial on the colour. */
fun setProfileColour(value: JsonObject, syncId: String, colour: String, now: Long): JsonObject? =
    editOne(value, syncId, now) { mapOf("color" to JsonPrimitive(colour), "avatar" to JsonNull) }

/** One of the pictures bundled with the apps ("/avatars/…" or "/kids/avatars/…"), the only kind every device can show. */
fun setProfilePicture(value: JsonObject, syncId: String, avatar: String, now: Long): JsonObject? {
    if (!avatar.startsWith("/avatars/") && !avatar.startsWith("/kids/avatars/")) return null
    return editOne(value, syncId, now) { mapOf("avatar" to JsonPrimitive(avatar)) }
}

/** Kids on or off. Never the primary; a kid's age and limit are kept while it stays one. */
fun setKid(value: JsonObject, syncId: String, on: Boolean, now: Long): JsonObject? = editOne(value, syncId, now) { p ->
    if (p["isPrimary"]?.jsonPrimitive?.contentOrNull == "true") return@editOne null
    val kid = p["kid"] as? JsonObject
    when {
        !on -> mapOf("kid" to JsonNull)
        kid != null -> emptyMap()
        else -> mapOf("kid" to JsonObject(mapOf("age" to JsonPrimitive(KID_AGE), "curfewMinutes" to JsonNull)))
    }
}

fun setKidAge(value: JsonObject, syncId: String, age: Int, now: Long): JsonObject? = editOne(value, syncId, now) { p ->
    val kid = p["kid"] as? JsonObject ?: return@editOne null
    mapOf("kid" to JsonObject(kid + ("age" to JsonPrimitive(age))))
}

/** A kid profile's daily limit in minutes; null for none. */
fun setDailyLimit(value: JsonObject, syncId: String, minutes: Int?, now: Long): JsonObject? = editOne(value, syncId, now) { p ->
    val kid = p["kid"] as? JsonObject ?: return@editOne null
    val age = kid["age"]?.jsonPrimitive?.intOrNull ?: KID_AGE
    mapOf("kid" to JsonObject(kid + mapOf("age" to JsonPrimitive(age), "curfewMinutes" to (minutes?.let(::JsonPrimitive) ?: JsonNull))))
}

/**
 * Takes a profile off the account. It stays on the roster marked removed (a tombstone, as
 * roster-section.ts `noteProfileDeleted` leaves), or a device that still has it sends it back.
 * Never the primary, and never the profile that is on. A Stremio login it held for others goes
 * to `heir` ([loginHeir]), whom they are linked to instead; null refuses a roster on which
 * someone else would now take it over.
 */
internal fun removeProfile(value: JsonObject, syncId: String, active: String?, heir: String?, now: Long): JsonObject? {
    if (syncId == active) return null
    val household = parseRoster(value)
    if (loginHeir(household, syncId) != heir) return null
    var next = editOne(value, syncId, now) { p ->
        if (p["isPrimary"]?.jsonPrimitive?.contentOrNull == "true") null else mapOf("deletedAt" to JsonPrimitive(now))
    } ?: return null
    if (heir == null) return next
    for (p in household) {
        if (p.syncId == syncId || loginHolder(household, p.syncId) != syncId) continue
        next = withShare(next, p.syncId, heir.takeIf { it != p.syncId }, now) ?: return null
    }
    return next
}

/** The places a profile's PIN can hold back (lockable-tabs.ts), and what they are called. */
val lockableTabs: List<Pair<String, String>> = listOf(
    "discover" to trKey("Discover"), "movies" to trKey("Movies"), "shows" to trKey("Shows"), "sports" to trKey("Sports"),
    "anime" to trKey("Anime"), "liveTv" to trKey("Live TV"), "calendar" to trKey("Calendar"), "library" to trKey("My Library"),
    "addons" to trKey("Addons"),
)

/** Which places wait for the PIN. As the Mac writes it: every place named, or null when none does. */
fun setLockedTabs(value: JsonObject, syncId: String, tabs: Set<String>, now: Long): JsonObject? = editOne(value, syncId, now) { p ->
    if (tabs.isEmpty()) return@editOne mapOf("lockedTabs" to JsonNull)
    // A place a newer build added stays as it was.
    val kept = p["lockedTabs"] as? JsonObject ?: JsonObject(emptyMap())
    mapOf("lockedTabs" to JsonObject(kept + lockableTabs.associate { (key, _) -> key to JsonPrimitive(key in tabs) }))
}

/** On the household's shared settings, or on its own. */
fun setSettingsLinked(value: JsonObject, syncId: String, linked: Boolean, now: Long): JsonObject? =
    editOne(value, syncId, now) { mapOf("settingsLinked" to JsonPrimitive(linked)) }
