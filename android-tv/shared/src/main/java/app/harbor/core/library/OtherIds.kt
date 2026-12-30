package app.harbor.core.library

import app.harbor.core.base.readJson
import app.harbor.core.home.quietly
import app.harbor.core.titles.Send
import app.harbor.core.titles.netSend
import app.harbor.core.titles.post
import app.harbor.tv.Anime
import app.harbor.tv.Meta
import app.harbor.tv.Net
import app.harbor.tv.Tmdb
import app.harbor.tv.TmdbCollection
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.json.JsonElement

/** The ids a card's title goes by elsewhere. */
class OtherIds(private val tmdbKey: String?, private val fetch: suspend (String) -> String = Net::get, private val send: Send = netSend) {
    private suspend fun json(url: String): JsonElement? =
        try { readJson(fetch(url)) } catch (e: CancellationException) { throw e } catch (_: Exception) { null }

    private suspend fun tmdb(path: String, query: String = ""): JsonElement? =
        tmdbKey?.let { json("https://api.themoviedb.org/3/$path?api_key=$it$query") }

    private fun parts(id: String) = Regex("^tmdb:(movie|tv):(\\d+)$").find(id)?.destructured

    /**
     * The id the addons know a card's title by: the IMDb id of a `tmdb:` one, the Kitsu entry of a
     * `mal:` or `anilist:` one. Null where there is none or it couldn't be found out.
     */
    suspend fun addonId(id: String): String? {
        parts(id)?.let { (kind, n) -> return tmdb("$kind/$n/external_ids").jAt("imdb_id").jText()?.takeIf { it.startsWith("tt") } }
        for ((prefix, source) in listOf("mal:" to "myanimelist", "anilist:" to "anilist")) {
            if (!id.startsWith(prefix)) continue
            val n = id.removePrefix(prefix).toLongOrNull() ?: return null
            return quietly { Anime.arm(source, n, send::post) }.jAt("kitsu").jInt()?.let { "kitsu:$it" }
        }
        return null
    }

    /** The film series a film is part of; null for a show, and without a key. */
    suspend fun series(m: Meta): TmdbCollection? {
        val key = tmdbKey ?: return null
        if (m.type != "movie") return null
        val number = parts(m.id)?.component2()
            ?: tmdb("find/${(m.imdb_id ?: m.id).substringBefore(':')}", "&external_source=imdb_id").jAt("movie_results").jList().firstOrNull().jAt("id").jText()
            ?: return null
        val id = tmdb("movie/$number").jAt("belongs_to_collection").jAt("id").jLong() ?: return null
        return Tmdb.collection(key, id)
    }
}
