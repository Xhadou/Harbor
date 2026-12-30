package app.harbor.tv

import android.content.SharedPreferences
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject

/**
 * Addons that are on this device alone: installed while the account couldn't be written. They are used after the
 * account's own. To Stremio they go over when asked (addon-store.ts, move-to-account.ts), to Harbor by themselves
 * ([AddonDesk.settle]).
 */
object DeviceAddons {
    /** Their addresses can hold keys, so they lie with the secrets. */
    internal fun key(profile: String) = "addonsHere.$profile"

    fun list(secrets: SharedPreferences, profile: String): List<JsonObject> {
        val kept = secrets.getString(key(profile), null) ?: return emptyList()
        val all = runCatching { Json.parseToJsonElement(kept) as? JsonArray }.getOrNull().orEmpty()
        return all.mapNotNull { it as? JsonObject }.filter { AddonManager.urlOf(it) != null }
    }

    fun set(list: List<JsonObject>, secrets: SharedPreferences, profile: String) {
        if (list.isEmpty()) secrets.edit().remove(key(profile)).apply()
        else secrets.edit().putString(key(profile), JsonArray(list.map { slim(it) }).toString()).apply()
    }

    /** In the place of the one it replaces, by its id, its address or [managed]; otherwise at the end. */
    fun put(found: JsonObject, list: List<JsonObject>, managed: String? = null): List<JsonObject> {
        val id = AddonManager.idOf(found)
        val url = AddonManager.urlOf(found)
        fun same(a: JsonObject): Boolean {
            val u = AddonManager.urlOf(a)
            return AddonManager.idOf(a) == id || u == url || (managed != null && u == managed)
        }
        val at = list.indexOfFirst { same(it) }.let { if (it < 0) list.size else it }
        val out = list.filterNot { same(it) }.toMutableList()
        out.add(minOf(at, out.size), found)
        return out
    }

    /** Those the account doesn't hold. */
    fun outside(account: List<JsonObject>, here: List<JsonObject>): List<JsonObject> {
        val there = account.mapNotNull { AddonManager.urlOf(it) }.toSet()
        return here.filter { a -> AddonManager.urlOf(a)?.let { it !in there } == true }
    }

    /** The addon with what it says of itself: a picture written into the address would fill the store. */
    internal fun slim(a: JsonObject): JsonObject {
        val m = a["manifest"] as? JsonObject ?: return a
        val kept = m.filterNot { (k, v) -> (k == "logo" || k == "background") && v.addonText()?.startsWith("data:") == true }
        return JsonObject(a + ("manifest" to JsonObject(kept)))
    }

    enum class Failure { Unreachable, NotWritten, Unconfirmed }

    class Failed(val why: Failure) : Exception(why.name)

    class Moved(
        /** How many the account didn't have yet. */
        val count: Int,
        /** Names of those that neither answered nor had said what they are: they stay. */
        val skipped: List<String>,
        /** What stays on this device. */
        val left: List<JsonObject>,
    )

    /** Puts all of [here] at the end of the account's list, as each describes itself now, and reads it back. */
    suspend fun move(
        here: List<JsonObject>,
        to: AddonShelf,
        ask: suspend (String) -> JsonObject?,
        step: suspend (AddonOrder.Step) -> Unit = {},
        backUp: suspend (List<JsonObject>) -> Unit,
    ): Moved {
        step(AddonOrder.Step.Checking)
        val ready = coroutineScope {
            here.map { a ->
                async {
                    AddonManager.urlOf(a)?.let { url -> quietly { ask(url) } }
                        ?: a.takeIf { (it["manifest"] as? JsonObject)?.containsKey("resources") == true }
                }
            }.awaitAll()
        }
        val left = here.filterIndexed { i, _ -> ready[i] == null }
        val names = left.map { AddonManager.nameOf(it) }
        val account = quietly { to.read() } ?: throw Failed(Failure.Unreachable)
        var next = account
        for (a in ready.filterNotNull()) next = AddonManager.add(next, a) ?: next
        val count = next.size - account.size
        if (count <= 0) return Moved(0, names, left)
        backUp(account)
        step(AddonOrder.Step.Saving)
        quietly { to.write(account, next); true } ?: throw Failed(Failure.NotWritten)
        step(AddonOrder.Step.Verifying)
        val after = quietly { to.read() } ?: throw Failed(Failure.Unconfirmed)
        val there = after.mapNotNull { AddonManager.urlOf(it) }.toSet()
        if (!next.drop(account.size).all { a -> AddonManager.urlOf(a)?.let { it in there } == true }) throw Failed(Failure.Unconfirmed)
        return Moved(count, names, left)
    }

    private inline fun <T> quietly(block: () -> T): T? = try {
        block()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null
    }
}
