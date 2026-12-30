package app.harbor.tv

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put

/*
 * The edits the TV makes to a profile's sealed sections, and the read of its private Continue
 * Watching, kept apart from the vault's sealing and sending so they can be checked on their own.
 * The stores are the Mac's keyed stores (keyed-merge.ts): `{ items: { key: { t, v } }, gone }`.
 */

private const val DAY_MS = 24L * 60 * 60 * 1000

/** How long a removal record is kept (GONE_KEEP_MS in keyed-merge.ts). */
internal const val GONE_KEEP_MS = 90 * DAY_MS

/** However recent, no more removal records than this stay or travel (GONE_MAX in keyed-merge.ts). */
internal const val GONE_MAX = 5000

private fun JsonElement?.millis(): Long? = (this as? JsonPrimitive)?.let { it.longOrNull ?: it.doubleOrNull?.toLong() }

/** `new` in the place of `old`, whose fields this app doesn't write stay as they are; `known` go with the old one. */
internal fun over(old: JsonElement?, new: JsonElement, known: Set<String> = emptySet()): JsonElement =
    if (old is JsonObject && new is JsonObject) JsonObject(old - known + new) else new

/**
 * One keyed store with `key` written at `t`, or removed at `t` when `value` is null. A set's
 * entries carry only their time (keyed-merge.ts trackStore). What a newer Harbor put in the store, the
 * entry or its value stays, but for the fields named in `known`, which are this value's to give or leave out.
 */
internal fun keyedWith(store: JsonElement?, key: String, t: Long, value: JsonElement?, set: Boolean = false, known: Set<String> = emptySet()): JsonObject {
    val o = store as? JsonObject
    val items = ((o?.get("items") as? JsonObject) ?: JsonObject(emptyMap())).toMutableMap()
    val gone = ((o?.get("gone") as? JsonObject) ?: JsonObject(emptyMap())).toMutableMap()
    if (value == null) {
        items.remove(key)
        gone[key] = JsonPrimitive(t)
    } else {
        val old = items[key] as? JsonObject
        items[key] = over(old, buildJsonObject { put("t", t); if (!set) put("v", over(old?.get("v"), value, known)) })
        gone.remove(key)
    }
    return JsonObject(o.orEmpty() + mapOf("items" to JsonObject(items), "gone" to JsonObject(gone)))
}

/** When `key` was last written or removed in a keyed store; null where it never was. */
internal fun keyedSince(store: JsonElement?, key: String): Long? {
    val o = store as? JsonObject
    return listOfNotNull(((o?.get("items") as? JsonObject)?.get(key) as? JsonObject)?.get("t").millis(), (o?.get("gone") as? JsonObject)?.get(key).millis()).maxOrNull()
}

/**
 * The payload with every store's removal records aged as the Mac ages them (pruneGone in
 * keyed-merge.ts): none older than 90 days at `now`, and the newest 5000 at most. Records
 * that are not a time are dropped, as the Mac's normalisation does. Fields that are not
 * keyed stores are left alone.
 */
internal fun pruneRemovals(payload: JsonObject, now: Long): JsonObject = JsonObject(payload.mapValues { (_, v) ->
    val store = v as? JsonObject ?: return@mapValues v
    val gone = store["gone"] as? JsonObject ?: return@mapValues v
    val fresh = gone.entries.mapNotNull { (k, e) -> e.millis()?.takeIf { it >= now - GONE_KEEP_MS }?.let { k to e } }
    val kept = if (fresh.size > GONE_MAX) fresh.sortedByDescending { it.second.millis() }.take(GONE_MAX) else fresh
    if (kept.size == gone.size) v else JsonObject(store + ("gone" to JsonObject(kept.toMap())))
})

/**
 * What a sealed write sends: the payload with its removal records aged, then, if it still does
 * not fit `budget` by `sizeOf`, trimmed. Aging comes first so records that were due to go never
 * cost an entry. Null when even the trimmed payload does not fit.
 */
internal fun fitForSend(payload: JsonObject, now: Long, budget: Int, sizeOf: (JsonObject) -> Int): Trimmed? =
    trimToBudget(pruneRemovals(payload, now), budget, sizeOf)

/** What a LocalCwEntry says of one playback (local-cw.ts), beside what it says of the title. */
private val PLAYBACK = setOf("source", "external", "season", "episode", "videoId", "positionMs", "durationMs", "t", "serverWatchedAt")

/** One playback into the profile's Continue Watching and resume point; a finished film leaves both. */
internal fun editWatching(next: MutableMap<String, JsonElement>, id: String, cw: JsonObject, resumeKey: String, resume: JsonObject, finishedMovie: Boolean, t: Long) {
    next["cw"] = keyedWith(next["cw"], id, t, if (finishedMovie) null else cw, known = PLAYBACK)
    next["resume"] = keyedWith(next["resume"], resumeKey, t, if (finishedMovie) null else resume)
}

/** A finished episode (`season`/`episode`) or film ticked watched; an earlier "unwatched" for it is taken back. */
internal fun editWatched(next: MutableMap<String, JsonElement>, id: String, season: Int?, episode: Int?, t: Long) {
    if (season != null && episode != null) {
        val key = "$id|$season|$episode"
        next["episodes"] = keyedWith(next["episodes"], key, t, JsonObject(emptyMap()), set = true)
        next["unwatched"] = keyedWith(next["unwatched"], key, t, null)
        next["unwatchedAt"] = keyedWith(next["unwatchedAt"], key, t, null)
    } else {
        next["movies"] = keyedWith(next["movies"], id, t, JsonObject(emptyMap()), set = true)
    }
}

/**
 * A watched mark taken back: an episode leaves the watched set and joins the unwatched one,
 * with its time, which wins over Stremio's own tick; a film leaves both of its sets.
 */
internal fun editUnwatched(next: MutableMap<String, JsonElement>, id: String, season: Int?, episode: Int?, t: Long) {
    if (season != null && episode != null) {
        val key = "$id|$season|$episode"
        next["episodes"] = keyedWith(next["episodes"], key, t, null)
        next["watchedAt"] = keyedWith(next["watchedAt"], key, t, null)
        next["unwatched"] = keyedWith(next["unwatched"], key, t, JsonObject(emptyMap()), set = true)
        next["unwatchedAt"] = keyedWith(next["unwatchedAt"], key, t, JsonPrimitive(t))
    } else {
        next["movies"] = keyedWith(next["movies"], id, t, null)
        next["flags"] = keyedWith(next["flags"], id, t, null)
    }
}

/** A dismissal at `t` for each id: it hides every entry not newer than it. */
internal fun editDismissed(next: MutableMap<String, JsonElement>, ids: Collection<String>, videoId: String?, t: Long) {
    var store = next["dismissed"]
    for (id in ids) store = keyedWith(store, id, t, buildJsonObject { put("t", t); videoId?.let { put("v", it) } }, known = setOf("v"))
    next["dismissed"] = store ?: JsonObject(emptyMap())
}

/**
 * A title taken out of the history: its card, and its place in the film or in every episode. One that another
 * device wrote since stays. False where there was nothing of it.
 */
internal fun editCleared(next: MutableMap<String, JsonElement>, ids: Collection<String>, t: Long): Boolean {
    var some = false
    fun clear(store: String, key: String) {
        if ((keyedSince(next[store], key) ?: 0) > t) return
        next[store] = keyedWith(next[store], key, t, null)
        some = true
    }
    for (id in ids) {
        if (id in storeItems(JsonObject(next), "cw")) clear("cw", id)
        for (key in storeItems(JsonObject(next), "resume").keys) if (key == id || key.startsWith("$id|")) clear("resume", key)
    }
    return some
}

/** Titles put in or out of the profile's share of a shared library: one `{ on, t }` per id. */
internal fun editOwnership(next: MutableMap<String, JsonElement>, ids: Collection<String>, on: Boolean, t: Long) {
    var owners = next["owners"]
    for (id in ids) owners = keyedWith(owners, id, t, buildJsonObject { put("on", on); put("t", t) })
    next["owners"] = owners ?: JsonObject(emptyMap())
}

/** One addon of a profile without a Stremio login, as its sealed library lists it. */
data class AddonEntry(val url: String, val id: String, val name: String, val order: Int)

/** The addons of a profile without a Stremio login, in order. */
internal fun addonsOf(payload: JsonElement?): List<AddonEntry> = storeItems(payload, "addons").mapNotNull { (url, e) ->
    val v = e["v"] as? JsonObject ?: return@mapNotNull null
    AddonEntry(url, v["id"].text() ?: return@mapNotNull null, v["name"].text() ?: "Addon", v["order"].millis()?.toInt() ?: Int.MAX_VALUE)
}.sortedBy { it.order }

/**
 * The addon list changed from `before` to `after`: what left is a removal, and only entries
 * that differ are written, so an addon another device added meanwhile stays.
 */
internal fun editAddons(next: MutableMap<String, JsonElement>, before: List<AddonEntry>, after: List<AddonEntry>, t: Long) {
    var store = next["addons"]
    val kept = after.map { it.url }.toSet()
    for (a in before) if (a.url !in kept) store = keyedWith(store, a.url, t, null)
    val had = addonsOf(JsonObject(next)).associateBy { it.url }
    for (a in after) if (had[a.url] != a) store = keyedWith(store, a.url, t, buildJsonObject {
        put("transportUrl", a.url); put("id", a.id); put("name", a.name); put("order", a.order)
    })
    if (store != null) next["addons"] = store
}

/** A title on the watchlist Harbor keeps, and every id it is known by there. */
internal class KeptTitle(val item: LibItem, val forms: List<String>)

/** The watchlist of a profile without a Stremio login; the IMDb id is used where there is one. */
internal fun titlesOf(payload: JsonElement?): List<KeptTitle> = storeItems(payload, "titles").mapNotNull { (key, e) ->
    val v = e["v"] as? JsonObject ?: return@mapNotNull null
    val id = v["imdbId"].text()?.takeIf { it.startsWith("tt") } ?: v["id"].text() ?: key
    val item = LibItem(
        _id = id, name = v["name"].text().orEmpty(), type = if (v["type"].text() == "movie") "movie" else "series", poster = v["poster"].text(),
        _mtime = java.time.Instant.ofEpochMilli(v["addedAt"].millis() ?: e["t"].millis() ?: 0L).toString(),
    )
    KeptTitle(item, listOf(id, key).distinct())
}.distinctBy { it.item._id }

/** Takes off what is now in the profile's Stremio account: titles by any of their ids, addons by address. */
internal fun editCarried(next: MutableMap<String, JsonElement>, titles: Collection<String>, addons: Collection<String>, t: Long) {
    val listed = storeItems(JsonObject(next), "titles").keys
    for (key in titles) if (key in listed) next["titles"] = keyedWith(next["titles"], key, t, null)
    for (url in addons) next["addons"] = keyedWith(next["addons"], url, t, null)
}

/** Puts a title on that watchlist, or takes it off under every id it is known by (`forms`). */
internal fun editTitle(next: MutableMap<String, JsonElement>, m: Meta, forms: Collection<String>, on: Boolean, t: Long) {
    val under = storeItems(JsonObject(next), "titles").filter { (key, e) -> key in forms || (e["v"] as? JsonObject)?.get("imdbId").text() in forms }.keys
    var store = next["titles"]
    if (on) {
        if (under.isNotEmpty()) return
        store = keyedWith(store, m.id, t, buildJsonObject {
            put("id", m.id); put("type", if (m.type == "movie") "movie" else "series"); put("name", m.name)
            m.poster?.let { put("poster", it) }
            m.imdb_id?.takeIf { it.startsWith("tt") }?.let { put("imdbId", it) }
            put("addedAt", t)
        })
    } else for (key in under + forms) store = keyedWith(store, key, t, null)
    if (store != null) next["titles"] = store
}

private fun JsonElement?.text(): String? = (this as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotBlank() }

/** The entries of one store of a sealed payload, by key. */
internal fun storeItems(payload: JsonElement?, store: String): Map<String, JsonObject> =
    ((payload as? JsonObject)?.get(store) as? JsonObject)?.get("items")?.let { it as? JsonObject }
        ?.mapNotNull { (k, v) -> (v as? JsonObject)?.let { k to it } }?.toMap().orEmpty()

/** A LocalCwEntry (local-cw.ts) as a library item: where the profile last was in a title, finished or not. */
private fun placeOf(key: String, e: JsonObject): Pair<Long, LibItem>? {
    val v = e["v"] as? JsonObject ?: return null
    val id = v["id"]?.jsonPrimitive?.contentOrNull ?: key
    val t = v["t"].millis() ?: e["t"].millis() ?: 0L
    val pos = v["positionMs"].millis()?.takeIf { it > 0 } ?: return null
    return t to LibItem(
        _id = id,
        name = v["name"]?.jsonPrimitive?.contentOrNull.orEmpty(),
        type = v["type"]?.jsonPrimitive?.contentOrNull ?: "movie",
        poster = v["poster"]?.jsonPrimitive?.contentOrNull,
        _mtime = isoOf(t),
        state = LibState(timeOffset = pos, duration = v["durationMs"].millis() ?: 0L, video_id = v["videoId"]?.jsonPrimitive?.contentOrNull ?: id),
    )
}

/** Where the profile last was in each title it keeps to itself, newest first, finished and dismissed ones too. */
internal fun privatePlacesOf(watching: JsonElement?): List<LibItem> =
    storeItems(watching, "cw").mapNotNull { (key, e) -> placeOf(key, e) }
        .sortedByDescending { it.first }.map { it.second }.distinctBy { it._id }

/**
 * The profile's own Continue Watching (local-cw.ts entries), newest first, without finished or
 * dismissed ones. `watched` is the profile's sealed watched marks; it is asked for only when a
 * film's mark has to be looked up, so a list of episodes opens nothing more. `point` is the
 * watched point the profile chose for a title, if it did. `finished`: a show's finished episode
 * stays, for the row to go on from.
 */
internal fun privateContinueOf(watching: JsonElement?, point: (String) -> Double? = { null }, finished: Boolean = false, watched: () -> JsonElement?): List<LibItem> {
    val dismissed = storeItems(watching, "dismissed").mapValues { (_, e) -> e["t"].millis() ?: 0L }
    // A film marked watched hides its saved place unless it was played again after the mark.
    val filmMarks by lazy {
        val marks = watched()
        (storeItems(marks, "movies") + storeItems(marks, "flags")).mapValues { (_, e) -> e["t"].millis() ?: 0L }
    }
    return storeItems(watching, "cw").mapNotNull { (key, e) ->
        val (t, item) = placeOf(key, e) ?: return@mapNotNull null
        val id = item._id
        if ((dismissed[key] ?: dismissed[id] ?: -1L) >= t) return@mapNotNull null
        val place = item.state!!
        // Films follow the film rule (done at 90%, or marked watched); an episode keeps its card until 92%.
        val done = if (item.type == "movie") movieDoneWith(place.timeOffset, place.duration, (filmMarks[id] ?: filmMarks[key] ?: -1L) >= t, point(id))
            else !finished && episodeDoneWith(place.timeOffset, place.duration, point(id))
        if (done) null else t to item
    }.sortedByDescending { it.first }.map { it.second }.distinctBy { it._id }
}
