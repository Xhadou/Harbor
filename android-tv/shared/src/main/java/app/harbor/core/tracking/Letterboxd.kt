package app.harbor.core.tracking

import app.harbor.core.base.trKey
import app.harbor.core.debrid.queryEncoded
import app.harbor.core.streams.array
import app.harbor.core.streams.at
import app.harbor.core.streams.bool
import app.harbor.core.streams.content
import app.harbor.core.streams.looseDouble
import app.harbor.core.streams.looseInt
import app.harbor.core.streams.obj
import app.harbor.core.streams.text
import app.harbor.tv.LibItem
import app.harbor.tv.Meta
import app.harbor.tv.Parser
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneOffset
import java.util.Base64
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

// Letterboxd, read through the Stremboxd bridge as the released app does (src/lib/stremboxd): a public account by its
// name alone, or signed in for the diary, friends and one's own ratings. Reviews are read from letterboxd.com itself.
// The password goes to the bridge once and is kept nowhere; the token is kept where the trackers' are and never logged.

/** The `letterboxd` part of the settings. What this app doesn't know of it stays as it was. */
class LetterboxdChoice(settings: JsonObject?) {
    data class List(val id: String, val name: String, val owner: String? = null, val films: Int? = null) {
        val catalogue: String get() = "letterboxd-list-$id"
    }

    data class Catalogue(val id: String, val label: String, val about: String, val signedIn: Boolean)

    private var o: JsonObject = settings?.get("letterboxd").obj ?: JsonObject(emptyMap())

    var enabled: Boolean
        get() = o["enabled"].bool ?: false
        set(v) = put("enabled", JsonPrimitive(v))
    var full: Boolean
        get() = o["mode"].content == "full"
        set(v) = put("mode", JsonPrimitive(if (v) "full" else "public"))
    var username: String
        get() = o["username"].content?.trim() ?: ""
        set(v) = put("username", JsonPrimitive(v.trim()))
    var ratingsOnPosters: Boolean
        get() = o["showRatingsOnPosters"].bool ?: true
        set(v) = put("showRatingsOnPosters", JsonPrimitive(v))
    var picked: kotlin.collections.List<String>
        get() = strings("selectedCatalogs")
        set(v) = put("selectedCatalogs", JsonArray(v.map { JsonPrimitive(it) }))
    var hidden: kotlin.collections.List<String>
        get() = strings("hiddenCatalogs")
        set(v) = put("hiddenCatalogs", JsonArray(v.map { JsonPrimitive(it) }))
    val order: kotlin.collections.List<String> get() = strings("catalogOrder")

    var lists: kotlin.collections.List<List>
        get() = o["listRefs"].array.orEmpty().mapNotNull { it.obj }.mapNotNull { l ->
            l["id"].content?.let { List(it, l["name"].content ?: it, l["owner"].content, l["filmCount"].looseInt) }
        }
        set(v) = put("listRefs", JsonArray(v.map { l ->
            buildJsonObject {
                put("id", l.id); put("name", l.name)
                l.owner?.let { put("owner", it) }
                l.films?.let { put("filmCount", it) }
            }
        }))

    private fun put(k: String, v: JsonElement) { o = JsonObject(o + (k to v)) }

    private fun strings(k: String): kotlin.collections.List<String> = o[k].array.orEmpty().mapNotNull { it.text }

    fun add(l: List) {
        lists = lists.filter { it.id != l.id } + l
        if (l.catalogue !in picked) picked = picked + l.catalogue
    }

    fun remove(l: List) {
        lists = lists.filter { it.id != l.id }
        picked = picked.filter { it != l.catalogue }
    }

    fun copy(): LetterboxdChoice = LetterboxdChoice(JsonObject(mapOf("letterboxd" to o)))

    /** As stored, with the address part the released app reads its catalogues by. */
    val stored: JsonObject get() = JsonObject(o + ("encodedConfig" to JsonPrimitive(address)))

    /** The choice as the bridge takes it in an address: base64url of JSON (config.ts). */
    internal val address: String
        get() {
            val on = picked.toSet()
            val all = buildJsonObject {
                if (username.isNotEmpty()) put("u", username)
                put("c", buildJsonObject {
                    put("popular", "letterboxd-popular" in on); put("top250", "letterboxd-top250" in on)
                    if ("letterboxd-watchlist" in on) put("watchlist", true)
                    if ("letterboxd-liked" in on) put("likedFilms", true)
                })
                put("l", JsonArray(lists.map { JsonPrimitive(it.id) }))
                put("r", ratingsOnPosters)
            }
            return Base64.getUrlEncoder().withoutPadding().encodeToString(all.toString().toByteArray())
        }

    /** What the bridge is told of it while signed in (buildServerPreferences). */
    internal val preferences: JsonObject
        get() {
            val on = picked.toSet()
            return buildJsonObject {
                put("catalogs", buildJsonObject {
                    for (id in listOf("watchlist", "diary", "friends", "popular", "top250")) put(id, "letterboxd-$id" in on)
                    put("likedFilms", "letterboxd-liked" in on)
                    put("recommended", "letterboxd-recommended" in on)
                })
                put("ownLists", JsonArray(lists.map { JsonPrimitive(it.id) }))
                put("externalLists", JsonArray(emptyList()))
                put("showActions", true)
                put("showRatings", true)
            }
        }

    override fun equals(other: Any?): Boolean = other is LetterboxdChoice && other.o == o
    override fun hashCode(): Int = o.hashCode()

    companion object {
        /** The catalogues there are, with what each shows; `signedIn` ones need the full mode. */
        val catalogues: kotlin.collections.List<Catalogue> = listOf(
            Catalogue("letterboxd-watchlist", trKey("Watchlist"), trKey("Shows the films you have saved to watch on Letterboxd."), false),
            Catalogue("letterboxd-diary", trKey("Diary"), trKey("Shows everything you have logged, most recent first."), true),
            Catalogue("letterboxd-liked", trKey("Liked Films"), trKey("Shows the films you have hearted on Letterboxd."), false),
            Catalogue("letterboxd-friends", trKey("Friends"), trKey("Shows what the people you follow have been watching lately."), true),
            Catalogue("letterboxd-recommended", trKey("Recommended for You"), trKey("Shows the picks Letterboxd makes from your own viewing history."), true),
            Catalogue("letterboxd-popular", trKey("Popular This Week"), trKey("Shows the films the whole of Letterboxd is watching right now."), false),
            Catalogue("letterboxd-top250", trKey("Top 250"), trKey("Shows the highest rated narrative features of all time."), false),
        )
    }
}

/** `words` are the bridge's own where it gave some. */
data class LetterboxdFailure(val words: String) : Exception(words) {
    companion object {
        internal val unreachable get() = LetterboxdFailure(trKey("Could not reach Stremboxd. Check your connection."))
    }
}

/** `id` is "letterboxd-letterboxd-watchlist": the released app's name for the row, which an arranged Home keeps. */
data class LetterboxdRow(val id: String, val name: String, val items: List<Meta>)

/** How a film stands with the viewer and everyone else, and the bridge's own pages that change it. */
data class LetterboxdFilm(
    var rating: Double? = null,
    var ratings: Int = 0,
    var mine: Double? = null,
    var watched: Boolean = false,
    var liked: Boolean = false,
    var inWatchlist: Boolean = false,
    var page: String? = null,
    var rate: String? = null,
    var watch: String? = null,
    var like: String? = null,
    var save: String? = null,
)

data class LetterboxdReview(
    val text: String,
    val author: String,
    val authorPage: String? = null,
    val avatar: String? = null,
    /** "★★★½" */
    val stars: String? = null,
    val language: String? = null,
    val date: Long? = null,
    val page: String,
    internal val rest: String? = null,
) {
    val id: String get() = author + "\u0000" + text.take(80)

    /** "★★★½" → 3.5 */
    val score: Double?
        get() {
            val s = stars ?: return null
            val n = s.count { it == '★' } + if ('½' in s) 0.5 else 0.0
            return n.takeIf { it > 0 }
        }
}

data class LetterboxdReviews(
    val list: List<LetterboxdReview> = emptyList(),
    /** A later page was refused, and the film's own page filled in. */
    val partial: Boolean = false,
    /** The order asked for couldn't be had: the film's page has no dates. */
    val unsorted: Boolean = false,
) {
    enum class Sort(internal val path: String) {
        popular("by/activity/"), newest("by/added/"), highest("by/entry-rating/"), lowest("by/entry-rating-lowest/"), longest("by/activity/"),
    }
}

class Letterboxd(
    private val signins: Signins,
    private val send: Send = overNetwork,
    private val now: () -> Long = System::currentTimeMillis,
) {
    class Session private constructor(
        internal val token: String,
        val user: String,
        val username: String,
        val displayName: String?,
        /** As stored, for what this app doesn't read. */
        internal val stored: String,
    ) {
        override fun equals(other: Any?): Boolean = other is Session && other.stored == stored
        override fun hashCode(): Int = stored.hashCode()

        companion object {
            operator fun invoke(text: String?): Session? {
                if (text == null) return null
                val o = runCatching { Parser.parseToJsonElement(text) }.getOrNull().obj ?: return null
                val token = o["userToken"].content ?: return null
                val user = o["userId"].content ?: return null
                val name = o["username"].content ?: return null
                if (o["loginAt"].looseDouble == null) return null
                return Session(token, user, name, o["displayName"].content, text)
            }
        }
    }

    sealed interface SignIn {
        data class Done(val username: String) : SignIn
        data object NeedsCode : SignIn
        data class Failed(val words: String) : SignIn
    }

    enum class Mark { watched, liked, watchlist }

    private val kept = ConcurrentHashMap<String, Pair<Long, List<Meta>>>()
    private val names = ConcurrentHashMap<String, Pair<Long, Map<String, String>>>()
    private val slugs = ConcurrentHashMap<String, String>()

    /** What the bridge was last told for a user, so that it isn't told again at every launch. */
    private val told = ConcurrentHashMap<String, JsonObject>()

    // The connection

    fun session(profile: String): Session? = Session(signins.signin(profile, KEY))

    /** Whether there is anything to show: signed in, or a public name. */
    fun active(profile: String, c: LetterboxdChoice): Boolean {
        if (!c.enabled) return false
        return if (c.full) session(profile) != null else c.username.isNotEmpty()
    }

    suspend fun signIn(profile: String, username: String, password: String, code: String?, c: LetterboxdChoice): SignIn {
        val body = buildJsonObject {
            put("username", username.trim()); put("password", password)
            code?.trim()?.takeIf { it.isNotEmpty() }?.let { put("totp", it) }
        }
        val r = request("POST", "$BRIDGE/auth/login", body) ?: return SignIn.Failed(LetterboxdFailure.unreachable.words)
        val o = r.json.obj
        if (!r.ok) {
            if (o?.get("code").content == "2FA_REQUIRED") return SignIn.NeedsCode
            return SignIn.Failed(o?.get("error").content ?: "Stremboxd error (${r.status}).")
        }
        val token = o?.get("userToken").content
        val u = o?.get("user").obj
        val id = u?.get("id").content
        val name = u?.get("username").content
        if (o == null || token == null || id == null || name == null) return SignIn.Failed(trKey("Unexpected response from Stremboxd."))
        val s = buildJsonObject {
            put("userToken", token); put("userId", id); put("username", name)
            put("displayName", u?.get("displayName").content); put("loginAt", now())
            o["lists"]?.let { put("lists", it) }
        }
        signins.connectOwn(profile, KEY, s.toString())
        forget()
        tell(profile, c.copy().also { it.full = true })
        return SignIn.Done(name)
    }

    fun disconnect(profile: String) {
        if (signins.source(profile, KEY) != "own") return
        signins.keep(profile, KEY, null)
        forget()
    }

    private fun forget() { kept.clear(); names.clear() }

    /** Which catalogues are on, for the bridge to make them (updateLetterboxdPreferences). */
    suspend fun tell(profile: String, c: LetterboxdChoice) {
        if (!c.full) return
        val s = session(profile) ?: return
        val preferences = c.preferences
        if (told[s.user] == preferences) return
        val body = buildJsonObject { put("userToken", s.token); put("preferences", preferences) }
        if (request("POST", "$BRIDGE/auth/preferences", body)?.ok != true) return
        told[s.user] = preferences
        forget()
    }

    /** How many catalogues the bridge has for a public name. Throws [LetterboxdFailure]. */
    suspend fun check(c: LetterboxdChoice): Int {
        val r = request("GET", "$BRIDGE/${c.address}/manifest.json") ?: throw LetterboxdFailure.unreachable
        if (!r.ok) throw LetterboxdFailure(if (r.status == 400) trKey("Invalid configuration.") else "Stremboxd error (${r.status}).")
        val o = r.json.obj
        if (o == null || o["id"].content != "community.stremboxd") throw LetterboxdFailure(trKey("Unexpected response from Stremboxd."))
        val all = o["catalogs"].array.orEmpty().mapNotNull { it.at("id").text }
        if (all.isEmpty()) throw LetterboxdFailure(trKey("No catalogs returned for this configuration."))
        if (c.username.isNotEmpty() && "letterboxd-watchlist" !in all) {
            throw LetterboxdFailure(trKey("Letterboxd did not return a watchlist for this username. Check the username is correct and public."))
        }
        return all.size
    }

    suspend fun list(address: String): LetterboxdChoice.List? {
        val r = request("POST", "$BRIDGE/auth/resolve-list-public", buildJsonObject { put("url", address.trim()) })
        val o = r?.takeIf { it.ok }?.json.obj ?: return null
        val id = o["id"].content ?: return null
        return LetterboxdChoice.List(id, o["name"].content ?: id, o["owner"].content, o["filmCount"].looseInt)
    }

    // Catalogues

    /** A hundred films of one catalogue; signed in, private ones too. Throws where the bridge can't be read. */
    suspend fun page(profile: String, c: LetterboxdChoice, catalogue: String, page: Int = 1): List<Meta> {
        val s = if (c.full) session(profile) else null
        val skip = (page - 1) * 100
        val id = if (s != null && catalogue == "letterboxd-liked") "letterboxd-liked-films" else catalogue
        val url = "$BRIDGE/${s?.let { "stremio/${it.user}" } ?: c.address}/catalog/movie/$id" + if (skip > 0) "/skip=$skip.json" else ".json"
        kept[url]?.let { (at, metas) -> if (now() - at < 15 * 60_000) return metas }
        val metas = getObject(url)["metas"].array.orEmpty().mapNotNull { j ->
            val m = j.obj ?: return@mapNotNull null
            Meta(
                id = m["id"].content ?: return@mapNotNull null, type = "movie", name = m["name"].content ?: return@mapNotNull null,
                imdbRating = m["imdbRating"].content, poster = m["poster"].content, background = m["background"].content,
                description = m["description"].content, releaseInfo = m["releaseInfo"].content ?: m["year"].looseInt?.toString(),
                genres = m["genres"].array.orEmpty().mapNotNull { it.text },
            )
        }
        if (kept.size > 64) kept.clear()
        kept[url] = now() to metas
        return metas
    }

    /** The watchlist as My Library shows it. */
    suspend fun watchlist(profile: String, c: LetterboxdChoice): List<LibItem> =
        page(profile, c, "letterboxd-watchlist").map { LibItem(_id = it.id, name = it.name, type = it.type, poster = it.poster) }

    /** The catalogues picked, as rows for Home, Movies and Discover: in the order arranged, none with less than four films. */
    suspend fun rows(profile: String, c: LetterboxdChoice): List<LetterboxdRow> {
        if (!active(profile, c)) return emptyList()
        val s = if (c.full) session(profile) else null
        val needSignIn = LetterboxdChoice.catalogues.filter { it.signedIn }.map { it.id }.toSet()
        val order = c.order
        fun rank(id: String): Int = order.indexOf(id).takeIf { it >= 0 } ?: (1000 + (places[id.drop(11)] ?: 99))
        val wanted = c.picked.filter { it !in c.hidden && (s != null || it !in needSignIn) }
            .sortedWith(compareBy<String> { rank(it) }.thenBy { it })
        if (wanted.isEmpty()) return emptyList()
        val theirs = catalogueNames(s, c)
        return coroutineScope {
            wanted.map { id ->
                async {
                    val items = quietly { page(profile, c, id) }
                    if (items == null || items.size < 4) return@async null
                    val list = c.lists.firstOrNull { it.catalogue == id }
                    val name = theirs[id] ?: theirs["$id-films"]
                        ?: list?.let { l -> l.name + (l.owner?.let { " · $it" } ?: "") }
                        ?: LetterboxdChoice.catalogues.firstOrNull { it.id == id }?.label ?: id
                    LetterboxdRow("letterboxd-$id", name, items)
                }
            }.awaitAll().filterNotNull()
        }
    }

    /** The bridge's own names: "karsten's Watchlist". */
    private suspend fun catalogueNames(s: Session?, c: LetterboxdChoice): Map<String, String> {
        val url = "$BRIDGE/${s?.let { "stremio/${it.user}" } ?: c.address}/manifest.json"
        names[url]?.let { (at, found) -> if (now() - at < 86_400_000) return found }
        val o = quietly { getObject(url) } ?: return emptyMap()
        val found = mutableMapOf<String, String>()
        for (j in o["catalogs"].array.orEmpty()) {
            val id = j.at("id").text ?: continue
            val name = j.at("name").text ?: continue
            found.getOrPut(id) { name }
        }
        names[url] = now() to found
        return found
    }

    // One film

    /** How a film stands with the signed-in viewer; null when signed out, or where the bridge doesn't know it. */
    suspend fun film(profile: String, imdb: String): LetterboxdFilm? {
        val s = session(profile) ?: return null
        val o = quietly { getObject("$BRIDGE/stremio/${s.user}/stream/movie/${imdb.queryEncoded}.json") } ?: return null
        val streams = o["streams"].array
        if (streams.isNullOrEmpty()) return null
        return Letterboxd.film(streams)
    }

    /** Sets one of the marks through the address the bridge gave for it; whether it took it. */
    suspend fun set(m: Mark, on: Boolean, f: LetterboxdFilm): Boolean {
        val to = when (m) { Mark.watched -> f.watch; Mark.liked -> f.like; Mark.watchlist -> f.save } ?: return false
        val u = action(to) ?: return false
        return press(u.newBuilder().removeAllQueryParameters("set").addQueryParameter("set", on.toString()).build())
    }

    /** Half a star to five; null takes the rating back. */
    suspend fun rate(stars: Double?, f: LetterboxdFilm): Boolean {
        val u = f.rate?.let { action(it) } ?: return false
        // /action/<user>/rate/<film> is a page to rate on; what that page sends goes one further.
        val parts = u.pathSegments.filter { it.isNotEmpty() }
        if (parts.size != 4 || parts[2] != "rate") return false
        val next = u.newBuilder().addPathSegment("submit")
        u.queryParameterNames.filter { it != "imdb" && it != "tok" }.forEach { next.removeAllQueryParameters(it) }
        next.addQueryParameter("rating", stars?.let { String.format(Locale.US, "%.1f", it.coerceIn(0.5, 5.0)) } ?: "remove")
        return press(next.build())
    }

    /** Only the bridge's own actions: the addresses come from outside. */
    private fun action(url: String): HttpUrl? =
        if (url.startsWith("$BRIDGE/action/")) url.toHttpUrlOrNull()?.takeIf { it.encodedPath.startsWith("/action/") } else null

    private suspend fun press(u: HttpUrl): Boolean = request("GET", u.toString())?.ok == true

    // Reviews

    /** A page of letterboxd.com; null when it is refused or asks whether this is a person. */
    private suspend fun html(url: String): String? {
        val headers = mapOf("Accept" to "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", "Accept-Language" to "en-US,en;q=0.9")
        val r = request("GET", url, headers = headers)?.takeIf { it.ok } ?: return null
        return r.body.takeUnless { "Just a moment..." in it || "__cf_chl_opt" in it }
    }

    private fun slug(imdb: String, film: String?): String? {
        slugs[imdb]?.let { return it }
        val found = film?.let { filmLink.find(it) } ?: return null
        return found.groupValues[1].also { slugs[imdb] = it }
    }

    /** A film's reviews: the first pages in the order asked for, one after another. Where those are refused, what stands on the film's own page. */
    suspend fun reviews(imdb: String, sort: LetterboxdReviews.Sort): LetterboxdReviews = withContext(Dispatchers.Default) {
        var film = if (slugs[imdb] == null) html(Letterboxd.page(imdb)) else null
        if (slugs[imdb] == null && film == null) return@withContext LetterboxdReviews()
        val slug = slug(imdb, film)
        val base = slug?.let { "https://letterboxd.com/film/$it/reviews/" } ?: Letterboxd.page(imdb)
        val out = mutableListOf<LetterboxdReview>()
        var refused = slug == null
        if (slug != null) {
            for (n in 1..3) {
                val page = html(base + sort.path + if (n > 1) "page/$n/" else "")
                if (page == null) { refused = true; break }
                val found = reviews(page, base)
                if (found.isEmpty()) break
                out += found
            }
        }
        val some = out.isNotEmpty()
        if (refused) {
            if (film == null) film = html(Letterboxd.page(imdb))
            val seen = out.map { it.id }.toSet()
            film?.let { f -> out += reviews(f, base).filter { it.id !in seen } }
        }
        var list = whole(out.distinctBy { it.id })
        list = when {
            sort == LetterboxdReviews.Sort.longest -> list.sortedByDescending { it.text.length }
            // One without stars goes last either way.
            sort == LetterboxdReviews.Sort.highest && refused -> list.sortedByDescending { it.score ?: -1.0 }
            sort == LetterboxdReviews.Sort.lowest && refused -> list.sortedBy { it.score ?: 6.0 }
            else -> list
        }
        LetterboxdReviews(list, partial = some && refused, unsorted = sort == LetterboxdReviews.Sort.newest && refused && list.isNotEmpty())
    }

    /** What the people a member follows wrote. */
    suspend fun friendsReviews(username: String, imdb: String): List<LetterboxdReview> {
        if (!memberName.matches(username)) return emptyList()
        val slug = slugs[imdb] ?: slug(imdb, html(Letterboxd.page(imdb))) ?: return emptyList()
        val url = "https://letterboxd.com/$username/friends/film/$slug/reviews/"
        return html(url)?.let { reviews(it, url) }.orEmpty().distinctBy { it.id }
    }

    /** Lists cut a long review short; the rest stands on a page of its own. */
    private suspend fun whole(list: List<LetterboxdReview>): List<LetterboxdReview> {
        val out = list.toMutableList()
        val cut = list.indices.filter { i ->
            (list[i].text.endsWith("…") || list[i].text.endsWith("...")) && list[i].rest?.let { fullTextPath.matches(it) } == true
        }
        for (batch in cut.chunked(3)) {
            coroutineScope {
                batch.map { i -> async { i to html("https://letterboxd.com" + list[i].rest)?.let { fullText(it) } } }.awaitAll()
            }.forEach { (i, text) -> if (text != null) out[i] = out[i].copy(text = text) }
        }
        return out
    }

    // Requests

    /** Null when nobody answered. */
    private suspend fun request(method: String, url: String, json: JsonElement? = null, headers: Map<String, String> = emptyMap()): Reply? =
        quietly { send.call(method, url, json, headers = headers) }

    private suspend fun getObject(url: String): JsonObject {
        val r = request("GET", url) ?: throw Unreachable()
        if (!r.ok) throw Refused(r.status)
        return r.json.obj ?: throw Unreachable()
    }

    private suspend fun <T> quietly(work: suspend () -> T): T? = try {
        work()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null
    }

    companion object {
        const val KEY = "harbor.letterboxd.session.v1"
        const val BRIDGE = "https://api.stremboxd.com"

        private val places = mapOf("watchlist" to 0, "diary" to 1, "liked" to 2, "friends" to 3, "recommended" to 4, "popular" to 5, "top250" to 6)

        private val average = Regex("""(\d+\.\d+)\s*/\s*5""")
        private val yours = Regex("""Your rating:.*?(\d+\.\d+)""")
        private val counted = Regex("""\(([\d.]+)([KM]?)\s*ratings\)""")
        private val filmLink = Regex("""letterboxd\.com/film/([^/"'?\s#]+)""")
        private val memberName = Regex("[A-Za-z0-9_]+")
        private val fullTextPath = Regex("""/s/full-text/[\w:-]+/?""")
        private val article = Regex("""<article\b[^>]*class="[^"]*\bproduction-viewing\b[^"]*"[^>]*>(.*?)</article>""", RegexOption.DOT_MATCHES_ALL)
        private val reviewBody = Regex("""<(\w+)\b[^>]*class="[^"]*\bjs-review-body\b[^"]*"[^>]*>""")
        private val anyBody = Regex("""<(\w+)\b[^>]*class="[^"]*\b(?:js-review-body|body-text)\b[^"]*"[^>]*>""")
        private val avatarLink = Regex("""<a\b[^>]*class="[^"]*\bavatar\b[^"]*"[^>]*>(.*?)</a>""", RegexOption.DOT_MATCHES_ALL)
        private val rating = Regex("""class="[^"]*\binline-rating\b[^"]*"[^>]*>.*?<svg\b[^>]*>""", RegexOption.DOT_MATCHES_ALL)
        private val svg = Regex("""<svg\b[^>]*>""")
        private val displayName = Regex("""<(\w+)\b[^>]*class="[^"]*\bdisplayname\b[^"]*"[^>]*>""")
        private val time = Regex("""<time\b[^>]*>""")
        private val img = Regex("""<img\b[^>]*>""")

        /** A film's own page on letterboxd.com, by its IMDb number. */
        fun page(imdb: String): String = "https://letterboxd.com/imdb/$imdb/"

        internal fun film(streams: List<JsonElement>): LetterboxdFilm {
            val f = LetterboxdFilm()
            for (s in streams.mapNotNull { it.obj }) {
                val url = s["externalUrl"].content ?: ""
                if (s["name"].content == "Letterboxd" || "/action/" !in url && f.page == null) {
                    f.page = url.takeIf { it.isNotBlank() }
                    for (line in (s["description"].content ?: "").split('\n')) {
                        average.find(line)?.let { f.rating = it.groupValues[1].toDoubleOrNull() }
                        if ("✓ Watched" in line) f.watched = true
                        if ("♥ Liked" in line) f.liked = true
                        if ("In Watchlist" in line) f.inWatchlist = true
                        yours.find(line)?.let { f.mine = it.groupValues[1].toDoubleOrNull() }
                        counted.find(line)?.let { m ->
                            val times = when (m.groupValues[2]) { "K" -> 1000.0; "M" -> 1_000_000.0; else -> 1.0 }
                            f.ratings = ((m.groupValues[1].toDoubleOrNull() ?: 0.0) * times).toInt()
                        }
                    }
                }
                if ("/rate/" in url) f.rate = url
                if ("/watched/" in url) f.watch = url
                if ("/liked/" in url) f.like = url
                if ("/watchlist/" in url) f.save = url
            }
            return f
        }

        internal fun reviews(html: String, page: String): List<LetterboxdReview> = article.findAll(html).mapNotNull { match ->
            val a = match.groupValues[1]
            val open = reviewBody.find(a) ?: return@mapNotNull null
            val tag = open.value
            val text = Markup.text(Markup.inside(a, open.range.last + 1, open.groupValues[1]))
            if (text.isEmpty()) return@mapNotNull null
            fun absolute(p: String) = if (p.startsWith("http")) p else "https://letterboxd.com$p"
            val avatar = avatarLink.find(a)
            val stars = rating.find(a)?.let { m -> svg.findAll(m.value).lastOrNull()?.let { Markup.attribute("aria-label", it.value) } }
            val name = displayName.find(a)?.let { Markup.text(Markup.inside(a, it.range.last + 1, it.groupValues[1])) }
            val day = time.find(a)?.let { Markup.attribute("datetime", it.value) }
            LetterboxdReview(
                text = text, author = name ?: "",
                authorPage = avatar?.let { Markup.attribute("href", it.value.takeWhile { c -> c != '>' } + ">") }?.let(::absolute),
                avatar = avatar?.let { img.find(it.groupValues[1]) }?.let { Markup.attribute("src", it.value) }?.let(::absolute),
                stars = stars, language = Markup.attribute("lang", tag), date = day?.let { dateMs(it) }, page = page,
                rest = Markup.attribute("data-full-text-url", tag),
            )
        }.toList()

        internal fun fullText(html: String): String? {
            val open = anyBody.find(html)
            val h = when {
                open != null -> Markup.inside(html, open.range.last + 1, open.groupValues[1])
                "<html" in html || "<div" in html -> return null
                else -> html
            }
            return Markup.text(h).takeIf { it.isNotBlank() }
        }

        /** A moment with its offset (a space may stand for the T), or a day alone, at its start in UTC. */
        private fun dateMs(s: String): Long? =
            runCatching { OffsetDateTime.parse(s.replace(' ', 'T')).toInstant().toEpochMilli() }.getOrNull()
                ?: runCatching { LocalDate.parse(s).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli() }.getOrNull()
    }
}

/** The little of HTML that a page's text needs. */
internal object Markup {
    private val space = Regex("""\s+""")
    private val lineBreak = Regex("""<br\s*/?>""")
    private val paragraphEnd = Regex("""</p>\s*""")
    private val anyTag = Regex("""<[^>]+>""")
    private val blankLines = Regex("\n{3,}")
    private val entity = Regex("""&(#x?)?([0-9A-Za-z]+);""")
    private val named = mapOf(
        "amp" to "&", "lt" to "<", "gt" to ">", "quot" to "\"", "apos" to "'", "nbsp" to "\u00a0", "rsquo" to "’", "lsquo" to "‘",
        "rdquo" to "”", "ldquo" to "“", "hellip" to "…", "mdash" to "—", "ndash" to "–",
    )

    fun attribute(name: String, tag: String): String? {
        val start = " $name=\""
        val at = tag.indexOf(start)
        if (at < 0) return null
        return decoded(tag.substring(at + start.length).takeWhile { it != '"' }).takeIf { it.isNotBlank() }
    }

    /** What stands between an opened tag and its own end. */
    fun inside(html: String, from: Int, tag: String): String {
        var depth = 1
        var at = html.indexOf('<', from)
        while (at >= 0) {
            if (html.startsWith("/$tag>", at + 1)) {
                depth -= 1
                if (depth == 0) return html.substring(from, at)
            } else if (html.startsWith("$tag>", at + 1) || html.startsWith("$tag ", at + 1)) depth += 1
            at = html.indexOf('<', at + 1)
        }
        return html.substring(from)
    }

    /** Words alone, a blank line between paragraphs. */
    fun text(html: String): String {
        val marked = html.replace(space, " ").replace(lineBreak, "\n").replace(paragraphEnd, "\n\n").replace(anyTag, "")
        return decoded(marked).split('\n').joinToString("\n") { it.trim() }.replace(blankLines, "\n\n").trim()
    }

    fun decoded(s: String): String {
        if ('&' !in s) return s
        return entity.replace(s) { m ->
            val kind = m.groupValues[1]
            val v = m.groupValues[2]
            if (kind.isEmpty()) return@replace named[v] ?: m.value
            val code = v.toIntOrNull(if (kind.length == 2) 16 else 10)
            if (code != null && Character.isValidCodePoint(code) && code !in 0xD800..0xDFFF) String(Character.toChars(code)) else m.value
        }
    }
}
