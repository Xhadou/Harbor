package app.harbor.tv

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put

// What one profile's data brings to another, once (profile-import.ts). Nothing stays linked afterwards.

object ProfileCopy {
    enum class Part { Settings, Addons, Watchlist, Watched, Places }
    enum class How { Merge, Replace }

    /** The addons a fresh profile starts with ticked. */
    fun usual(addons: List<JsonObject>): Set<String> = addons.mapNotNull { a ->
        AddonManager.urlOf(a)?.takeIf { it.contains("v3-cinemeta.strem.io", ignoreCase = true) || AddonManager.nameOf(a).contains("cinemeta", ignoreCase = true) }
    }.toSet()

    fun overlap(picked: Set<String>, mine: List<JsonObject>): Int = mine.mapNotNull(AddonManager::urlOf).toSet().intersect(picked).size

    /**
     * The list with the picked ones of `theirs`. Merged, its own come first and stay as they are; only a
     * list that has some of them already can be replaced.
     */
    fun addons(theirs: List<JsonObject>, picked: Set<String>, mine: List<JsonObject>, how: How): List<JsonObject> {
        val brought = theirs.filter { AddonManager.urlOf(it) in picked }
        if (how == How.Replace && overlap(picked, mine) > 0) return brought
        val has = mine.mapNotNull(AddonManager::urlOf).toSet()
        return mine + brought.filter { AddonManager.urlOf(it) !in has }
    }

    /** One mark or place, as the profile's own vault would have it. */
    class Edit internal constructor(internal val section: String, internal val t: Long, internal val apply: (MutableMap<String, JsonElement>) -> Unit)

    /**
     * The marks and places a profile keeps in its Stremio library, as its own vault would have them,
     * oldest first. `episodes`: each show's, which its ticks are counted by; a show without them keeps
     * only its place.
     */
    fun history(library: List<LibItem>, parts: Set<Part>, episodes: Map<String, List<Video>>, point: (String) -> Double?): List<Edit> {
        val out = ArrayList<Edit>()
        for (i in library) {
            val s = i.state ?: continue
            val film = i.type == "movie"
            val t = s.lastWatched?.let(::isoMs)?.takeIf { it > 0 } ?: i.mtimeMs
            if (t <= 0) continue
            if (Part.Watched in parts) {
                if (film) {
                    if (s.flaggedWatched > 0 || s.timesWatched > 0) out += Edit("sealed.watched", t) { editWatched(it, i._id, null, null, t) }
                } else {
                    val videos = episodes[i._id]
                    val keys = videos?.let { WatchedBits.decode(s.watched, it, strict = true) }.orEmpty()
                    val seen = videos.orEmpty().filter { "${it.season}:${it.episode}" in keys }
                    if (seen.isNotEmpty()) out += Edit("sealed.watched", t) { doc -> seen.forEach { editWatched(doc, i._id, it.season, it.episode, t) } }
                }
            }
            if (Part.Places in parts && (!i.removed || i.temp) && s.timeOffset > 0 && s.duration > 0) place(i, s, t, point(i._id))?.let { out += it }
        }
        return out.sortedBy { it.t }
    }

    private fun place(i: LibItem, s: LibState, t: Long, point: Double?): Edit? {
        val film = i.type == "movie"
        val videoId = s.video_id ?: i._id
        val rest = videoId.removePrefix(i._id).removePrefix(":").split(':').mapNotNull { it.toIntOrNull() }
        val (season, episode) = when {
            film || rest.isEmpty() -> null to null
            rest.size == 1 -> 1 to rest[0]
            else -> rest[rest.size - 2] to rest.last()
        }
        if (!film && episode == null) return null
        // Seen to its end, there is nothing to go back to.
        val finished = positionFinished(s.timeOffset, s.duration, point)
        if (finished && (film || point != null)) return null
        val cw = buildJsonObject {
            put("id", i._id); put("type", if (film) "movie" else "series"); put("name", i.name)
            i.poster?.let { put("poster", it) }
            put("source", "library")
            season?.let { put("season", it) }; episode?.let { put("episode", it) }
            if (!film) put("videoId", videoId)
            put("positionMs", s.timeOffset); put("durationMs", s.duration); put("t", t)
        }
        val key = if (film) i._id else "${i._id}|s${season}e$episode"
        val resume = buildJsonObject { put("ms", s.timeOffset); put("t", t) }
        return Edit("sealed.watching", t) { doc ->
            editWatching(doc, i._id, cw, key, resume, finishedMovie = false, t = t)
            if (finished) doc["resume"] = keyedWith(doc["resume"], key, t, null)
        }
    }

    /** The shows whose ticks can only be read with their episodes at hand. */
    fun ticked(library: List<LibItem>): List<LibItem> = library.filter { it.type != "movie" && !it.state?.watched.isNullOrEmpty() }
}

/** A keyed list of a sealed document (private-sections.ts); a `set`'s entries carry only their time. */
private class KeptList(val section: String, val name: String, val set: Boolean)

private val KEPT = listOf(
    KeptList("sealed.watching", "cw", false), KeptList("sealed.watching", "resume", false), KeptList("sealed.watching", "dismissed", false),
    KeptList("sealed.watched", "flags", true), KeptList("sealed.watched", "movies", true), KeptList("sealed.watched", "episodes", true),
    KeptList("sealed.watched", "unwatched", true), KeptList("sealed.watched", "meta", false), KeptList("sealed.watched", "watchedAt", false),
    KeptList("sealed.watched", "unwatchedAt", false),
)

/** The settings that have a section of their own: as a whole, one profile's go to another. */
private val ARRANGED = listOf("home", "anime", "nav", "services")

private fun JsonElement?.ms(): Long? = (this as? JsonPrimitive)?.takeIf { !it.isString }?.let { it.longOrNull ?: it.doubleOrNull?.toLong() }

/**
 * Puts entries into one keyed list of a sealed document. Nothing in it is lost: an entry that changed
 * later than the one brought stays, and what isn't brought stays too.
 */
private fun putBack(next: MutableMap<String, JsonElement>, list: KeptList, entries: List<Pair<String, JsonElement>>, now: Long) {
    val held = next[list.name] as? JsonObject
    val items = held?.get("items") as? JsonObject
    val gone = held?.get("gone") as? JsonObject
    var store: JsonElement? = held
    for ((key, value) in entries) {
        val own = value.ms() ?: (value as? JsonObject)?.let { it["t"].ms() ?: it["addedAt"].ms() }
        val there = (items?.get(key) as? JsonObject)?.get("t").ms()
        if (there != null && there >= (own ?: 0)) continue
        // One that was taken off since comes back: later than its removal.
        val t = maxOf(own ?: now, (gone?.get(key).ms() ?: -1) + 1)
        val kept = when {
            own == null || t == own -> value
            value !is JsonObject -> JsonPrimitive(t)
            "t" in value -> JsonObject(value + ("t" to JsonPrimitive(t)))
            else -> value
        }
        store = keyedWith(store, key, t, kept, set = list.set)
    }
    if (store != null) next[list.name] = store
}

/**
 * The lists and the arranged settings of `from` go to `to`. What `to` has of its own stays, the later of
 * the two winning for one title. `elsewhere`: what `from` keeps in its Stremio library. False when not
 * all of it could be saved.
 */
suspend fun Vault.copy(from: String, to: String, parts: Set<ProfileCopy.Part>, elsewhere: List<ProfileCopy.Edit> = emptyList()): Boolean {
    val sections = listOfNotNull("sealed.watched".takeIf { ProfileCopy.Part.Watched in parts }, "sealed.watching".takeIf { ProfileCopy.Part.Places in parts })
    if (sections.isNotEmpty() && usableKey() == null) return false
    var ok = true
    for (section in sections) {
        val doc = (open(from, section) as? JsonObject).orEmpty().toMutableMap()
        elsewhere.filter { it.section == section }.forEach { it.apply(doc) }
        val lists = KEPT.filter { it.section == section }.mapNotNull { list ->
            storeItems(JsonObject(doc), list.name).mapNotNull { (key, e) -> (if (list.set) e["t"] else e["v"])?.takeIf { it !is JsonNull }?.let { key to it } }
                .takeIf { it.isNotEmpty() }?.let { list to it }
        }
        if (lists.isEmpty()) continue
        ok = editSealedIf(to, section) { next ->
            val before = JsonObject(next.toMap())
            for ((list, entries) in lists) {
                // What it has ticked itself stays ticked, and what comes ticked is no longer unticked.
                val ticked = storeItems(JsonObject(next), "episodes").keys
                putBack(next, list, if (list.name == "unwatched" || list.name == "unwatchedAt") entries.filter { it.first !in ticked } else entries, now())
                if (list.name != "episodes") continue
                for (off in listOf("unwatched", "unwatchedAt")) {
                    val there = storeItems(JsonObject(next), off).keys
                    for ((key, _) in entries) if (key in there) next[off] = keyedWith(next[off], key, now(), null)
                }
            }
            JsonObject(next) != before
        } && ok
    }
    if (ProfileCopy.Part.Settings in parts) {
        val state = sync.state()
        for (section in ARRANGED) {
            val doc = state.firstOrNull { ((it as? JsonObject)?.get("key") as? JsonPrimitive)?.contentOrNull == "$from:$section" }?.let { (it as JsonObject)["value"] } as? JsonObject ?: continue
            ok = writePlain("$to:$section", { doc }) { doc } && ok
        }
    }
    return ok
}
