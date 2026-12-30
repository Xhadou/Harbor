package app.harbor.core.tracking

import android.content.SharedPreferences
import app.harbor.tv.AnimeLists
import app.harbor.tv.AnimeTarget
import app.harbor.tv.Parser
import app.harbor.tv.ScrobbleTarget
import app.harbor.tv.Tracker
import app.harbor.tv.Trackers
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * What a tracker couldn't be told because its token was refused, most often spent by another device, or
 * because nobody answered (ScrobblesWaiting and AnimeListKeeper on the Mac). It waits over a restart, for
 * the same account's next sign-in, and never goes to another's. A waiting episode never moves a list back.
 */
class Waiting(
    private val calls: TrackerCalls,
    private val anime: suspend (profile: String, t: Tracker, target: AnimeTarget, ready: Boolean, countRewatches: Boolean) -> Unit,
    private val store: SharedPreferences,
    private val now: () -> Long = System::currentTimeMillis,
) {
    constructor(calls: TrackerCalls, lists: AnimeLists, store: SharedPreferences) : this(calls, lists::push, store)

    private val trackers: Trackers get() = calls.trackers

    /** Either what was watched, or an anime's episode for a list. */
    @Serializable
    private data class Item(
        val profile: String, val tracker: Tracker, val owner: String, val name: String? = null,
        val target: ScrobbleTarget? = null, val anime: AnimeTarget? = null, val t: Long = 0,
    ) {
        fun same(o: Item) = profile == o.profile && tracker == o.tracker && target == o.target && anime == o.anime
    }

    /** Who was last seen signed in, and when that sign-in was made. */
    @Serializable
    private data class Seen(val at: Long, val name: String? = null)

    private enum class Standing { Stands, Lost, Gone }

    /** The owner and account name that what is watched now belongs to; null where nobody is signed in. */
    private fun account(profile: String, t: Tracker): Pair<String, String?>? {
        val owner = trackers.serving(profile, t)
        val key = "seen.$owner.${t.name}"
        val s = trackers.session(profile, t)
        val entry = trackers.entries(owner)[t.key]
        if (s != null) {
            store.edit().putString(key, Parser.encodeToString(Seen(entry?.t ?: 0, s.username))).apply()
            return owner to s.username
        }
        // Refused: cleared with its old time kept. A sign-out, here or elsewhere, has a time of its own.
        val seen = store.getString(key, null)?.let { runCatching { Parser.decodeFromString<Seen>(it) }.getOrNull() } ?: return null
        return if (entry != null && entry.v == null && entry.t == seen.at) owner to seen.name else null
    }

    private fun standing(w: Item): Standing {
        val (owner, name) = account(w.profile, w.tracker) ?: return Standing.Gone
        return when {
            owner != w.owner -> Standing.Gone
            trackers.session(w.profile, w.tracker) == null -> Standing.Lost
            name == w.name -> Standing.Stands
            else -> Standing.Gone
        }
    }

    private fun all(): List<Item> =
        store.getString(KEY, null)?.let { runCatching { Parser.decodeFromString<List<Item>>(it) }.getOrNull() }.orEmpty()

    @Synchronized private fun write(change: (List<Item>) -> List<Item>) {
        store.edit().putString(KEY, Parser.encodeToString(change(all()).takeLast(MOST))).apply()
    }

    private fun note(w: Item) = write { old -> old.filterNot { it.same(w) } + w }
    private fun settle(w: Item) = write { old -> old.filterNot { it.same(w) } }

    /** Call as a profile is opened: notes who is signed in, so that a later refusal is told from a sign-out. */
    fun seen(profile: String) = Tracker.entries.forEach { account(profile, it) }

    /** A sign-out by hand: nothing of it waits on. */
    fun clear(profile: String, t: Tracker) = write { old -> old.filterNot { it.profile == profile && it.tracker == t } }

    /** Somebody is signed in there, or was until the sign-in was refused: what is told is sent or waits. */
    fun listens(profile: String, t: Tracker): Boolean = account(profile, t) != null

    fun any(profile: String): Boolean = all().any { it.profile == profile }

    /** Tells Trakt or Simkl how a playback goes. A stop from 70 percent is a watch, kept until the tracker has it. */
    suspend fun scrobble(profile: String, t: Tracker, action: String, target: ScrobbleTarget, progress: Double) {
        val body = target.body(t) ?: return
        val (owner, name) = account(profile, t) ?: return
        val p = Math.round(progress.coerceIn(0.0, 100.0) * 100) / 100.0
        val item = Item(profile, t, owner, name, target, t = now())
        val stops = action == "stop" && p >= FROM
        if (stops) note(item)
        if (trackers.session(profile, t) == null) return
        if (tell(profile, t, "/scrobble/$action", playing(body, p)) && stops) settle(item)
    }

    /**
     * Adds films and episodes ticked by hand to the profile's Trakt and Simkl history; a tick taken back
     * leaves that alone. They wait only where the token was refused.
     */
    suspend fun addWatched(profile: String, all: List<ScrobbleTarget>) {
        for (t in listOf(Tracker.Trakt, Tracker.Simkl)) {
            val body = ScrobbleTarget.history(all, t, now().takeIf { t == Tracker.Simkl }) ?: continue
            val (owner, name) = account(profile, t) ?: continue
            if (trackers.session(profile, t) != null && (tell(profile, t, "/sync/history", body) || trackers.session(profile, t) != null)) continue
            if (account(profile, t) == null) continue
            val items = all.map { Item(profile, t, owner, name, it, t = now()) }
            write { old -> old.filterNot { o -> items.any(o::same) } + items }
        }
    }

    private fun playing(body: JsonObject, progress: Double) = JsonObject(body + ("progress" to JsonPrimitive(progress)))

    /** True when there is nothing more to do: it has it, or it doesn't know the title. */
    private suspend fun tell(profile: String, t: Tracker, path: String, body: JsonObject): Boolean {
        val status = try {
            calls.reply(profile, t, "POST", path, body).status
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            return false
        }
        // 409: already recorded, which is what was wanted.
        return status in 200..299 || status in listOf(400, 404, 409, 412, 422)
    }

    /** An anime's episode as it plays. One that ends while the token is refused waits. */
    suspend fun watched(profile: String, t: Tracker, target: AnimeTarget, ready: Boolean, countRewatches: Boolean) {
        val (owner, name) = account(profile, t) ?: return
        if (trackers.session(profile, t) != null) anime(profile, t, target, ready, countRewatches)
        // Refused before or during the call.
        if (ready && trackers.session(profile, t) == null && account(profile, t) != null) {
            note(Item(profile, t, owner, name, anime = target, t = now()))
        }
    }

    private val sending = Mutex()

    /** Sends what waits for the profile; one round at a time, so episodes go in their order. */
    suspend fun send(profile: String): Unit = sending.withLock {
        for (w in all().filter { it.profile == profile }) {
            when (standing(w)) {
                Standing.Gone -> { settle(w); continue }
                Standing.Lost -> continue
                Standing.Stands -> Unit
            }
            val target = w.target
            if (w.anime != null) {
                // By now the show may have been finished elsewhere: that is no rewatch of it.
                anime(profile, w.tracker, w.anime, true, false)
                if (trackers.session(profile, w.tracker) != null) settle(w)
                continue
            }
            // Trakt knows a stop it already has; Simkl's history takes one twice without counting it again.
            val told = when {
                target == null -> true
                w.tracker == Tracker.Trakt -> target.body(w.tracker)?.let { tell(profile, w.tracker, "/scrobble/stop", playing(it, 100.0)) } ?: true
                else -> ScrobbleTarget.history(listOf(target), w.tracker, w.t)?.let { tell(profile, w.tracker, "/sync/history", it) } ?: true
            }
            if (told) settle(w)
            else break
        }
    }

    private companion object {
        const val KEY = "scrobblesWaiting.v1"
        const val MOST = 500
        const val FROM = 70.0
    }
}
