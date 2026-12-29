package app.harbor.core.debrid

import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.Hay
import app.harbor.core.streams.PTT
import java.text.Normalizer
import kotlin.math.abs
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext

/**
 * The viewer's own torrents at a service that hold the title asked for (streams/library.ts). They
 * stand in the list beside the addons' sources, as "[RD+] Real-Debrid Library".
 */
object DebridLibrary {
    data class Query(val isMovie: Boolean, val title: String, val year: Int? = null, val season: Int? = null, val episode: Int? = null) {
        companion object {
            /** An anime listing numbers its seasons its own way, so only the episode is held against a file. */
            fun asked(type: String, id: String, name: String, year: Int?, season: Int?, episode: Int?): Query {
                val own = !id.startsWith("tt") && !id.startsWith("tmdb:")
                return Query(type == "movie", name, year, if (own) null else season, episode)
            }
        }
    }

    /** Reads every name in the library, which may be thousands. */
    suspend fun streams(entries: List<DebridEntry>, q: Query): List<AddonStream> = withContext(Dispatchers.Default) {
        entries.mapNotNull { e ->
            ensureActive()
            if (e.hash.isEmpty()) null else match(e, q)?.let { stream(e, it.file) }
        }
    }

    private class Match(val file: Int?)

    private fun match(e: DebridEntry, q: Query): Match? {
        e.files.orEmpty().forEachIndexed { i, f -> if (film.containsMatchIn(f.name) && fits(f.name, q)) return Match(i) }
        if (fits(e.name, q)) return Match(null)
        return byPlace(e, q)
    }

    private fun fits(text: String, q: Query): Boolean {
        val r = PTT.parse(Hay(text))
        val year = r.year
        if (q.isMovie && q.year != null && year != null && abs(year - q.year) > 1) return false
        if (q.season != null && r.season != q.season && (!q.isMovie || r.season != null)) return false
        if (q.episode != null && r.episode != null && r.episode != q.episode) return false
        if (!q.isMovie && (q.season != null || q.episode != null) && r.season == null && r.episode == null) return false
        return sameTitle(q.title, r.title)
    }

    private fun sameTitle(one: String, other: String): Boolean {
        val a = plain(one)
        val b = plain(other)
        return a.length >= 2 && b.length >= 2 && (a in b || b in a)
    }

    /** A season whose files say no number: the episode is the one at its place, unless something names another season. */
    private fun byPlace(e: DebridEntry, q: Query): Match? {
        val files = e.files.orEmpty()
        if (q.isMovie || q.episode == null || files.size < 2) return null
        val texts = (listOf(e.name) + files.map { it.name }).map { PTT.parse(Hay(it)) }
        if (texts.none { sameTitle(q.title, it.title) }) return null
        if (q.season != null && texts.any { it.season != null && it.season != q.season }) return null
        val films = files.withIndex().filter { film.containsMatchIn(it.value.name) && !extra.containsMatchIn(it.value.name) }
            .sortedWith { a, b -> byNumber(a.value.name, b.value.name) }
        if (films.size < 2) return null
        return films.getOrNull(q.episode - 1)?.let { Match(it.index) }
    }

    private fun stream(e: DebridEntry, file: Int?) = AddonStream(
        addonId = "${e.slug.name}-library",
        addonName = "${e.slug.serviceName} Library",
        name = e.files?.getOrNull(file ?: 0)?.name ?: e.name,
        title = "[${e.slug.name.uppercase()}+] ${e.slug.serviceName} Library",
        infoHash = e.hash,
        fileIdx = file?.toDouble(),
    )

    private val film = Regex("\\.(mkv|mp4|avi|mov|m4v|webm|ts|flv|wmv|m2ts|mpg|mpeg|ogv|3gp)(\\?|#|$)", RegexOption.IGNORE_CASE)
    private val extra = Regex(
        "(?:^|[^a-z0-9])(?:ncop|nced|creditless|opening|ending|preview|trailer|extra|special|sample|menu|bonus|interview|making|scan|booklet|ost)(?:[^a-z0-9]|$)",
        RegexOption.IGNORE_CASE,
    )
    private const val MARKS = " \t\n\r\u00a0.-_()[]:;,!?'\"\u2018\u2019\u201c\u201d\u2013\u2014"
    private val accents = Regex("\\p{Mn}+")
    private val pieces = Regex("[0-9]+|[^0-9]+")

    private fun plain(s: String): String = Normalizer.normalize(s.lowercase(), Normalizer.Form.NFKD).filterNot { it in MARKS }

    /** "2" before "10", whatever the case and the accents. */
    private fun byNumber(a: String, b: String): Int {
        fun split(s: String) = pieces.findAll(Normalizer.normalize(s, Normalizer.Form.NFD).replace(accents, "").lowercase()).map { it.value }.toList()
        val x = split(a)
        val y = split(b)
        for ((p, q) in x.zip(y)) {
            val order = if (p[0] in '0'..'9' && q[0] in '0'..'9') p.toBigInteger().compareTo(q.toBigInteger()) else p.compareTo(q)
            if (order != 0) return order
        }
        return x.size - y.size
    }
}
