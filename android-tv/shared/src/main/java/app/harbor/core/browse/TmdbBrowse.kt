package app.harbor.core.browse

import app.harbor.tv.metaOf
import app.harbor.tv.Meta
import app.harbor.tv.Parser
import app.harbor.tv.TitleService
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import java.net.URLEncoder
import java.util.Locale

/** What a profile's settings say about browsing (settings/defaults.ts). */
data class BrowseOptions(
    val region: String = "US",
    /** TMDB's language tag ("fr-FR"); empty for TMDB's own default. */
    val language: String = "",
    /** Off, titles keep their original names. */
    val translateTitles: Boolean = true,
    /** `hideContent.anime`: no Japanese animation outside the Anime page. */
    val hideAnime: Boolean = false,
    /** `hideContent.adult`: on unless switched off. */
    val hideAdult: Boolean = true,
    /** `animeExcludeOrigins`: countries kept out of the Anime page's big picture ("CN"). */
    val hiddenOrigins: Set<String> = emptySet(),
    /** `animeHideWatchedPicks`: what was watched stays out of it too. */
    val hideWatchedAnime: Boolean = true,
    /** The streaming services ticked in Settings, by the Mac's names ("netflix"). */
    val services: List<String> = emptyList(),
    /** `feedLocaleBias`: titles in the profile's languages come first on Discover. */
    val localeBias: Boolean = true,
    /** Those languages: "en", "fr". */
    val languages: Set<String> = setOf("en"),
    /** `translateDescriptions`: off, stories stay in English. */
    val translateOverviews: Boolean = true,
    val animeNaming: AnimeNaming = AnimeNaming.ENGLISH,
    /** `tmdbImageLangs` */
    val art: ArtLanguages = ArtLanguages(),
    /** `homeLanguages`: the only ones Home shows, by their two letters; none for all. */
    val homeLanguages: Set<String> = emptySet(),
) {
    /** The language asked for is another than TMDB's own. */
    val translates: Boolean get() = language.lowercase().substringBefore("-").let { it.isNotEmpty() && it != "en" }

    companion object {
        fun from(s: JsonObject?): BrowseOptions {
            if (s == null) return BrowseOptions()
            val region = s.content("region")?.uppercase() ?: "US"
            val language = s.content("tmdbLanguage")?.trim().orEmpty()
            val hide = s.obj("hideContent")
            var languages = (s.strings("preferredLanguages").orEmpty().mapNotNull(::code) +
                listOfNotNull(code(language.substringBefore("-")))).toSet()
            if (languages.isEmpty()) languages = setOfNotNull(regionLanguage[region])
            return BrowseOptions(
                region = region,
                language = language,
                translateTitles = s.bool("translateTitles") ?: true,
                hideAnime = hide?.bool("anime") ?: false,
                hideAdult = hide?.bool("adult") ?: true,
                hiddenOrigins = s.strings("animeExcludeOrigins").orEmpty().toSet(),
                hideWatchedAnime = s.bool("animeHideWatchedPicks") ?: true,
                services = StreamingService.ticked(s.obj("streaming")).map { it.key },
                localeBias = s.bool("feedLocaleBias") ?: true,
                languages = languages,
                translateOverviews = s.bool("translateDescriptions") ?: true,
                animeNaming = AnimeNaming.named(s.str("animeTitleLanguage")) ?: AnimeNaming.ENGLISH,
                art = ArtLanguages.of(s.strings("tmdbImageLangs").orEmpty(), language),
                homeLanguages = s.strings("homeLanguages").orEmpty().toSet(),
            )
        }

        /** feed/locale.ts `toCode`: a language by its name or its two letters. */
        fun code(name: String): String? {
            val v = name.trim().lowercase()
            return if (v.length == 2 && v.all { it in 'a'..'z' }) v else names[v]
        }

        private val names = mapOf(
            "english" to "en", "spanish" to "es", "french" to "fr", "german" to "de", "italian" to "it", "portuguese" to "pt",
            "japanese" to "ja", "korean" to "ko", "chinese" to "zh", "mandarin" to "zh", "cantonese" to "zh", "hindi" to "hi",
            "tamil" to "ta", "telugu" to "te", "arabic" to "ar", "russian" to "ru", "swedish" to "sv", "danish" to "da",
            "norwegian" to "no", "dutch" to "nl", "polish" to "pl", "turkish" to "tr", "thai" to "th", "indonesian" to "id",
            "vietnamese" to "vi", "hebrew" to "he", "greek" to "el", "finnish" to "fi", "czech" to "cs", "hungarian" to "hu",
            "romanian" to "ro", "ukrainian" to "uk", "filipino" to "tl", "tagalog" to "tl", "malay" to "ms",
        )
        private val regionLanguage = mapOf(
            "US" to "en", "GB" to "en", "CA" to "en", "AU" to "en", "NZ" to "en", "IE" to "en", "ES" to "es", "MX" to "es",
            "AR" to "es", "CO" to "es", "CL" to "es", "PE" to "es", "FR" to "fr", "BE" to "fr", "DE" to "de", "AT" to "de",
            "IT" to "it", "BR" to "pt", "PT" to "pt", "JP" to "ja", "KR" to "ko", "CN" to "zh", "TW" to "zh", "HK" to "zh",
            "IN" to "hi", "RU" to "ru", "SE" to "sv", "DK" to "da", "NO" to "no", "NL" to "nl", "PL" to "pl", "TR" to "tr",
        )
    }
}

/** Why a page has nothing to show. */
sealed class BrowseFailure : Exception() {
    /** The page needs a TMDB key and the profile has none. */
    data object NoKey : BrowseFailure()
    /** Nothing answered. */
    data object Unreachable : BrowseFailure()
    /** It answered, and not with a list: the status (401 is a refused key). */
    data class Refused(val status: Int) : BrowseFailure()

    companion object {
        fun of(e: Throwable): BrowseFailure = e as? BrowseFailure ?: Unreachable
    }
}

/** A title from one of TMDB's lists: the card, and what a page sorts or filters it by. */
data class BrowseTitle(
    val meta: Meta,
    /** "movie" or "tv" */
    val kind: String,
    val number: Int,
    val releaseDate: String? = null,
    val popularity: Double = 0.0,
    val votes: Int = 0,
    val score: Double = 0.0,
    val genreIds: List<Int> = emptyList(),
    val language: String? = null,
    val countries: List<String> = emptyList(),
    val adult: Boolean = false,
) {
    /** tmdb-meta-mappers.ts `isAnimeItem`: Japanese animation. */
    val isAnime: Boolean get() = 16 in genreIds && (language == "ja" || "JP" in countries)

    companion object {
        /** `english` stands in for a name TMDB had no translation of, `story` for an overview that stays in English. */
        fun read(e: JsonElement, kind: String, options: BrowseOptions, english: String? = null, story: String? = null): BrowseTitle? {
            val o = e.obj() ?: return null
            var m = titleMeta(o, kind) ?: return null
            val number = o.int("id") ?: return null
            val releaseDate = o.content(if (kind == "movie") "release_date" else "first_air_date")
            val genreIds = o.arr("genre_ids")?.mapNotNull { it.text()?.toIntOrNull() }.orEmpty()
            val language = o.content("original_language")
            val countries = o.strings("origin_country").orEmpty()
            val original = o.content(if (kind == "movie") "original_title" else "original_name")
            val anime = 16 in genreIds && (language == "ja" || "JP" in countries)
            if (options.translateTitles) {
                if (english != null && untranslated(o, kind, options)) m = m.copy(name = english)
            } else if (!anime && original != null) m = m.copy(name = original)
            else if (anime && options.translates && english != null) m = m.copy(name = english)
            if (options.translates && story != null && (!options.translateOverviews || m.description == null)) m = m.copy(description = story)
            m = m.copy(genres = Genres.names(genreIds, kind))
            return BrowseTitle(
                m, kind, number, releaseDate, o.num("popularity") ?: 0.0, o.int("vote_count") ?: 0,
                o.num("vote_average") ?: 0.0, genreIds, language, countries, o.bool("adult") ?: false,
            )
        }

        /**
         * tmdb-title-fallback.ts `shouldUseEnglishTitle`: TMDB gives the original name where it has no
         * translation, so only a name that still equals it shows that one is missing.
         */
        fun untranslated(o: JsonObject, kind: String, options: BrowseOptions): Boolean {
            val target = options.language.lowercase().substringBefore("-")
            if (!options.translateTitles || target.isEmpty() || target == "en") return false
            val name = o.content(if (kind == "movie") "title" else "name")?.trim() ?: return false
            val original = o.content(if (kind == "movie") "original_title" else "original_name")?.trim() ?: return false
            val from = o.content("original_language")?.lowercase() ?: return false
            return name == original && from != "en" && from != target
        }
    }
}

/** A picture of TMDB's in one of its widths: "w342". */
fun tmdbImage(path: String, width: String): String = "https://image.tmdb.org/t/p/$width$path"

/** A title from one of TMDB's lists, as a card that opens its page; `kind` is "movie" or "tv". */
fun titleMeta(r: JsonObject, kind: String): Meta? {
    val id = r.content("id") ?: return null
    val name = r.content("title") ?: r.content("name") ?: return null
    val vote = r.num("vote_average") ?: 0.0
    return Meta(
        id = "tmdb:$kind:$id", type = if (kind == "movie") "movie" else "series", name = name,
        poster = r.content("poster_path")?.let { tmdbImage(it, "w342") },
        background = r.content("backdrop_path")?.let { tmdbImage(it, "w780") },
        description = r.content("overview"),
        releaseInfo = (r.content("release_date") ?: r.content("first_air_date"))?.take(4),
        imdbRating = if (vote > 0) String.format(Locale.ROOT, "%.1f", vote) else null,
        released = r.content("release_date") ?: r.content("first_air_date"),
    )
}

/** As in an address's query: a space is `+`. */
fun formEncoded(s: String): String = URLEncoder.encode(s, "UTF-8")

/**
 * TMDB's lists for the pages that browse (tmdb-client.ts, tmdb-catalogs.ts): six requests at a
 * time, a busy server asked again, a public list kept for five minutes. One is made for a
 * profile, with its key and settings. The key is in the address, so no error carries that out.
 */
class TmdbBrowse(
    key: String?,
    val options: BrowseOptions = BrowseOptions(),
    val clock: BrowseClock = BrowseClock(),
    private val fetch: Fetch = NetFetch,
    private val sleep: suspend (Long) -> Unit = { delay(it) },
) {
    private val key = key?.takeIf { it.isNotBlank() }
    private val gate = Semaphore(6)
    private val lock = Any()
    private val kept = LinkedHashMap<String, Pair<Long, JsonObject>>()
    private val asking = HashMap<String, CompletableDeferred<JsonObject>>()

    val hasKey: Boolean get() = key != null

    /** The same key and settings, with no anime in any list. */
    val withoutAnime: TmdbBrowse get() = TmdbBrowse(key, options.copy(hideAnime = true), clock, fetch, sleep)

    /** An answer whole. The extra parameters are sent in the order of their names. */
    suspend fun get(path: String, params: Map<String, String> = emptyMap()): JsonObject {
        val key = key ?: throw BrowseFailure.NoKey
        val all = params.toMutableMap()
        if ("language" !in all && options.language.isNotEmpty()) all["language"] = options.language
        val query = all.toSortedMap().entries.joinToString("") { "&${it.key}=${formEncoded(it.value)}" }
        val url = "https://api.themoviedb.org/3/$path?api_key=$key$query"
        if (!isList(path)) return ask(url)
        while (true) {
            val mine = CompletableDeferred<JsonObject>()
            val other = synchronized(lock) {
                kept[url]?.let { (until, page) -> if (until > clock.now()) return page else kept.remove(url) }
                asking[url] ?: run { asking[url] = mine; null }
            }
            if (other != null) {
                // Whoever asked first may have been stopped: then this one asks.
                try {
                    return other.await()
                } catch (e: CancellationException) {
                    kotlin.coroutines.coroutineContext[kotlinx.coroutines.Job]?.let { if (!it.isActive) throw e }
                    continue
                }
            }
            try {
                val page = ask(url)
                synchronized(lock) {
                    kept[url] = (clock.now() + KEPT_FOR) to page
                    if (kept.size > MOST_KEPT) kept.remove(kept.keys.first())
                }
                mine.complete(page)
                return page
            } catch (e: Throwable) {
                mine.completeExceptionally(e)
                throw e
            } finally {
                synchronized(lock) { asking.remove(url) }
            }
        }
    }

    /** The lists kept so far go: whoever asks for a page anew wants TMDB's answer of now. */
    fun forget() = synchronized(lock) { kept.clear() }

    private suspend fun ask(url: String): JsonObject {
        var last: BrowseFailure = BrowseFailure.Unreachable
        for (attempt in 0 until 4) {
            val answer = try {
                gate.withPermit { fetch.get(url, mapOf("Accept" to "application/json")) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                throw BrowseFailure.Unreachable
            }
            if (answer.status == 429 || answer.status in 500..599) {
                last = BrowseFailure.Refused(answer.status)
                if (attempt < 3) sleep(minOf(2000L, 250L shl attempt))
                continue
            }
            val o = answer.json?.obj()
            if (!answer.ok || o == null) throw BrowseFailure.Refused(answer.status)
            return o
        }
        throw last
    }

    /** Only the public lists are kept, never a search (tmdb-catalog-cache.ts). */
    private fun isList(path: String): Boolean {
        val p = path.split('/').filter { it.isNotEmpty() }
        return when (p.size) {
            2 -> p[0] == "discover" || (p[0] in listOf("movie", "tv") && p[1] in listOf("popular", "top_rated", "now_playing", "upcoming", "on_the_air", "airing_today"))
            3 -> p[0] == "trending"
            else -> false
        }
    }

    /** One page of a list, in the profile's language. Titles without a poster stay in: the page decides. */
    suspend fun titles(path: String, kind: String, params: Map<String, String> = emptyMap()): List<BrowseTitle> {
        val p = if (!options.translateTitles && !options.translateOverviews) params + ("language" to "en-US") else params
        return read(get(path, p).arr("results").orEmpty(), path, { kind }, p)
    }

    /** The results as titles, with the English name where TMDB had no translation. */
    suspend fun read(
        results: List<JsonElement>, path: String, kind: (JsonElement) -> String?, params: Map<String, String>, list: String = "results",
    ): List<BrowseTitle> {
        val english = HashMap<String, String>()
        val stories = HashMap<String, String>()
        val translated = options.translates && params["language"] != "en-US"
        // Where one of the two stays in English, that one comes from the English list.
        if ((translated && !(options.translateTitles && options.translateOverviews)) ||
            results.any { e -> val k = kind(e); val o = e.obj(); k != null && o != null && BrowseTitle.untranslated(o, k, options) }
        ) {
            val other = try {
                get(path, params + ("language" to "en-US")).arr(list)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                null
            }
            for (e in other.orEmpty()) {
                val o = e.obj() ?: continue
                val id = o["id"].text() ?: continue
                val name = o.content("title") ?: o.content("name") ?: continue
                english[id] = name.trim()
                o.content("overview")?.let { stories[id] = it }
            }
        }
        return results.mapNotNull { e ->
            val k = kind(e) ?: return@mapNotNull null
            val id = e.obj()?.get("id").text()
            BrowseTitle.read(e, k, options, id?.let { english[it] }, id?.let { stories[it] })
        }.filterNot { options.hideAnime && it.isAnime }
    }

    suspend fun discover(kind: String, params: Map<String, String>, page: Int = 1): List<BrowseTitle> =
        titles("discover/$kind", kind, params + ("page" to page.toString()))

    suspend fun trending(kind: String, page: Int = 1, today: Boolean = false): List<BrowseTitle> =
        titles("trending/$kind/${if (today) "day" else "week"}", kind, mapOf("page" to page.toString()))

    /** `now_playing` is asked as the Mac asks it: in cinemas in this region, not only TMDB's own list. */
    suspend fun movies(list: String, region: String? = null, page: Int = 1): List<BrowseTitle> {
        val where = region ?: options.region
        if (list == "now_playing") {
            return discover(
                "movie",
                mapOf(
                    "region" to where, "with_release_type" to "3", "release_date.gte" to clock.utcDate(-75),
                    "release_date.lte" to clock.utcDate(7), "with_runtime.gte" to "60", "sort_by" to "popularity.desc",
                ),
                page,
            )
        }
        return titles("movie/$list", "movie", mapOf("region" to where, "page" to page.toString()))
    }

    suspend fun shows(list: String, page: Int = 1): List<BrowseTitle> = titles("tv/$list", "tv", mapOf("page" to page.toString()))

    private companion object {
        const val KEPT_FOR = 5 * 60_000L
        const val MOST_KEPT = 128
    }
}

/** Harbor's own top lists and Cinemeta's behind them, for a profile without a TMDB key. */
class CinemetaBrowse(
    private val fetch: Fetch = NetFetch, private val titles: TitleService = TitleService.over(fetch), private val now: () -> Long = System::currentTimeMillis,
) {
    private class Asked { val turn = Mutex(); @Volatile var at = Long.MIN_VALUE; var said: Result<List<Meta>>? = null }
    private val asked = HashMap<String, Asked>()

    /** `type` is "movie" or "series". */
    suspend fun top(type: String, genre: String? = null, skip: Int = 0): List<Meta> {
        val extra = listOfNotNull(genre?.let { "genre=${pathEncoded(it)}" }, skip.takeIf { it > 0 }?.let { "skip=$it" }).joinToString("&")
        return once(type, if (extra.isEmpty()) "top" else "top/$extra")
    }

    /** Home's rows and its big picture take the same lists as they load: each is asked for once, and what came of it is shared. */
    private suspend fun once(type: String, id: String): List<Meta> {
        val from = now()
        val a = synchronized(asked) {
            asked.values.removeAll { !it.turn.isLocked && it.at != Long.MIN_VALUE && from - it.at >= FRESH }
            asked.getOrPut("$type/$id") { Asked() }
        }
        return a.turn.withLock {
            val said = a.said?.takeIf { a.at >= from || it.isSuccess && from - a.at < FRESH } ?: try {
                Result.success(catalog(type, id))
            } catch (e: BrowseFailure) {
                Result.failure(e)
            }.also { a.said = it; a.at = now() }
            said.getOrThrow()
        }
    }

    suspend fun search(type: String, query: String): List<Meta> = catalog(type, "top/search=" + pathEncoded(query))

    private fun pathEncoded(s: String) = formEncoded(s).replace("+", "%20")

    private suspend fun catalog(type: String, id: String): List<Meta> {
        val said = titles.ask("catalog/$type/$id.json") { url ->
            val answer = try {
                fetch.get(url)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                throw BrowseFailure.Unreachable
            }
            if (!answer.ok) throw BrowseFailure.Refused(answer.status)
            answer.json?.obj() ?: throw BrowseFailure.Unreachable
        }
        val metas = said.arr("metas") ?: throw BrowseFailure.Unreachable
        return metas.mapNotNull(::metaOf).filter { it.id.isNotEmpty() }
    }

    private companion object { const val FRESH = 30_000L }
}
