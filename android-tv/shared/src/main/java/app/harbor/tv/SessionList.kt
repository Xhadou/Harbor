package app.harbor.tv

import java.text.DateFormat
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull

/** A device signed in to the Harbor account, as Settings lists it (sessions.ts `SessionView`). */
data class SessionInfo(
    val id: String, val name: String, val app: String, val os: String, val lastSeen: Long,
    val current: Boolean,
    /** This device may sign it out: it was on the account before that one arrived. */
    val endable: Boolean,
) {
    enum class Kind { Television, Phone, Laptop, Computer }

    /** The picture for the kind of device it is. */
    val kind: Kind
        get() = when {
            os.startsWith("Android") -> if (name == "Android TV") Kind.Television else Kind.Phone
            os.startsWith("iOS") -> Kind.Phone
            os.startsWith("macOS") -> Kind.Laptop
            else -> Kind.Computer
        }

    /** When it was last used: the time within a day, the weekday within a week, a date after that. */
    fun seen(now: Long, locale: Locale = Locale.getDefault(), zone: TimeZone = TimeZone.getDefault()): String {
        val age = now - lastSeen
        val format = when {
            age < DAY_MS -> DateFormat.getTimeInstance(DateFormat.SHORT, locale)
            age < 7 * DAY_MS -> SimpleDateFormat("EEE", locale)
            else -> DateFormat.getDateInstance(DateFormat.SHORT, locale)
        }
        format.timeZone = zone
        return format.format(Date(lastSeen))
    }
}

data class SessionList(val sessions: List<SessionInfo> = emptyList(), val autoEndDays: Int = 180) {
    companion object {
        val choices = listOf(7, 30, 90, 180, 365)
    }
}

private const val DAY_MS = 24 * 3600_000L
private const val SKEW_MS = 5 * 60_000L

private fun JsonObject.said(k: String) = (this[k] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.contentOrNull
private fun JsonObject.at(k: String) = (this[k] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.let { it.longOrNull ?: it.doubleOrNull?.toLong() }
private fun JsonArray.devices() = firstNotNullOfOrNull { e -> (e as? JsonObject)?.takeIf { it.said("key") == Sessions.KEY } }

/** Every device on the account, this one first, from a fresh read of `state`. */
fun Sessions.list(state: JsonArray): SessionList {
    val account = harbor.accountId ?: return SessionList()
    val value = state.devices()?.get("value") as? JsonObject
    val all = sessionsOf(value)
    val order = observe(account, all)
    val own = readOwn(account)?.id
    val autoEnd = value?.at("autoEndDays")?.toInt()?.takeIf { it in SessionList.choices } ?: 180
    val limit = autoEnd * DAY_MS
    val now = now()
    val sessions = all.mapNotNull { (id, s) ->
        val seen = s.at("lastSeen") ?: return@mapNotNull null
        val by = s.said("endedBy")
        val at = s.at("endedAt")
        if (by != null && at != null && at <= now + SKEW_MS) {
            val counts = if (s.said("endReason") == "inactive") at - seen > limit else by == id || isOlder(order, by, id)
            if (counts) return@mapNotNull null
        }
        SessionInfo(
            id, s.said("name").orEmpty(), s.said("app").orEmpty(), s.said("os").orEmpty(), seen,
            current = id == own, endable = own != null && id != own && isOlder(order, own, id),
        )
    }
    return SessionList(sessions.sortedWith(compareByDescending<SessionInfo> { it.current }.thenByDescending { it.lastSeen }), autoEnd)
}

suspend fun Sessions.list(): SessionList = list(sync.state())

/** This device's own name in the list; blank goes back to what kind of device it is. */
suspend fun Sessions.rename(name: String) {
    val own = readOwn(harbor.accountId ?: return)?.id ?: return
    val now = now()
    val clean = name.trim().take(60).trim().ifEmpty { device }
    edit { sessions, _ ->
        val mine = sessions[own] ?: return@edit
        sessions[own] = JsonObject(mine + mapOf("name" to JsonPrimitive(clean), "lastSeen" to JsonPrimitive(now), "updatedAt" to JsonPrimitive(now)))
    }
}

/** Signs out devices that arrived after this one; any other id is left alone. */
suspend fun Sessions.end(ids: Set<String>) {
    val account = harbor.accountId ?: return
    val own = readOwn(account)?.id ?: return
    val order = readOrder(account)
    val now = now()
    edit { sessions, _ ->
        for (id in ids) {
            if (!isOlder(order, own, id)) continue
            val target = sessions[id]?.takeIf { it.said("endedBy") == null } ?: continue
            sessions[id] = JsonObject(target + mapOf(
                "endedBy" to JsonPrimitive(own), "endedAt" to JsonPrimitive(now),
                "endReason" to JsonPrimitive("signed-out"), "updatedAt" to JsonPrimitive(now),
            ))
        }
    }
}

suspend fun Sessions.setAutoEnd(days: Int) {
    if (days !in SessionList.choices) return
    val now = now()
    edit { _, doc ->
        doc["autoEndDays"] = JsonPrimitive(days)
        doc["autoEndUpdatedAt"] = JsonPrimitive(now)
    }
}

/** Reads, changes and writes the list, again when another device wrote first. */
private suspend fun Sessions.edit(change: (MutableMap<String, JsonObject>, MutableMap<String, JsonElement>) -> Unit) {
    var current = sync.state().devices()
    repeat(4) {
        val doc = (current?.get("value") as? JsonObject).orEmpty().toMutableMap()
        val sessions = sessionsOf(JsonObject(doc)).toMutableMap()
        change(sessions, doc)
        doc["sessions"] = written(JsonObject(doc), sessions)
        current = sync.push(Sessions.KEY, current?.at("rev") ?: 0, JsonObject(doc)) ?: return
    }
    throw keptRefusing()
}
