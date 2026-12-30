package app.harbor.tv

import android.content.SharedPreferences
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.put
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import java.net.URLEncoder
import java.time.OffsetDateTime
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.roundToInt

/** One addon in the community's directory, stremio-addons.net. */
class DirectoryAddon private constructor(
    val id: String,
    /** Its name in the directory's addresses; null for one that only Stremio's own list has. */
    val slug: String?,
    val stars: Int,
    /** Stars of the last day, in the rising list. */
    val recentStars: Int?,
    val categories: List<Category>,
    /** In milliseconds. */
    val created: Long?,
    val documentation: String?,
    /** As Stremio describes an addon, ready to install. */
    val descriptor: JsonObject,
) {
    data class Category(val name: String, val slug: String) {
        companion object {
            fun of(o: JsonObject?): Category? {
                val slug = o?.addonContent("slug") ?: return null
                return Category(o.addonContent("name") ?: slug, slug)
            }
        }
    }

    /** One a profile has, or one behind a link: the directory may not know it. */
    constructor(descriptor: JsonObject) : this(AddonManager.urlOf(descriptor) ?: "", null, 0, null, emptyList(), null, null, descriptor)

    val url: String get() = AddonManager.urlOf(descriptor) ?: ""
    val manifestId: String? get() = AddonManager.idOf(descriptor)
    val name: String get() = AddonManager.nameOf(descriptor)
    val description: String get() = descriptor.addonObj("manifest")?.addonText("description") ?: ""
    val background: String? get() = descriptor.addonObj("manifest")?.addonContent("background")

    /** [now] is in milliseconds. */
    fun isNew(now: Long): Boolean = created != null && now - created < 14 * 86_400_000L

    val isAdult: Boolean
        get() {
            val m = descriptor.addonObj("manifest")
            return m?.addonObj("behaviorHints")?.addonFlag("adult") == true || m?.addonFlag("adult") == true ||
                categories.any { ADULT.containsMatchIn(it.slug) || ADULT.containsMatchIn(it.name) } ||
                m?.addonStrings("types").orEmpty().any { ADULT.containsMatchIn(it) } ||
                ADULT.containsMatchIn(name) || AddonManager.isAdult(descriptor)
        }

    /** It says that it finds streams of films or shows. */
    val findsSources: Boolean
        get() = Stremio.addonOf(descriptor)?.resources.orEmpty().any { r -> r.name == "stream" && r.types.orEmpty().any { it == "movie" || it == "series" } }

    fun says(words: String): Boolean {
        val w = words.lowercase()
        return listOf(name, description, slug ?: id).any { w in it.lowercase() }
    }

    companion object {
        private val ADULT = Regex("""porn|onlyfans|hentai|\bxxx\b|\bnsfw\b|\badult\b|camgirl|\bsex\b""", RegexOption.IGNORE_CASE)

        /** An entry of the directory; null when it has no address or isn't an addon's. */
        fun of(o: JsonObject): DirectoryAddon? {
            val url = o.addonContent("manifestUrl") ?: return null
            val manifest = o.addonObj("manifest") ?: return null
            val d = AddonManager.descriptor(url, manifest) ?: return null
            val slug = o.addonContent("slug")
            return DirectoryAddon(
                id = o.addonContent("uuid") ?: slug ?: url,
                slug = slug,
                stars = o.addonInt("stars") ?: 0,
                recentStars = o.addonInt("recentStars"),
                categories = o.addonList("categories").mapNotNull { Category.of(it as? JsonObject) },
                created = o.addonText("createdAt")?.let { runCatching { OffsetDateTime.parse(it).toInstant().toEpochMilli() }.getOrNull() },
                documentation = o.addonText("documentation")?.trim()?.takeIf { it.isNotEmpty() },
                descriptor = d,
            )
        }

        /** One of Stremio's own lists: no stars, no category. */
        fun of(a: CatalogAddon): DirectoryAddon = DirectoryAddon(a.id, null, 0, null, emptyList(), null, null, a.descriptor)
    }
}

/**
 * The directory's public lists, kept for an hour and shown from what is kept for a week while they
 * are read again (providers/stremio-addons.ts). Stremio's own lists stand in when it can't be reached.
 */
class AddonDirectory(
    private val store: SharedPreferences?,
    private val base: String = "$SITE/api/v0",
    private val client: OkHttpClient = Net.client,
    private val now: () -> Long = System::currentTimeMillis,
    private val stremioLists: suspend () -> CatalogResult = { AddonCatalog.fetch(client) },
) {
    enum class Order { Top, New }

    class Page(
        val addons: List<DirectoryAddon>,
        val more: Boolean,
        /** The directory answered; otherwise these are Stremio's own. */
        val reached: Boolean = true,
    )

    private class Kept(val at: Long, val body: JsonObject)
    private class Own(val at: Long, val addons: List<DirectoryAddon>)
    private class Index(val at: Long, val all: Map<String, DirectoryAddon>)

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val kept = ConcurrentHashMap<String, Kept>()
    private val reading = HashMap<String, Deferred<JsonObject>>()
    @Volatile private var own: Own? = null
    @Volatile private var byManifest: Index? = null

    /** One page of the directory; Stremio's own addons follow its last. */
    suspend fun list(order: Order, page: Int = 1, limit: Int = 50, search: String = "", category: String? = null, adult: Boolean = false): Page {
        val q = mutableListOf("page" to "$page", "limit" to "$limit")
        if (search.isNotEmpty()) q += "search" to search
        if (!adult && category != "nsfw") q += "nsfw" to "exclude"
        q += "sort_by" to if (order == Order.Top) "stars" else "createdAt"
        q += "order" to "desc"
        var query = q.joinToString("&") { (k, v) -> "$k=${encoded(v)}" }
        // The directory's category names hold their spaces as "+" already.
        if (category != null) query += "&category=$category"
        fun allowed(a: DirectoryAddon) = adult || !a.isAdult
        val body = read("/addons?$query")
        val found = body?.let { addons(it) }
        if (body == null || found == null) {
            val all = stremios().filter { allowed(it) && (search.isEmpty() || it.says(search)) && category == null }
            val start = minOf(all.size, (page - 1) * limit)
            return Page(all.drop(start).take(limit), start + limit < all.size, reached = false)
        }
        val more = body.addonObj("pagination")?.addonFlag("hasNextPage") ?: false
        if (more || category != null) return Page(found.filter { allowed(it) }, more)
        val ids = found.mapNotNull { it.manifestId }.toSet()
        val rest = stremios().filter { allowed(it) && (it.manifestId ?: "") !in ids && (search.isEmpty() || it.says(search)) }
        return Page(found.filter { allowed(it) } + rest, false)
    }

    /**
     * The best-starred ones something can be watched from, for a profile that has none: without [have], by the addons'
     * own ids. Empty when there is nothing to offer, or nobody to ask.
     */
    suspend fun sources(have: Set<String>, most: Int = 6): List<DirectoryAddon> {
        val found = LinkedHashMap<String, DirectoryAddon>()
        for (page in 1..3) {
            val p = list(Order.Top, page)
            for (a in p.addons) {
                val id = a.manifestId ?: continue
                if (id !in have && a.findsSources && !a.isAdult) found.putIfAbsent(id, a)
            }
            if (found.size >= most || !p.more || !p.reached) break
        }
        return found.values.take(most)
    }

    /**
     * Where the options of an installed addon are set. Its own address can hold a key and is not for others to see, so
     * the way to the page is taken from the directory's, where that has the addon at the same place.
     */
    suspend fun optionsPage(installed: JsonObject): String {
        val url = AddonManager.urlOf(installed).orEmpty()
        val host = url.toHttpUrlOrNull()?.host
        val listed = list(Order.Top, limit = 20, search = AddonManager.nameOf(installed), adult = true).addons
            .firstOrNull { it.manifestId == AddonManager.idOf(installed) && host != null && it.url.toHttpUrlOrNull()?.host == host }
        return listed?.let { AddonManager.optionsPage(it.url) } ?: AddonManager.configurePage(url)
    }

    suspend fun rising(adult: Boolean = false): List<DirectoryAddon> =
        read("/rising")?.let { addons(it) }.orEmpty().filter { adult || !it.isAdult }

    /** With its documentation. */
    suspend fun detail(slug: String): DirectoryAddon? = read("/addons/${encoded(slug)}")?.let { DirectoryAddon.of(it) }

    suspend fun categories(): List<DirectoryAddon.Category> {
        val found = read("/categories")?.addonList("categories").orEmpty().mapNotNull { DirectoryAddon.Category.of(it as? JsonObject) }
        return found.ifEmpty { known }
    }

    /** The directory by the addons' own ids: the stars and pages of the ones a profile has. */
    suspend fun index(): Map<String, DirectoryAddon> {
        byManifest?.let { if (now() - it.at < FRESH) return it.all }
        val all = LinkedHashMap<String, DirectoryAddon>()
        for (page in 1..6) {
            val p = list(Order.Top, page = page, limit = 100, adult = true)
            for (a in p.addons) {
                val id = a.manifestId
                if (a.slug != null && id != null && id !in all) all[id] = a
            }
            if (!p.more) break
        }
        if (all.isNotEmpty()) byManifest = Index(now(), all)
        return all
    }

    private suspend fun stremios(): List<DirectoryAddon> {
        own?.let { if (now() - it.at < FRESH) return it.addons }
        val found = stremioLists() as? CatalogResult.Loaded ?: return own?.addons.orEmpty()
        val list = found.addons.map { DirectoryAddon.of(it) }
        own = Own(now(), list)
        return list
    }

    private fun addons(body: JsonObject): List<DirectoryAddon>? =
        (body["addons"] as? JsonArray)?.mapNotNull { e -> (e as? JsonObject)?.let { DirectoryAddon.of(it) } }

    /** What the directory answers on [path], or what is kept of it; null when there is neither. */
    private suspend fun read(path: String): JsonObject? {
        if (!kept.containsKey(path)) remembered(path)?.let { kept[path] = it }
        kept[path]?.let { k ->
            if (now() - k.at < WEEK) {
                if (now() - k.at > FRESH) ask(path)
                return k.body
            }
        }
        return try {
            ask(path).await()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            null
        }
    }

    // Stored with the time in seconds, as the Mac stores it.
    private fun remembered(path: String): Kept? {
        val s = store?.getString(path, null) ?: return null
        val o = runCatching { Json.parseToJsonElement(s) as? JsonObject }.getOrNull() ?: return null
        val at = (o["at"] as? JsonPrimitive)?.doubleOrNull ?: return null
        return Kept((at * 1000).toLong(), o["body"] as? JsonObject ?: return null)
    }

    private fun ask(path: String): Deferred<JsonObject> = synchronized(reading) {
        reading[path] ?: scope.async {
            try {
                val request = Request.Builder().url(base + path).header("Accept", "application/json").build()
                val body = client.newCall(request).execute().use {
                    if (!it.isSuccessful) throw HttpError(it.code)
                    Json.parseToJsonElement(it.body!!.string()) as JsonObject
                }
                val at = now()
                kept[path] = Kept(at, body)
                store?.edit()?.putString(path, buildJsonObject { put("at", at / 1000.0); put("body", body) }.toString())?.apply()
                body
            } finally {
                synchronized(reading) { reading.remove(path) }
            }
        }.also { reading[path] = it }
    }

    companion object {
        const val SITE = "https://stremio-addons.net"
        private const val FRESH = 3_600_000L
        private const val WEEK = 7 * 86_400_000L

        fun page(slug: String): String = "$SITE/addons/${encoded(slug)}"
        fun rating(slug: String): String = page(slug) + "#rate"

        val known: List<DirectoryAddon.Category> = listOf(
            "anime", "asian drama", "bollywood", "debrid support", "http streams", "live tv", "metadata", "misc", "movies", "music", "nsfw", "radios",
            "subtitles", "torrents", "tv shows", "usenet",
        ).map { DirectoryAddon.Category(it, it.replace(" ", "+")) }

        // All but the unreserved characters of an address.
        private fun encoded(s: String): String = URLEncoder.encode(s, "UTF-8").replace("+", "%20").replace("*", "%2A").replace("%7E", "~")
    }
}

/** What [AddonDirectory] keeps of the directory's pages on this device: copies, all of it fetched again when it is needed. */
object DirectoryCopies {
    /** The stars noted on earlier days are no copy: nobody could tell them again. */
    private fun copies(store: SharedPreferences) = store.all.filterKeys { it != StarHistory.KEY }

    /** What they take in the store's file, which writes a quotation mark as six letters. */
    fun size(store: SharedPreferences): Long = copies(store).entries.sumOf { (k, v) ->
        val s = v.toString()
        0L + k.length + LINE + s.toByteArray().size + s.count { it == '"' } * 5 + s.count { it == '&' } * 4 + s.count { it == '<' || it == '>' } * 3
    }

    /** False where it couldn't be written. */
    fun clear(store: SharedPreferences): Boolean = store.edit().apply { copies(store).keys.forEach { remove(it) } }.commit()

    /** `    <string name=""></string>` and its end. */
    private const val LINE = 31
}

/**
 * Which addons gained stars between this device's visits, for the days the directory has no rising list
 * (stremio-addons-velocity.ts).
 */
object StarHistory {
    class Mover(val addon: DirectoryAddon, val gained: Int, val days: Int)

    internal const val KEY = "stars"

    /** Notes today's stars, twice a day at most, and tells who rose since the first of the last 14 notes. [now] is in milliseconds. */
    fun movers(all: Map<String, DirectoryAddon>, store: SharedPreferences, now: Long, limit: Int = 80): List<Mover> {
        val seconds = now / 1000.0
        fun at(note: JsonObject) = (note["at"] as? JsonPrimitive)?.doubleOrNull ?: 0.0
        val kept = store.getString(KEY, null)?.let { runCatching { Json.parseToJsonElement(it) as? JsonArray }.getOrNull() }
        var notes: List<JsonObject> = kept.orEmpty().mapNotNull { it as? JsonObject }
        val last = notes.lastOrNull()
        if (all.isNotEmpty() && (last == null || seconds - at(last) > 43200)) {
            val note = buildJsonObject {
                put("at", seconds)
                put("stars", JsonObject(all.values.associate { it.id to JsonPrimitive(it.stars) }))
            }
            notes = (notes + note).takeLast(14)
            store.edit().putString(KEY, JsonArray(notes).toString()).apply()
        }
        if (notes.size < 2) return emptyList()
        val first = notes.first()
        val before = first.addonObj("stars") ?: return emptyList()
        val days = maxOf(1, ((seconds - at(first)) / 86400).roundToInt())
        return all.values.mapNotNull { a -> before.addonInt(a.id)?.let { Mover(a, a.stars - it, days) } }
            .filter { it.gained >= 5 }
            .sortedWith(compareByDescending<Mover> { it.gained }.thenBy { it.addon.name })
            .take(limit)
    }
}
