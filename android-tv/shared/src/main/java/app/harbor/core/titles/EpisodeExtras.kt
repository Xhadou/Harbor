package app.harbor.core.titles

import app.harbor.tv.Net
import app.harbor.tv.Video
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import kotlin.math.max
import kotlin.math.min
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

/** A long season in a grid comes fifty at a time (episode-pager.tsx). */
object EpisodePages {
    const val size = 50
    fun count(total: Int): Int = max(1, (total + size - 1) / size)

    fun range(page: Int, total: Int): IntRange {
        val start = min(max(page, 0), count(total) - 1) * size
        return start until min(start + size, total)
    }

    /** The page an episode stands on, by its place in the list. */
    fun page(at: Int?): Int = max(0, (at ?: 0) / size)

    /** The first, the last and those beside the one that is open, from 0; null is a gap. */
    fun window(page: Int, count: Int): List<Int?> {
        val out = mutableListOf<Int?>()
        var last = -1
        for (p in setOf(0, count - 1, page - 1, page, page + 1).filter { it >= 0 && it < max(count, 1) }.sorted()) {
            if (p - last > 1) out.add(null)
            out.add(p)
            last = p
        }
        return out
    }
}

/** What a season's own days say about it (helpers.ts, tvdb-order-panel.tsx). `today` is "2026-12-30". */
object SeasonDays {
    private fun away(d: String?, today: String): Long? = runCatching {
        ChronoUnit.DAYS.between(LocalDate.parse(today), LocalDate.parse(d!!.take(10)))
    }.getOrNull()

    /** It began within the month, or the show's latest episode is of it and no older than a week. */
    fun isNew(season: Int, videos: List<Video>, today: String): Boolean {
        fun out(d: String?, days: Long) = away(d, today)?.let { it in -days..0 } ?: false
        if (out(videos.filter { it.season == season }.mapNotNull { it.released }.minOrNull(), 30)) return true
        val last = videos.filter { it.season > 0 && (away(it.released, today) ?: 1) <= 0 }.maxByOrNull { it.released.orEmpty() }
        return last?.season == season && out(last.released, 7)
    }

    /** Its last day is this month or still to come. */
    fun isRunning(until: String?, today: String): Boolean = until != null && until.take(7) >= today.take(7)
}

/** The episodes an anime's fans can skip, as animefillerlist.com has them (anime-fillers.ts). */
class AnimeFillers(
    private val kept: TitleStore,
    private val send: Send = netSend,
    private val clock: () -> Long = System::currentTimeMillis,
) {
    @Serializable
    private data class Kept(val at: Long, val fillers: List<Int>, val ok: Boolean)

    /** By their number through the whole show. Two weeks for an answer, a day for none. */
    suspend fun of(names: List<String>, year: Int?): Set<Int> {
        val slugs = slugs(names, year)
        val key = slugs.firstOrNull() ?: return emptySet()
        kept.get(key)?.let { runCatching { Json.decodeFromString<Kept>(it) }.getOrNull() }
            ?.let { if (clock() - it.at < (if (it.ok) 14 else 1) * 86_400_000L) return it.fillers.toSet() }
        var found = emptySet<Int>()
        var ok = false
        for (s in slugs) {
            val r = send(HttpAsk("GET", "https://www.animefillerlist.com/shows/$s", mapOf("User-Agent" to "Mozilla/5.0 (Macintosh) Harbor")))
            if (r?.ok != true) continue
            found = read(r.body)
            ok = true
            break
        }
        kept.set(key, Json.encodeToString(Kept(clock(), found.sorted(), ok)))
        return found
    }

    companion object {
        fun slugs(names: List<String>, year: Int?): List<String> {
            val out = LinkedHashSet<String>()
            for (n in names) {
                val base = n.lowercase().replace(Regex("['’.:,!?]"), "").replace(Regex("[^a-z0-9]+"), "-").trim('-')
                if (base.isEmpty()) continue
                year?.let { out.add("$base-$it") }
                out.add("$base-tv")
                out.add(base)
            }
            return out.take(12)
        }

        fun read(html: String): Set<Int> {
            val m = Regex("<div class=\"filler\"><span class=\"Label\">Filler Episodes:</span><span class=\"Episodes\">([\\s\\S]*?)</span>").find(html) ?: return emptySet()
            val out = mutableSetOf<Int>()
            for (part in m.groupValues[1].replace(Regex("<[^>]+>"), "").replace("&nbsp;", " ").split(",")) {
                val ends = part.split("-").map { it.trim().toIntOrNull() }
                val a = ends[0]
                if (ends.size == 2) {
                    val b = ends[1]
                    if (a != null && b != null && a <= b && b - a < 5000) out.addAll(a..b)
                } else if (ends.size == 1 && a != null) out.add(a)
            }
            return out.filter { it > 0 }.toSet()
        }
    }
}
