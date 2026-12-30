package app.harbor.core.library

import app.harbor.core.base.readJson
import app.harbor.tv.HttpError
import app.harbor.tv.Meta
import app.harbor.tv.Net
import app.harbor.tv.TitleService
import app.harbor.tv.TrackerSession
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonElement
import okhttp3.Request

private const val CALENDAR_TRAKT_ID = "CQlkYr2ZizfUEaa4MAnW_dGxMbtwG_Vhwbr8UwN66FQ"
private const val CALENDAR_SIMKL_ID = "ab7b56df643be93916033e3d14b8a18ef4a1615fbce7d6fa114382536e46215c"

private suspend fun withHeaders(url: String, headers: Map<String, String>): String = withContext(Dispatchers.IO) {
    val b = Request.Builder().url(url)
    headers.forEach { b.header(it.key, it.value) }
    Net.client.newCall(b.build()).execute().use {
        if (!it.isSuccessful) throw HttpError(it.code)
        it.body!!.string()
    }
}

/**
 * What Trakt and Simkl say comes out (trakt/calendar.ts, simkl/calendar.ts, calendar-sources.ts).
 * Only reads. A session is handed in ready to use; the tokens go in headers and nowhere else.
 */
class TrackerCalendar(
    private val trakt: TrackerSession?,
    private val simkl: TrackerSession?,
    private val version: String = "1",
    private val clock: BrowseClock = BrowseClock(),
    private val get: suspend (String, Map<String, String>) -> String = ::withHeaders,
    private val titles: TitleService = TitleService.shared,
) {
    val hasTrakt: Boolean get() = trakt != null

    private suspend fun json(url: String, headers: Map<String, String> = emptyMap()): JsonElement = readJson(get(url, headers))

    private suspend fun askTrakt(path: String, signedIn: Boolean = true): List<JsonElement> {
        val headers = mutableMapOf("Content-Type" to "application/json", "trakt-api-version" to "2", "trakt-api-key" to CALENDAR_TRAKT_ID)
        if (signedIn) headers["Authorization"] = "Bearer ${(trakt ?: throw HttpError(401)).access}"
        return json("https://api.trakt.tv$path", headers).jList()
    }

    /** The watchlist, to go with the library; none without a sign-in, or when it can't be had. */
    suspend fun traktWatchlist(): List<ReleaseCalendar.Saved> {
        if (!hasTrakt) return emptyList()
        val list = try { askTrakt("/sync/watchlist?sort_by=added&sort_how=desc") } catch (e: CancellationException) { throw e } catch (_: Exception) { emptyList() }
        return list.mapNotNull { r ->
            val movie = r.jAt("type").jText() == "movie"
            if (!movie && r.jAt("type").jText() != "show") return@mapNotNull null
            val t = r.jAt(if (movie) "movie" else "show") ?: return@mapNotNull null
            val id = id(t.jAt("ids"), movie) ?: return@mapNotNull null
            ReleaseCalendar.Saved(id, movie, t.jAt("title").jFull().orEmpty(), r.jAt("listed_at").jFull()?.let(::isoInstant) ?: 0L, false)
        }
    }

    private fun id(ids: JsonElement?, movie: Boolean): String? =
        ids.jAt("imdb").jFull() ?: ids.jAt("tmdb").jInt()?.let { "tmdb:${if (movie) "movie" else "tv"}:$it" }

    private fun release(t: JsonElement, movie: Boolean, date: String, at: Long?): Release? {
        val id = id(t.jAt("ids"), movie) ?: return null
        val name = t.jAt("title").jFull() ?: return null
        val meta = Meta(id = id, type = if (movie) "movie" else "series", name = name, releaseInfo = t.jAt("year").jFull(), imdb_id = id.takeIf { it.startsWith("tt") })
        return Release(meta, date = date, at = at)
    }

    /** The viewer's own shows and films. Trakt looks ahead only, and no further than half a year. */
    suspend fun traktCalendar(year: Int, month: Int): List<Release> {
        if (!hasTrakt) throw HttpError(401)
        val now = clock.wall()
        val ahead = (year - now.year) * 12 + month - now.month
        if (ahead !in 0..6) return emptyList()
        val span = "${clock.utcDate()}/${(ahead + 1) * 31}"
        val prefix = "${pad(year, 4)}-${pad(month, 2)}-"
        val found = ReleaseCalendar.gathered(listOf<suspend () -> List<Release>>(
            {
                askTrakt("/calendars/my/shows/$span").mapNotNull { r ->
                    val whenOut = clock.release(r.jAt("first_aired").jFull()) ?: return@mapNotNull null
                    val e = r.jAt("episode")
                    val s = e.jAt("season").jInt() ?: return@mapNotNull null
                    val n = e.jAt("number").jInt() ?: return@mapNotNull null
                    if (!whenOut.first.startsWith(prefix)) return@mapNotNull null
                    release(r.jAt("show") ?: return@mapNotNull null, false, whenOut.first, whenOut.second)
                        ?.copy(episode = SeasonNumber(s, n), episodeTitle = e.jAt("title").jFull())
                }
            },
            {
                askTrakt("/calendars/my/movies/$span").mapNotNull { r ->
                    val whenOut = clock.release(r.jAt("released").jFull()) ?: return@mapNotNull null
                    if (!whenOut.first.startsWith(prefix)) return@mapNotNull null
                    release(r.jAt("movie") ?: return@mapNotNull null, true, whenOut.first, whenOut.second)
                }
            },
        ))
        return dressed(found)
    }

    suspend fun anticipated(prefix: String): List<Release> {
        fun list(kind: String, date: String): suspend () -> List<Release> = {
            askTrakt("/${kind}s/anticipated?extended=full&limit=100", signedIn = false).mapNotNull { r ->
                val t = r.jAt(kind) ?: return@mapNotNull null
                val d = t.jAt(date).jFull()?.take(10)?.takeIf { it.startsWith(prefix) } ?: return@mapNotNull null
                release(t, kind == "movie", d, null)?.let { it.copy(premiere = kind == "show", title = it.title.copy(description = t.jAt("overview").jFull())) }
            }
        }
        return dressed(ReleaseCalendar.gathered(listOf(list("show", "first_aired"), list("movie", "released"))), anime = false)
    }

    /** With the pictures and the words of its details: Trakt gives none. */
    private suspend fun dressed(list: List<Release>, anime: Boolean = true): List<Release> {
        val gate = Semaphore(6)
        val found = coroutineScope {
            list.map { it.title }.filter { it.id.startsWith("tt") }.distinctBy { it.id }.map { t ->
                async {
                    gate.withPermit {
                        t.id to try { titles.ask("meta/${t.type}/${t.id}.json") { json(it).jObj() }.jAt("meta").jObj() } catch (e: CancellationException) { throw e } catch (_: Exception) { null }
                    }
                }
            }.awaitAll().toMap()
        }
        return list.map { r ->
            val o = found[r.title.id] ?: return@map r
            val poster = o["poster"].jFull() ?: r.episode?.let { e ->
                o["videos"].jList().firstOrNull { it.jAt("season").jInt() == e.season && (it.jAt("episode").jInt() ?: it.jAt("number").jInt()) == e.episode }.jAt("thumbnail").jFull()
            }
            r.copy(
                title = r.title.copy(poster = poster, background = o["background"].jFull(), imdbRating = o["imdbRating"].jFull(), description = o["description"].jFull() ?: r.title.description),
                isAnime = if (anime) ReleaseCalendar.animated(o) else r.isAnime,
            )
        }
    }

    private val app: String get() = "client_id=$CALENDAR_SIMKL_ID&app-name=harbor&app-version=${queryPart(version)}"

    /** What is being watched and planned, for its dates to be looked up. */
    suspend fun simklLists(): List<ReleaseCalendar.Saved> {
        val session = simkl ?: throw HttpError(401)
        val headers = mapOf("simkl-api-key" to CALENDAR_SIMKL_ID, "User-Agent" to "Harbor/$version", "Authorization" to "Bearer ${session.access}")
        fun list(status: String): suspend () -> List<ReleaseCalendar.Saved> = {
            // An empty list comes as `null`.
            val j = json("https://api.simkl.com/sync/all-items/all/$status?extended=full&$app", headers)
            listOf("movies" to "movie", "shows" to "show", "anime" to "show").flatMap { (list, kind) ->
                j.jAt(list).jList().mapNotNull { e ->
                    val t = e.jAt(kind) ?: return@mapNotNull null
                    val ids = t.jAt("ids") ?: return@mapNotNull null
                    val id = id(ids, kind == "movie") ?: ids.jAt("mal").jInt()?.let { "mal:$it" } ?: return@mapNotNull null
                    ReleaseCalendar.Saved(id, kind == "movie", t.jAt("title").jFull().orEmpty(), 0L, false)
                }
            }
        }
        return ReleaseCalendar.gathered(listOf(list("plantowatch"), list("watching")))
    }

    /** Simkl's month of premieres, open to all. */
    suspend fun premieres(year: Int, month: Int): List<Release> {
        fun list(name: String, movie: Boolean, anime: Boolean): suspend () -> List<Release> = {
            val o = json("https://data.simkl.in/calendar/v2/$year/$month/$name.json?$app", mapOf("User-Agent" to "harbor/$version"))
            val shows = checkNotNull(o.jAt("metadata").jObj())
            o.jAt("calendar").jList().mapNotNull { e ->
                val n = e.jAt("simkl_id").jInt() ?: return@mapNotNull null
                val t = shows[n.toString()] ?: return@mapNotNull null
                val title = t.jAt("title").jFull() ?: return@mapNotNull null
                val d = e.jAt("date").jFull()?.take(10)?.takeIf(::isDay) ?: return@mapNotNull null
                val rating = t.jAt("ratings").jAt("simkl").jAt("rating").jDouble() ?: 0.0
                val meta = Meta(
                    id = id(t.jAt("ids"), movie) ?: "simkl:$n", type = if (movie) "movie" else "series", name = title,
                    imdbRating = if (rating > 0) oneDecimal(rating) else null, imdb_id = t.jAt("ids").jAt("imdb").jFull(),
                    poster = t.jAt("poster").jFull()?.let { "https://wsrv.nl/?url=https://simkl.in/posters/${it}_m.webp&q=90" },
                )
                val s = e.jAt("episode").jAt("season").jInt()
                val ep = e.jAt("episode").jAt("episode").jInt()
                Release(meta, episode = if (!movie && s != null && ep != null) SeasonNumber(s, ep) else null, date = d, isAnime = anime)
            }
        }
        return ReleaseCalendar.gathered(listOf(list("tv", movie = false, anime = false), list("anime", movie = false, anime = true), list("movie_release", movie = true, anime = false)))
    }
}
