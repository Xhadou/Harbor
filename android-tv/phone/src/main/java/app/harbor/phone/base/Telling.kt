package app.harbor.phone.base

import android.content.SharedPreferences
import androidx.compose.runtime.snapshotFlow
import app.harbor.core.titles.SeasonEpisode
import app.harbor.core.titles.TrackedIds
import app.harbor.core.titles.aired
import app.harbor.core.tracking.AnimeEntries
import app.harbor.core.tracking.Send
import app.harbor.core.tracking.TrackerCalls
import app.harbor.core.tracking.TrackerLists
import app.harbor.core.tracking.Waiting
import app.harbor.core.tracking.overNetwork
import app.harbor.phone.BuildConfig
import app.harbor.tv.AnimeTarget
import app.harbor.tv.AppModel
import app.harbor.tv.Meta
import app.harbor.tv.ScrobbleTarget
import app.harbor.tv.Tracker
import app.harbor.tv.seasonEpisode
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.DelicateCoroutinesApi
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.GlobalScope
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull

/**
 * What is watched on this phone, told to the profile's Trakt, Simkl, MyAnimeList and AniList. What a refused
 * sign-in kept from them waits, over a restart too, and goes out when that account is signed in again. One for
 * the app: a playback's end is told though the profile was left. (PublicMetaDB has [AppModel.placeKeeper].)
 */
class Telling(
    private val app: AppModel, kept: SharedPreferences, send: Send = overNetwork,
    @OptIn(DelicateCoroutinesApi::class) private val life: CoroutineScope = GlobalScope,
) {
    val calls = TrackerCalls(app.trackers, BuildConfig.VERSION_NAME, send)
    val waiting = Waiting(calls, app.animeLists, kept)
    private val lines = Tracker.entries.associateWith { Mutex() }

    init { app.tellMarks = waiting::addWatched }

    /** One after another for each tracker, in the order they were said. */
    private fun tell(t: Tracker, what: suspend () -> Unit) {
        life.launch(start = CoroutineStart.UNDISPATCHED) { lines.getValue(t).withLock { withContext(Dispatchers.Default) { what() } } }
    }

    /** What waits for the profile goes out as it comes in, after a sign-in, and when the network is back. */
    fun follow(profile: String, scope: CoroutineScope) = scope.launch {
        snapshotFlow { Reach.returns to Tracker.entries.map { app.trackers.session(profile, it)?.access } }.collect {
            withContext(Dispatchers.Default) {
                waiting.seen(profile)
                if (waiting.any(profile)) waiting.send(profile)
            }
        }
    }

    /** What waits for these profiles, asked for by hand; true when nothing of it is left. */
    suspend fun send(profiles: List<String>): Boolean = withContext(Dispatchers.Default) { profiles.filter(waiting::any).onEach { waiting.send(it) }.none(waiting::any) }

    private val entries = AnimeEntries(send)
    private val looking = Mutex()

    /** The anime lists `who` keeps at what is watched, and whether each counts what is watched again. */
    private fun kept(who: String): Map<Tracker, Boolean> {
        val s = app.settingsOf(who)
        fun on(k: String) = (s?.get(k) as? JsonPrimitive)?.booleanOrNull ?: true
        return listOf(Tracker.Mal, Tracker.AniList).filter { on("${it.name.lowercase()}AutoSync") }.associateWith { on("${it.name.lowercase()}CountRewatches") }
    }

    /** Episodes ticked by hand move the lists to the furthest one of each entry. A film doesn't, nor a tick taken back. */
    fun ticked(who: String, title: Meta, episodes: List<Pair<Int, Int>>, on: Boolean) {
        if (!on || episodes.isEmpty()) return
        val lists = kept(who).filterKeys { waiting.listens(who, it) }.ifEmpty { return }
        life.launch(Dispatchers.Default) {
            val found = looking.withLock { entries.ticked(title, episodes) }
            for ((t, rewatches) in lists) tell(t) { for (at in found) waiting.watched(who, t, at.target, true, rewatches) }
        }
    }

    /** Trakt's watchlist and Simkl's plan to watch go along with the profile's own. */
    fun saved(lists: TrackerLists, on: Boolean, ids: suspend () -> TrackedIds) {
        val there = listOf(Tracker.Trakt, Tracker.Simkl).filter(lists::connected).ifEmpty { return }
        val known = life.async(Dispatchers.Default, CoroutineStart.LAZY) { ids() }
        for (t in there) tell(t) { lists.save(known.await(), t, on) }
    }

    /** For one playback, as it begins: the profile that is on then, and what its settings say then. Null while nobody is on. */
    fun playback(title: Meta, videoId: String): Playback? {
        val who = app.active?.syncId ?: return null
        return Playback(who, ScrobbleTarget.named(title.type, title.id, videoId, title.imdb_id, aired(title, videoId)), title, videoId)
    }

    /** Where the show's IMDb page has the episode, as far as its addon says. */
    private fun aired(title: Meta, videoId: String): SeasonEpisode? = if (title.type == "movie") null else title.videos.firstOrNull { it.id == videoId }?.aired

    inner class Playback internal constructor(private val who: String, private val target: ScrobbleTarget?, private val title: Meta, private val videoId: String) {
        private val scrobbled = listOf(Tracker.Trakt, Tracker.Simkl).filter { it != Tracker.Simkl || app.settingOn("simklScrobbleEnabled", true) }
        private val lists = listOf(Tracker.Mal, Tracker.AniList).filter { app.settingOn("${it.name.lowercase()}AutoSync", true) }
            .associateWith { app.settingOn("${it.name.lowercase()}CountRewatches", true) }

        /** What a `Scrobbler` says: "start", "pause" or "stop", at so many percent. */
        fun scrobble(action: String, progress: Double) {
            val target = target ?: return
            for (t in scrobbled) tell(t) { waiting.scrobble(who, t, action, target, progress) }
        }

        /** What an `AnimeWatch` says: an episode being watched, or `ready` to count as watched. */
        fun anime(ready: Boolean) {
            for ((t, rewatches) in lists) if (waiting.listens(who, t)) tell(t) { waiting.watched(who, t, entry() ?: return@tell, ready, rewatches) }
        }

        /** Asked for again where it couldn't be had; what was found is kept there. */
        private suspend fun entry(): AnimeTarget? = AnimeTarget.of(videoId) ?: looking.withLock {
            val film = title.type == "movie"
            val listed = if (film) null else seasonEpisode(title.id, videoId)?.let { (s, e) -> SeasonEpisode(s, e) }
            entries.at(listOfNotNull(title.id, title.imdb_id).distinct(), videoId, listed, film, aired(title, videoId))?.target
        }
    }
}
