package app.harbor.core.titles

import app.harbor.tv.Anime
import app.harbor.tv.Meta
import app.harbor.tv.metaOf
import java.util.concurrent.ConcurrentHashMap
import kotlinx.serialization.json.JsonElement

/**
 * Anime whose seasons are titles of their own, as one list: the entry that plays with those before and after it
 * (player/episode-panel/use-anime-entries.ts, anime-entry.ts). The Kitsu addon's details name each one's neighbours.
 */
class AnimeParts(private val send: Send = netSend) {
    data class Part(
        val id: String,
        /** Its number where the parts are known by one, as Bleach's last four are. */
        val season: Int?,
        val meta: Meta,
    )

    private data class Page(val meta: Meta, val before: String?, val after: String?)
    /** `page` is null where the addon has none. */
    private class Kept(val page: Page?)

    private val pages = ConcurrentHashMap<String, Kept>()
    private val chains = ConcurrentHashMap<String, List<Part>>()

    /** All of them in order, the one asked about among them; alone where it has no neighbours. */
    suspend fun chain(id: String, now: Meta): List<Part> {
        chains[id]?.let { return it }
        val seen = mutableSetOf(id)
        val before = mutableListOf<Part>()
        val after = mutableListOf<Part>()
        var at = id
        for (i in 0 until 10) {
            val p = previous(at) ?: break
            if (!seen.add(p)) break
            before.add(0, part(p))
            at = p
        }
        at = id
        for (i in 0 until 20) {
            val n = page(at)?.after ?: break
            if (!seen.add(n)) break
            after.add(part(n))
            at = n
        }
        val own = Part(id, season(id), if (now.id == id) now else page(id)?.meta ?: now)
        val all = before + own + after
        chains[id] = all
        return all
    }

    private fun number(id: String): Int? = if (id.startsWith("kitsu:")) id.drop(6).toIntOrNull() else null
    private fun season(id: String): Int? = number(id)?.let { splitPartSeason[it] }

    private suspend fun part(id: String) = Part(id, season(id), page(id)?.meta ?: Meta(id = id, type = "series", name = id))

    private suspend fun page(id: String): Page? {
        pages[id]?.let { return it.page }
        var failed = false
        for (type in listOf("series", "movie")) {
            val r = send(HttpAsk("GET", "${Anime.KITSU_META}/meta/$type/$id.json"))
            if (r == null) { failed = true; continue }
            if (!r.ok && r.status != 404 && r.status != 410) failed = true
            val raw = r.takeIf { it.ok }?.json["meta"] ?: continue
            val m = metaOf(raw)?.takeIf { it.id.isNotEmpty() } ?: continue
            val p = Page(m.copy(id = id), link(raw, "prequel"), link(raw, "sequel"))
            pages[id] = Kept(p)
            return p
        }
        if (!failed) pages[id] = Kept(null)
        return null
    }

    /** The first of that kind the details name, where it is a series' page. */
    private fun link(meta: JsonElement, kind: String): String? {
        val hit = meta["links"].list.firstOrNull {
            val name = it["name"].text?.lowercase()
            it["category"].text?.lowercase() == "franchise" && name != null && name.startsWith(kind) &&
                name.getOrNull(kind.length)?.let { c -> !(c.isLetterOrDigit() || c == '_') } != false
        }
        val url = hit["url"].text ?: return null
        val from = url.indexOf("/detail/series/")
        if (from < 0) return null
        val raw = url.substring(from + "/detail/series/".length).takeWhile { it !in "/?#" }
        return runCatching { java.net.URLDecoder.decode(raw.replace("+", "%2B"), "UTF-8") }.getOrNull()?.ifEmpty { null }
    }

    /** Where the details don't name it: from the first entry, as Kitsu relates them, on to this one. */
    private suspend fun previous(id: String): String? {
        page(id)?.before?.let { if (it != id) return it }
        val n = number(id) ?: return null
        val root = "kitsu:${first(n)}"
        if (root == id) return null
        var at = root
        for (i in 0 until 20) {
            val next = page(at)?.after ?: return null
            if (next == id) return at
            at = next
        }
        return null
    }

    private suspend fun first(start: Int): Int {
        var now = start
        val seen = mutableSetOf(start)
        for (i in 0 until 8) {
            val body = send(HttpAsk("GET", "https://kitsu.io/api/edge/anime/$now/media-relationships?include=destination&page%5Blimit%5D=12", mapOf("Accept" to "application/vnd.api+json")))
                ?.takeIf { it.ok }?.json ?: break
            val shows = body.objects("included").filter { it["type"].text == "anime" }
                .mapNotNull { s -> s["id"].text?.let { it to s["attributes"] } }.toMap()
            val before = body.objects("data").mapNotNull { e ->
                if (e["attributes"]["role"].text?.lowercase() != "prequel") return@mapNotNull null
                val to = e["relationships"]["destination"]["data"]["id"].text ?: return@mapNotNull null
                val a = shows[to] ?: return@mapNotNull null
                val id = to.toIntOrNull()?.takeIf { it !in seen } ?: return@mapNotNull null
                Triple(if (a["subtype"].text == "movie") 1 else 0, a["startDate"].text?.take(4)?.toIntOrNull() ?: 9999, id)
            }
            now = before.minWithOrNull(compareBy({ it.first }, { it.second }, { it.third }))?.third ?: break
            seen.add(now)
        }
        return now
    }

    companion object {
        private val splitPartSeason = mapOf(43078 to 1, 46903 to 2, 48015 to 3, 49444 to 4)

        /** The entry a video of the anime listings belongs to: "kitsu:1" for "kitsu:1:3". */
        fun entry(video: String, title: String): String? {
            for (id in listOf(video, title)) {
                if (listOf("kitsu:", "mal:", "anilist:", "anidb:").none(id::startsWith)) continue
                val p = id.split(":").filter { it.isNotEmpty() }
                if (p.size >= 2 && p[1].toIntOrNull() != null) return "${p[0]}:${p[1]}"
            }
            return null
        }
    }
}
