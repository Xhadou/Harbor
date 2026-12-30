package app.harbor.core.library

import app.harbor.tv.Meta
import kotlinx.serialization.json.JsonElement

/** The first of them, where the words are that person's name or its beginning. */
fun List<PersonHit>.named(query: String): PersonHit? {
    val p = firstOrNull()?.takeIf { it.photo != null } ?: return null
    val q = asciiKey(query)
    val n = asciiKey(p.name)
    return p.takeIf { q.length >= 3 && n.isNotEmpty() && (n.startsWith(q) || q.startsWith(n)) }
}

/** A series of films or shows TheTVDB keeps a list of. */
data class SeriesHit(val id: Int, val name: String, val art: String? = null)

data class SeriesList(val name: String, val story: String?, val art: String?, val entries: List<Entry>) {
    data class Entry(val isMovie: Boolean, val number: Int)
}

/** The one this title is part of: every word of its name is in the title's. */
fun List<SeriesHit>.holding(title: String?): SeriesHit? {
    if (title == null) return null
    val has = asciiKey(title).split(' ').toSet()
    return firstOrNull { h ->
        val words = asciiKey(h.name).split(' ').filter { it.isNotEmpty() && it !in setOf("collection", "saga", "the") }
        words.isNotEmpty() && has.containsAll(words)
    }
}

/** TheTVDB's lists; `get` asks its v4 API for a path and gives the answer's `data`. */
class Tvdb(private val get: suspend (String) -> JsonElement?) {
    private fun art(path: String?): String? =
        path?.takeIf { it.isNotBlank() }?.let { if (it.startsWith("http")) it else "https://artworks.thetvdb.com" + (if (it.startsWith("/")) "" else "/") + it }

    /** Six at most. */
    suspend fun series(words: String): List<SeriesHit> {
        val q = words.trim().lowercase()
        if (q.length < 3) return emptyList()
        return get("/search?query=${queryPart(q)}&type=list&limit=10").jList().mapNotNull { r ->
            val id = r.jAt("tvdb_id").jInt() ?: return@mapNotNull null
            val name = r.jAt("name").jFull() ?: return@mapNotNull null
            SeriesHit(id, name, art(r.jAt("image_url").jFull()))
        }.take(6)
    }

    suspend fun list(id: Int): SeriesList? {
        val o = get("/lists/$id/extended")
        val name = o.jAt("name").jFull() ?: return null
        val entries = o.jAt("entities").jList().sortedBy { it.jAt("order").jInt() ?: 999 }.mapNotNull { e ->
            val film = e.jAt("movieId").jInt()
            if (film != null && film > 0) SeriesList.Entry(true, film)
            else e.jAt("seriesId").jInt()?.takeIf { it > 0 }?.let { SeriesList.Entry(false, it) }
        }
        return SeriesList(name, o.jAt("overview").jFull(), art(o.jAt("image").jFull()), entries.take(40))
    }

    /** One of its titles as a card, under IMDb's number where it has one. */
    suspend fun title(e: SeriesList.Entry): Meta? {
        val o = get("/${if (e.isMovie) "movies" else "series"}/${e.number}/extended")
        val name = o.jAt("name").jFull() ?: return null
        val imdb = o.jAt("remoteIds").jList().mapNotNull { it.jAt("id").jFull() }.firstOrNull { it.matches(Regex("tt\\d+")) }
        val type = if (e.isMovie) "movie" else "series"
        return Meta(id = imdb ?: "tvdb:$type:${e.number}", type = type, name = name, poster = art(o.jAt("image").jFull()), releaseInfo = o.jAt("year").jText())
    }
}
