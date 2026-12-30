package app.harbor.core.titles

import app.harbor.tv.Video
import app.harbor.tv.isoMs
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlin.coroutines.CoroutineContext

/**
 * The order TheTVDB lists a show's episodes in (tvdb-order.ts): as aired, as on the discs, by one count
 * through all seasons, and so on. An episode is named by its aired place, by which it is played.
 */
@Serializable
data class TvdbOrder(
    val kind: Kind,
    val seasons: List<Season>,
    /** Whether the seasons' own names were asked for already. */
    val named: Boolean,
) {
    enum class Kind(val usualName: String) {
        aired("Aired Order"), dvd("DVD Order"), absolute("Absolute Order"), tvdbabsolute("TVDB Absolute Order"), alternate("Alternate Order"), regional("Regional Order");

        /** All episodes in one row. */
        val isOneCount: Boolean get() = this == absolute || this == tvdbabsolute
        val slug: String get() = if (this == aired) "official" else name

        companion object {
            fun setting(s: String): Kind? = entries.firstOrNull { it.name == if (s == "official") "aired" else s }
        }
    }

    @Serializable
    data class Episode(val id: Int, val season: Int, val episode: Int, val note: EpisodeNote, /** Its number through the whole show. */ val absolute: Int? = null)

    @Serializable
    data class Season(val number: Int, val name: String, val episodes: List<Episode>) {
        val isGeneric: Boolean get() = name == "All Episodes" || isGenericSeason(name, number)

        /** When it began and ended. */
        val dates: Pair<String, String>?
            get() {
                val d = episodes.mapNotNull { it.note.aired }
                return if (d.isEmpty()) null else d.min() to d.max()
            }
    }

    /**
     * Of an anime entry's show, the seasons it has episodes of, and the others under `rest`, by
     * their own numbers. Null where it has none.
     */
    fun of(videos: List<Video>, rest: String): TvdbOrder? {
        val places = videos.mapNotNull { it.place }.toSet()
        val has = mutableSetOf<SeasonEpisode>()
        var out = seasons.mapNotNull { s ->
            val own = s.episodes.filter { e -> SeasonEpisode(e.season, e.episode).let { at -> (at in places).also { if (it) has.add(at) } } }
            if (own.isEmpty()) null else s.copy(episodes = own)
        }
        if (out.isEmpty()) return null
        val left = videos.filter { v -> v.place.let { it == null || it !in has } }
        if (left.isNotEmpty()) out = out + Season(REST, rest, left.map { Episode(0, it.season, it.episode, EpisodeNote(aired = it.released?.take(10))) })
        return copy(seasons = out)
    }

    companion object {
        /** The number of the group that holds what TheTVDB hasn't got. */
        const val REST = -1
    }
}

/** TheTVDB, with the profile's own key or, without one, through Harbor's service. */
class Tvdb(
    key: String?,
    service: String,
    private val kept: TitleStore,
    private val send: Send = netSend,
    private val clock: () -> Long = System::currentTimeMillis,
    private val pause: suspend () -> Unit = { delay(350) },
    /** Where the long lists are gone through. */
    private val work: CoroutineContext = Dispatchers.Default,
) {
    private val key = key?.trim()?.ifEmpty { null }
    val hasKey: Boolean get() = key != null
    private val base = if (this.key != null) "https://api4.thetvdb.com/v4" else "$service/api/tvdb/v4"
    @Volatile private var token: Pair<String, Long>? = null
    private val signingIn = Mutex()
    /** How often it was tried, so that those who waited for one that failed don't each try again. */
    @Volatile private var tries = 0
    private val answers = java.util.concurrent.ConcurrentHashMap<String, Pair<Long, JsonElement>>()

    @Serializable
    private data class Stored(val at: Long, val until: Long, val order: TvdbOrder)

    private data class Row(val id: Int, val number: Int, val season: Int, val absolute: Int?, val note: EpisodeNote)

    private fun held(): String? = token?.takeIf { clock() - it.second < 23 * 3_600_000 }?.first

    private suspend fun enter(key: String): String? {
        held()?.let { return it }
        val before = tries
        return signingIn.withLock { held() ?: if (tries != before) null else signIn(key).also { tries++ } }
    }

    private suspend fun signIn(key: String): String? {
        val r = send(HttpAsk("POST", "$base/login", mapOf("Content-Type" to "application/json", "Accept" to "application/json"), buildJsonObject { put("apikey", key) }.toString()))
        val t = r?.takeIf { it.ok }?.json["data"]["token"].content ?: return null
        token = t to clock()
        return t
    }

    private suspend fun get(path: String): JsonElement? {
        answers[path]?.let { if (clock() - it.first < 600_000) return it.second }
        for (attempt in 0..1) {
            val headers = mutableMapOf("Accept" to "application/json")
            var t: String? = null
            if (key != null) {
                t = enter(key) ?: return null
                headers["Authorization"] = "Bearer $t"
            }
            val r = send(HttpAsk("GET", base + path, headers))
            if (r?.status == 401 && t != null) {
                if (token?.first == t) token = null
                continue
            }
            if (r == null || r.status >= 500) {
                if (attempt == 0) pause()
                continue
            }
            val data = r.takeIf { it.ok }?.json["data"]
            if (data == null || data is JsonNull) return null
            if (answers.size > 60) answers.clear()
            answers[path] = clock() to data
            return data
        }
        return null
    }

    /** Its number for a show, by the one IMDb or TMDB has. */
    suspend fun series(remote: String): Int? {
        if (!Regex("\\w+").matches(remote)) return null
        val hits = get("/search/remoteid/$remote").list
        val h = hits.firstOrNull { it["series"]["id"].int != null } ?: hits.firstOrNull { it["type"].text == "series" } ?: hits.firstOrNull()
        return (h["series"]["id"].int ?: h["tvdb_id"].int)?.takeIf { it > 0 }
    }

    private suspend fun about(series: Int): List<JsonObject> = get("/series/$series/extended?short=true").objects("seasons")

    /** The orders it has the show in, under its own names for them. */
    suspend fun kinds(remote: String): List<Pair<TvdbOrder.Kind, String>> = withContext(work) {
        val id = series(remote) ?: return@withContext emptyList()
        val names = mutableMapOf<TvdbOrder.Kind, String>()
        for (s in about(id)) {
            val k = s["type"]["type"].content?.let { TvdbOrder.Kind.setting(it) } ?: continue
            names.putIfAbsent(k, s["type"]["name"].content ?: k.usualName)
        }
        if (TvdbOrder.Kind.absolute in names) names[TvdbOrder.Kind.tvdbabsolute] = TvdbOrder.Kind.tvdbabsolute.usualName
        TvdbOrder.Kind.entries.mapNotNull { k -> names[k]?.let { k to it } }
    }

    /** The seasons' posters and wide pictures, all from the show's one list of artwork. */
    suspend fun looks(remote: String, kind: TvdbOrder.Kind, language: String): Map<Int, SeasonLook> = withContext(work) {
        val show = series(remote)?.let { get("/series/$it/extended") } ?: return@withContext emptyMap()
        val art = show.objects("artworks")
        val out = mutableMapOf<Int, SeasonLook>()
        for (s in show.objects("seasons")) {
            if (s["type"]["type"].content != kind.slug) continue
            val n = s["number"].int ?: continue
            val id = s["id"].int ?: continue
            val own = art.filter { it["seasonId"].int == id }
            out[n] = SeasonLook(poster(own, s["image"], language), backdrop(own))
        }
        out
    }

    /** What it says of a season, in the language or in English. */
    suspend fun story(remote: String, kind: TvdbOrder.Kind, season: Int, code: String): SeasonStory? {
        val wanted = language(code)
        val base = if (wanted == "eng") "en" else code.lowercase().substringBefore('-')
        val id = series(remote) ?: return null
        fun find(data: JsonElement?) = data.objects("seasons").firstOrNull { it["type"]["type"].content == kind.slug && it["number"].int == season }
        if (hasKey) {
            val sid = find(get("/series/$id/extended?short=true"))?.get("id").int ?: return null
            val mine = if (wanted == "eng") null else get("/seasons/$sid/translations/$wanted")
            val english = SeasonStory.of(get("/seasons/$sid/translations/eng")["overview"].content, "en")
            val own = SeasonStory.of(mine["overview"].content, base)
            return if (own != null && own.text != english?.text) own else english
        }
        val tries = if (wanted == "eng") listOf("eng" to "en") else listOf(wanted to base, "eng" to "en")
        for ((l, name) in tries) {
            val s = find(get("/series/$id/extended?short=true&overviewLang=$l")) ?: continue
            // Without a translation it answers with the original. Several languages can stand in one entry.
            val has = s["overviewTranslations"]?.let { all -> all.list.flatMap { it.content.orEmpty().split(",").map(String::trim) } }
            if (has != null && l !in has) continue
            val story = SeasonStory.of(s["overview"].content, name)
            if (story != null && (name != "en" || isReadable(story.text))) return story
        }
        return null
    }

    /** All pages of it, or null: a part of a list would put episodes in wrong places. */
    private suspend fun rows(series: Int, slug: String, language: String? = null): List<Row>? {
        val out = mutableListOf<Row>()
        for (page in 0 until 20) {
            val all = get("/series/$series/episodes/$slug${language?.let { "/$it" }.orEmpty()}?page=$page")["episodes"] as? kotlinx.serialization.json.JsonArray ?: return null
            for (e in all.mapNotNull { it.obj }) {
                val id = e["id"].int ?: continue
                val n = e["number"].int ?: continue
                out.add(Row(id, n, e["seasonNumber"].int ?: 0, e["absoluteNumber"].int?.takeIf { it > 0 }, EpisodeNote(e["name"].content, e["overview"].content, picture(e["image"]), e["aired"].content, e["runtime"].int)))
            }
            if (all.size < 500) return out
        }
        return null
    }

    /** The show in an order, from what is kept or asked for anew; null where TheTVDB hasn't got it so. */
    suspend fun order(remote: String, kind: TvdbOrder.Kind, language: String): TvdbOrder? = withContext(work) {
        val id = series(remote) ?: return@withContext null
        val place = "$id.${kind.name}.$language"
        kept.get(place)?.let { runCatching { Json.decodeFromString<Stored>(it) }.getOrNull() }
            ?.let { if (clock() < it.until && it.at <= clock()) return@withContext it.order }
        build(id, kind, language)?.also { keep(it, place) }
    }

    /** The same with the seasons' names in English, which take a request each. */
    suspend fun named(order: TvdbOrder, remote: String, language: String): TvdbOrder = withContext(work) {
        if (order.named) return@withContext order
        val id = series(remote) ?: return@withContext order
        val all = about(id).filter { it["type"]["type"].content == order.kind.slug && (it["number"].int ?: -1) >= 0 }
        val names = all.chunked(4).flatMap { part ->
            coroutineScope {
                part.map { s ->
                    async {
                        val n = s["number"].int ?: return@async null
                        val sid = s["id"].int ?: return@async null
                        get("/seasons/$sid/translations/eng")["name"].content?.trim()?.takeIf(::isReadable)?.let { n to it }
                    }
                }.awaitAll()
            }
        }.filterNotNull().toMap()
        val out = order.copy(named = true, seasons = order.seasons.map { s -> names[s.number]?.takeUnless { isGenericSeason(it, s.number) }?.let { s.copy(name = it) } ?: s })
        keep(out, "$id.${order.kind.name}.$language")
        out
    }

    /** Three days, or six hours while an episode that is out has no name yet, or one is about to be. */
    private fun keep(o: TvdbOrder, place: String) {
        val now = clock()
        val day = 86_400_000L
        val restless = o.seasons.flatMap { it.episodes }.any { e ->
            val at = e.note.aired?.let { isoMs("${it.take(10)}T00:00:00Z") }?.takeIf { it > 0 } ?: return@any false
            at > now - 14 * day && at < now + 14 * day || at <= now && (e.note.name?.let(::isPlaceholder) ?: true)
        }
        kept.set(place, Json.encodeToString(Stored(now, now + if (restless) day / 4 else 3 * day, o)))
    }

    private suspend fun build(series: Int, kind: TvdbOrder.Kind, language: String): TvdbOrder? = coroutineScope {
        val slug = when (kind) {
            TvdbOrder.Kind.aired, TvdbOrder.Kind.absolute -> "default"
            TvdbOrder.Kind.tvdbabsolute -> "absolute"
            else -> kind.name
        }
        val one = kind.isOneCount
        val tongue = language.takeIf { it != "eng" }
        val usual = async { rows(series, "default") }
        val theirs = async { if (slug == "default") null else rows(series, slug) }
        val english = async { rows(series, slug, "eng") }
        val mine = async { tongue?.let { rows(series, slug, it) } }
        val infos = async { if (one) emptyList() else about(series) }
        val aired = usual.await() ?: return@coroutineScope null
        val listed = (if (slug == "default") aired else theirs.await())?.takeIf { it.isNotEmpty() } ?: return@coroutineScope null
        val inEnglish = english.await().orEmpty().associate { it.id to it.note }
        val inMine = mine.await().orEmpty().associate { it.id to it.note }
        // An episode is played by where it aired, whatever place it has in this order.
        val place = aired.filter { it.season >= 1 }.associate { it.id to (it.season to it.number) }
        val groups = LinkedHashMap<Int, MutableList<Pair<TvdbOrder.Episode, Pair<Int, Int>>>>()
        for (r in listed.distinctBy { it.id }) {
            val at = place[r.id] ?: (r.season to r.number)
            if (kind == TvdbOrder.Kind.absolute && at.first < 1) continue
            val note = r.note.copy(
                name = firstWords(listOf(inMine[r.id]?.name, inEnglish[r.id]?.name, r.note.name)),
                overview = firstWords(listOf(inMine[r.id]?.overview, inEnglish[r.id]?.overview, r.note.overview)),
            )
            val g = if (one) 1 else r.season
            groups.getOrPut(g) { mutableListOf() }.add(TvdbOrder.Episode(r.id, at.first, at.second, note, r.absolute) to (r.season to r.number))
        }
        if (groups.isEmpty()) return@coroutineScope null
        // Where two would be the same episode, as in a part shown twice, they go by their place here.
        for (all in groups.values) {
            if (all.map { it.first.season to it.first.episode }.toSet().size < all.size && all.map { it.second }.toSet().size == all.size) {
                all.replaceAll { it.first.copy(season = it.second.first, episode = it.second.second) to it.second }
            }
        }
        if (kind == TvdbOrder.Kind.absolute) groups[1]?.sortWith(compareBy({ it.first.season }, { it.first.episode }))
        val names = mutableMapOf<Int, String>()
        for (s in infos.await()) {
            if (s["type"]["type"].content != kind.slug) continue
            val n = s["number"].int?.takeIf { it >= 0 } ?: continue
            s["name"].content?.trim()?.takeIf(::isReadable)?.let { names[n] = it }
        }
        // Specials last.
        val numbers = groups.keys.sortedWith(compareBy({ it <= 0 }, { it }))
        TvdbOrder(kind, numbers.map { n ->
            TvdbOrder.Season(n, if (one) "All Episodes" else names[n] ?: if (n == 0) "Specials" else "Season $n", groups.getValue(n).map { it.first })
        }, named = one)
    }

    companion object {
        internal fun picture(v: JsonElement?): String? =
            v.content?.let { if (it.startsWith("http")) it else "https://artworks.thetvdb.com${if (it.startsWith("/")) "" else "/"}$it" }

        /** No Japanese, Chinese or Korean, which most can't read as a season's name. */
        fun isReadable(s: String): Boolean = s.none { it in '぀'..'ヿ' || it in '㐀'..'鿿' || it in '가'..'힯' }

        /** "TBA" and its like, which stand in until there is a name. */
        private fun isPlaceholder(s: String) =
            Regex("^(tba|tbd|tbc|n/?a|unknown|to be announced|to be determined)\\b", RegexOption.IGNORE_CASE).containsMatchIn(s.trim())

        /** The first that says something; what stands in for one only where nothing does. */
        private fun firstWords(all: List<String?>): String? {
            val some = all.mapNotNull { it?.trim()?.ifEmpty { null } }
            return some.firstOrNull { !isPlaceholder(it) } ?: some.firstOrNull()
        }

        /** The best in the language, in English, without words on it, or of no language; then the season's own picture. */
        internal fun poster(art: List<JsonObject>, own: JsonElement?, language: String): String? {
            val other = Regex("/(?:backgrounds|fanart|icons|clearlogos?)/", RegexOption.IGNORE_CASE)
            fun upright(image: JsonElement?, w: Double = 0.0, h: Double = 0.0): String? =
                picture(image)?.takeIf { !other.containsMatchIn(it) && !(w > 0 && h > 0 && w >= h) }
            val all = art.mapNotNull { a ->
                if (a["type"].int != 7) null else upright(a["image"], a["width"].num ?: 0.0, a["height"].num ?: 0.0)?.let { a to it }
            }.sortedByDescending { it.first["score"].num ?: 0.0 }
            fun of(code: String) = all.firstOrNull { it.first["language"].content.orEmpty().lowercase() == code }?.second
            return of(language) ?: of("eng") ?: all.firstOrNull { it.first["includesText"].bool == false }?.second ?: of("") ?: upright(own) ?: all.firstOrNull()?.second
        }

        /** Posters, icons and banners stay out: only what is about as wide as a screen. */
        internal fun backdrop(art: List<JsonObject>): String? = art.filter { a ->
            val w = a["width"].num
            val h = a["height"].num
            w != null && h != null && h > 0 && picture(a["image"]) != null && w / h in 1.4..2.0
        }.sortedByDescending { it["score"].num ?: 0.0 }.firstOrNull()?.let { picture(it["image"]) }

        private val languages = "en eng es spa fr fra de deu it ita ja jpn ko kor ru rus pt por zh zho ar ara nl nld pl pol tr tur sv swe da dan fi fin no nor cs ces hu hun el ell he heb th tha vi vie id ind uk ukr ro ron hi hin"
            .split(" ").chunked(2).associate { it[0] to it[1] }

        /** TheTVDB's letters for a language. */
        fun language(code: String): String = languages[code.lowercase().substringBefore('-')] ?: "eng"
    }
}
