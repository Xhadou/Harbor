package app.harbor.core.tracking

import app.harbor.core.streams.array
import app.harbor.core.streams.bool
import app.harbor.core.streams.content
import app.harbor.core.streams.looseInt
import app.harbor.core.streams.obj
import app.harbor.core.titles.TrackedIds
import app.harbor.tv.Meta
import app.harbor.tv.Tracker
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject

// Where one title stands on the profile's trackers, for its page and its card's menu (TitleTracking.swift).

data class TitleStanding(
    val ids: TrackedIds,
    /**
     * The lists that can have the title, and how it stands there; without a status it isn't on it.
     * A list that couldn't be read is left out, so that nothing there is overwritten unseen.
     */
    val on: Map<Tracker, TrackedTitle> = emptyMap(),
    /** Trakt is connected and knows the film. */
    val marksOnTrakt: Boolean = false,
    /** One of them really has the show: being connected isn't enough. */
    val canDrop: Boolean = false,
) {
    companion object {
        /** Simkl has a film planned, seen or dropped. */
        fun choices(t: Tracker, isMovie: Boolean): List<TrackedStatus> = if (t == Tracker.Simkl) {
            if (isMovie) listOf(TrackedStatus.Planned, TrackedStatus.Completed, TrackedStatus.Dropped) else TrackedStatus.sections
        } else TrackedStatus.choices(t)
    }
}

/** What became of one tracker's part in dropping a show. */
data class DropOutcome(val tracker: Tracker, val result: Result) {
    enum class Result { Dropped, Unknown, Failed }
}

private fun blank(isMovie: Boolean, media: Int = 0) = TrackedTitle(Meta(type = if (isMovie) "movie" else "series"), media = media)

suspend fun TrackerLists.standing(ids: TrackedIds): TitleStanding = coroutineScope {
    val found = listOf(Tracker.Mal, Tracker.AniList, Tracker.Simkl).map { t -> t to async { entry(ids, t) } }
        .mapNotNull { (t, x) -> x.await()?.let { t to it } }.toMap()
    val trakt = connected(Tracker.Trakt)
    var drop = false
    if (!ids.isMovie) {
        drop = found.values.any { it.status != null }
        // The slowest to ask, and only where the others didn't answer the question.
        if (!drop && trakt) drop = onTrakt(ids)
    }
    TitleStanding(ids, found, marksOnTrakt = trakt && ids.isMovie && ids.trakt != null, canDrop = drop)
}

/** How one anime entry stands on the lists that count its episodes. */
suspend fun TrackerLists.counts(mal: Int?, aniList: Int?): Map<Tracker, TrackedTitle> {
    val ids = TrackedIds(mal = mal, aniList = aniList, isMovie = false, isAnime = true)
    return listOf(Tracker.Mal, Tracker.AniList).mapNotNull { t -> entry(ids, t)?.let { t to it } }.toMap()
}

/** Null where the tracker isn't connected, can't have the title or couldn't be read. */
private suspend fun TrackerLists.entry(ids: TrackedIds, t: Tracker): TrackedTitle? {
    if (!connected(t)) return null
    var x = blank(ids.isMovie)
    try {
        when (t) {
            Tracker.Mal -> {
                val n = ids.mal ?: return null
                val a = ask(t, "GET", "/anime/$n?fields=num_episodes,my_list_status").obj ?: return null
                if (a["id"].looseInt != n) return null
                x = x.copy(media = n, total = a["num_episodes"].looseInt?.takeIf { it > 0 })
                a["my_list_status"].obj?.let { s ->
                    val status = TrackedStatus.entries.firstOrNull { it.mal != null && it.mal == s["status"].content } ?: return null
                    x = x.copy(status = status, progress = s["num_episodes_watched"].looseInt ?: 0)
                }
            }
            Tracker.AniList -> {
                val n = ids.aniList ?: return null
                val body = buildJsonObject {
                    put("query", "query (\$id: Int) { Media(id: \$id, type: ANIME) { episodes mediaListEntry { id status progress private } } }")
                    putJsonObject("variables") { put("id", n) }
                }
                val m = ask(t, "POST", "", body).path("data", "Media").obj ?: return null
                x = x.copy(media = n, total = m["episodes"].looseInt)
                m["mediaListEntry"].obj?.let { e ->
                    val status = TrackedStatus.entries.firstOrNull { it.aniList == e["status"].content } ?: return null
                    x = x.copy(status = status, entry = e["id"].looseInt ?: 0, progress = e["progress"].looseInt ?: 0, isPrivate = e["private"].bool == true)
                }
            }
            Tracker.Simkl -> {
                if (ids.simkl == null) return null
                x = x.copy(status = simklItems().status(ids))
            }
            Tracker.Trakt -> return null
        }
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        return null
    }
    return x
}

private suspend fun TrackerLists.rows(path: String): List<JsonElement> = try {
    ask(Tracker.Trakt, "GET", path).array.orEmpty()
} catch (e: CancellationException) {
    throw e
} catch (e: Exception) {
    emptyList()
}

/** On its watchlist, watched in part, or dropped already. An answer that doesn't come says nothing. */
private suspend fun TrackerLists.onTrakt(ids: TrackedIds): Boolean {
    for (path in listOf("/sync/watchlist/shows", "/sync/watched/shows", "/users/hidden/dropped")) {
        val there = rows(path).any { r ->
            val theirs = r.path("show", "ids").obj
            theirs != null && (ids.imdb != null && theirs["imdb"].content == ids.imdb || ids.tmdb != null && theirs["tmdb"].looseInt == ids.tmdb)
        }
        if (there) return true
    }
    return false
}

/** Puts it on a list, or changes how it stands there. */
suspend fun TrackerLists.put(s: TitleStanding, t: Tracker, status: TrackedStatus): TrackedTitle {
    val x = s.on[t] ?: throw Unreachable()
    if (t != Tracker.Simkl) return set(x, t, status = status)
    val ids = s.ids.simkl ?: throw Unreachable()
    val word = status.simkl ?: throw Unreachable()
    val bucket = if (s.ids.isMovie) "movies" else "shows"
    val kinds = listOf("movies", "shows", "anime")
    val answer = ask(t, "POST", "/sync/add-to-list", buildJsonObject {
        put("to", word)
        put(bucket, JsonArray(listOf(buildJsonObject { put("to", word); put("ids", ids) })))
    })
    val added = kinds.firstNotNullOfOrNull { answer.path("added", it).array?.firstOrNull().path("to").content }
    if (added == null && kinds.any { answer.path("not_found", it).array?.isNotEmpty() == true }) throw Unreachable()
    return x.copy(status = TrackedStatus.entries.firstOrNull { it.simkl != null && it.simkl == added } ?: status)
}

/** Off the list; on Simkl that forgets what was watched of it too. */
suspend fun TrackerLists.takeOff(s: TitleStanding, t: Tracker) {
    val x = s.on[t] ?: return
    if (t != Tracker.Simkl) return remove(x, t)
    val ids = s.ids.simkl ?: return
    ask(t, "POST", "/sync/history/remove", buildJsonObject {
        put(if (s.ids.isMovie) "movies" else "shows", JsonArray(listOf(buildJsonObject { put("ids", ids) })))
    })
}

/** "Mark watched on Trakt", for a film. */
suspend fun TrackerLists.watchedOnTrakt(ids: TrackedIds) {
    val there = ids.trakt ?: return
    ask(Tracker.Trakt, "POST", "/sync/history", buildJsonObject { put("movies", JsonArray(listOf(buildJsonObject { put("ids", there) }))) })
}

/**
 * Marks the show Dropped wherever the profile is connected, one after another; what one
 * refuses doesn't undo the others.
 */
suspend fun TrackerLists.drop(s: TitleStanding): List<DropOutcome> {
    val out = ArrayList<DropOutcome>()
    for (t in listOf(Tracker.AniList, Tracker.Mal, Tracker.Simkl, Tracker.Trakt).filter { connected(it) }) {
        val result = when (t) {
            Tracker.AniList, Tracker.Mal -> {
                if (!s.ids.isAnime) continue
                val n = if (t == Tracker.Mal) s.ids.mal else s.ids.aniList
                if (n == null) DropOutcome.Result.Unknown else dropped(s, t, n)
            }
            Tracker.Simkl -> if (s.ids.simkl == null) DropOutcome.Result.Unknown else dropped(s, t, 0)
            Tracker.Trakt -> traktDrop(s.ids)
        }
        out += DropOutcome(t, result)
    }
    return out
}

private suspend fun TrackerLists.traktDrop(ids: TrackedIds): DropOutcome.Result {
    val show = ids.trakt ?: return DropOutcome.Result.Unknown
    return try {
        val answer = ask(Tracker.Trakt, "POST", "/users/hidden/dropped", buildJsonObject { put("shows", JsonArray(listOf(buildJsonObject { put("ids", show) }))) })
        val took = answer.path("added", "shows").looseInt != null && answer.path("not_found", "shows").array.orEmpty().isEmpty()
        if (took) DropOutcome.Result.Dropped else DropOutcome.Result.Failed
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        DropOutcome.Result.Failed
    }
}

/** A list that couldn't be read before is asked to change all the same: here that is the wish. */
private suspend fun TrackerLists.dropped(s: TitleStanding, t: Tracker, media: Int): DropOutcome.Result {
    val with = if (s.on[t] != null) s else s.copy(on = s.on + (t to blank(false, media)))
    return try {
        if (put(with, t, TrackedStatus.Dropped).status == TrackedStatus.Dropped) DropOutcome.Result.Dropped else DropOutcome.Result.Failed
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        DropOutcome.Result.Failed
    }
}
