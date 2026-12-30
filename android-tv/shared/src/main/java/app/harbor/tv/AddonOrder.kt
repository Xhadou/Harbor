package app.harbor.tv

import android.content.SharedPreferences
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.put
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/**
 * The order of a profile's addons, changed as one step, and the last five orders kept in case
 * (addons-store/reorder.ts).
 */
object AddonOrder {
    /** [at] is in milliseconds. */
    class Backup(val at: Long, val urls: List<String>, val names: List<String>) {
        val id: Long get() = at
    }

    enum class Step { Checking, Saving, Verifying }

    enum class Failure {
        /** The new list is not the old one in another order: nothing was written. */
        NotTheSame,
        Unreachable,
        /** Changed on another device meanwhile: nothing was written. */
        Changed,
        NotWritten,
        Unconfirmed,
        OtherOrder,
    }

    class Failed(val why: Failure) : Exception(why.name)

    fun <T> move(list: List<T>, from: Int, to: Int): List<T> {
        val target = maxOf(0, minOf(list.size - 1, to))
        if (from !in list.indices || from == target) return list
        return list.toMutableList().also { it.add(target, it.removeAt(from)) }
    }

    /** The same addons, each as often and unchanged. */
    fun sameItems(a: List<JsonObject>, b: List<JsonObject>): Boolean {
        if (a.size != b.size) return false
        val left = a.toMutableList()
        return b.all { left.remove(it) }
    }

    /** [items] in the order of [urls]; those it doesn't name keep theirs at the end. */
    fun apply(items: List<JsonObject>, urls: List<String>): List<JsonObject> {
        val left = items.toMutableList()
        val out = ArrayList<JsonObject>()
        for (url in urls) {
            val i = left.indexOfFirst { AddonManager.urlOf(it) == url }
            if (i >= 0) out.add(left.removeAt(i))
        }
        return out + left
    }

    /** Writes [next] in the place of [baseline]: only when the shelf still holds that, and read back after. */
    suspend fun save(
        shelf: AddonShelf,
        baseline: List<JsonObject>,
        next: List<JsonObject>,
        step: suspend (Step) -> Unit = {},
        backUp: suspend () -> Unit,
    ) {
        step(Step.Checking)
        if (baseline.isEmpty() || !sameItems(baseline, next)) throw Failed(Failure.NotTheSame)
        val fresh = quietly { shelf.read() } ?: throw Failed(Failure.Unreachable)
        if (!sameItems(baseline, fresh)) throw Failed(Failure.Changed)
        backUp()
        step(Step.Saving)
        quietly { shelf.write(fresh, next); true } ?: throw Failed(Failure.NotWritten)
        step(Step.Verifying)
        val after = quietly { shelf.read() } ?: throw Failed(Failure.Unconfirmed)
        if (after.map { AddonManager.urlOf(it) } != next.map { AddonManager.urlOf(it) }) throw Failed(Failure.OtherOrder)
    }

    private inline fun <T> quietly(block: () -> T): T? = try {
        block()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null
    }

    internal fun key(profile: String) = "addonOrderBackups.$profile"

    /** Kept with the keys: an addon's address can hold one. */
    fun backups(secrets: SharedPreferences, profile: String): List<Backup> {
        val kept = secrets.getString(key(profile), null) ?: return emptyList()
        val all = runCatching { Json.parseToJsonElement(kept) as? JsonArray }.getOrNull().orEmpty()
        return all.mapNotNull { e ->
            val b = e as? JsonObject ?: return@mapNotNull null
            val at = (b["at"] as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull ?: return@mapNotNull null
            Backup(at.toLong(), b.addonStrings("urls") ?: return@mapNotNull null, b.addonStrings("names") ?: return@mapNotNull null)
        }
    }

    /** [now] is in milliseconds. */
    fun backUp(items: List<JsonObject>, secrets: SharedPreferences, profile: String, now: Long) {
        if (items.isEmpty()) return
        val new = Backup(now, items.mapNotNull { AddonManager.urlOf(it) }, items.map { AddonManager.nameOf(it) })
        val all = (listOf(new) + backups(secrets, profile)).take(5)
        val json = JsonArray(all.map { b ->
            buildJsonObject {
                put("at", b.at)
                put("urls", strings(b.urls))
                put("names", strings(b.names))
            }
        })
        secrets.edit().putString(key(profile), json.toString()).apply()
    }

    private fun strings(list: List<String>): JsonElement = JsonArray(list.map { JsonPrimitive(it) })
}

/** Addons switched off on this device: they stay in the account, and nothing is asked of them here. */
object AddonSwitches {
    internal fun key(profile: String) = "addonsOff.$profile"

    fun off(secrets: SharedPreferences, profile: String): Set<String> {
        val kept = secrets.getString(key(profile), null) ?: return emptySet()
        val all = runCatching { Json.parseToJsonElement(kept) as? JsonArray }.getOrNull().orEmpty()
        return all.mapNotNull { e -> (e as? JsonPrimitive)?.takeIf { it.isString }?.content }.toSet()
    }

    fun set(url: String, on: Boolean, secrets: SharedPreferences, profile: String) {
        val all = off(secrets, profile).toMutableSet()
        if (on) all.remove(url) else all.add(url)
        if (all.isEmpty()) secrets.edit().remove(key(profile)).apply()
        else secrets.edit().putString(key(profile), JsonArray(all.sorted().map { JsonPrimitive(it) }).toString()).apply()
    }
}

/** What a link to an addon would do to a profile's list (install-modal.tsx). */
object AddonInstall {
    sealed interface Match {
        data object New : Match

        /** The same addon with other options, at this address now. */
        class Update(val url: String) : Match {
            override fun equals(other: Any?) = other is Update && other.url == url
            override fun hashCode() = url.hashCode()
        }

        /** Another addon from the same address: most likely the same, set up again. */
        class Replace(val url: String, val name: String) : Match {
            override fun equals(other: Any?) = other is Replace && other.url == url && other.name == name
            override fun hashCode() = 31 * url.hashCode() + name.hashCode()
        }

        /** Exactly this is there already. */
        data object There : Match
    }

    /** Host and path without the manifest or the options' page: two addons of one host stay two. */
    internal fun place(url: String): String? {
        val u = url.toHttpUrlOrNull() ?: return null
        var path = u.encodedPath
        for (end in listOf("/manifest.json", "/configure")) {
            if (path.endsWith(end, ignoreCase = true)) path = path.dropLast(end.length)
        }
        path = path.trimEnd('/')
        val port = if (u.port != HttpUrl.defaultPort(u.scheme)) ":${u.port}" else ""
        return u.host + port + path
    }

    /** [managed]: the address whose options are being set. */
    fun match(found: JsonObject, list: List<JsonObject>, managed: String? = null): Match {
        val url = AddonManager.urlOf(found) ?: return Match.New
        val id = AddonManager.idOf(found) ?: return Match.New
        if (list.any { AddonManager.urlOf(it) == url }) return Match.There
        if (managed != null) {
            val old = list.firstOrNull { AddonManager.urlOf(it) == managed }
            if (old != null) return if (AddonManager.idOf(old) == id) Match.Update(managed) else Match.Replace(managed, AddonManager.nameOf(old))
        }
        // One addon can be there twice with different options; then neither gives way unasked.
        val same = list.filter { AddonManager.idOf(it) == id }
        if (same.size == 1) AddonManager.urlOf(same[0])?.let { return Match.Update(it) }
        val p = place(url)
        if (same.isEmpty() && p != null) {
            val old = list.firstOrNull { a -> AddonManager.urlOf(a)?.let { place(it) } == p }
            val u = old?.let { AddonManager.urlOf(it) }
            if (old != null && u != null) return Match.Replace(u, AddonManager.nameOf(old))
        }
        return Match.New
    }

    fun apply(found: JsonObject, match: Match, list: List<JsonObject>): List<JsonObject>? = when (match) {
        Match.New -> AddonManager.add(list, found)
        is Match.Update -> AddonManager.replace(list, match.url, found)
        is Match.Replace -> AddonManager.replace(list, match.url, found)
        Match.There -> null
    }
}
