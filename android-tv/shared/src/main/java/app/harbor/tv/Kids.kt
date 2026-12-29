package app.harbor.tv

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/*
 * A kid profile on the TV, held to what the Mac holds it to: only the Kids shelves, no
 * search or settings, a plainer title page, a daily watching limit and a parent PIN to leave.
 */

/** The hash in a profile's vault (vault-section.ts `parentPin`); null when none, or removed. */
internal fun parentPinOf(vault: JsonElement?): String? =
    SharedPin.of(vault, "parentPin")?.hash

/** Whether going from `from` to `to` leaves a child's profile that a grown-up's PIN holds. */
internal fun needsParentPin(from: TvProfile?, to: TvProfile, hash: String?): Boolean =
    hash != null && from?.kid == true && from.syncId != to.syncId

/** One day's watching by a kid profile, kept on the device as the Mac keeps its own (curfew.ts). */
data class CurfewRecord(
    val day: String,
    val seconds: Int,
    val unlocked: Boolean,
    /** How many of its seconds an earlier day has taken along, with the clock set back. */
    private val carried: Int = 0,
) {
    /**
     * What is kept from now on, [stored] being what this was read from: the last ten days that were counted, this one
     * at the end. In the order they were counted: neither a clock set years ahead nor days laid far ahead push out the
     * one before. What later days had is in this one now, and a grown-up's unlocking of another day has ended: the
     * clock could be set back to it.
     */
    fun write(stored: String? = null): String {
        val others = days(stored).filter { it.day != day }.map { d -> d.copy(unlocked = false, carried = if (isBefore(day, d.day)) d.seconds else d.carried) }
        val kept = if (seconds > 0 || unlocked) others + this else others
        return kept.takeLast(REMEMBERED).joinToString(",") { "${it.day}|${it.seconds}|${it.unlocked}|${it.carried}" }
    }

    companion object {
        private const val REMEMBERED = 10

        /**
         * Days after [today] were counted before the clock was set back: what no earlier day has of their time yet is
         * part of today's, a grown-up's unlocking isn't.
         */
        fun read(stored: String?, today: String): CurfewRecord {
            val days = days(stored)
            val now = days.firstOrNull { it.day == today } ?: CurfewRecord(today, 0, false)
            return now.copy(seconds = now.seconds + days.filter { isBefore(today, it.day) }.sumOf { it.seconds - it.carried })
        }

        fun isBefore(a: String, b: String): Boolean {
            fun parts(day: String) = day.split('-').mapNotNull { it.toIntOrNull() }
            val (x, y) = parts(a) to parts(b)
            for (i in 0 until minOf(x.size, y.size)) if (x[i] != y[i]) return x[i] < y[i]
            return x.size < y.size
        }

        /** One day alone, without what was carried, is how it was kept before. */
        private fun days(stored: String?): List<CurfewRecord> = stored.orEmpty().split(',').mapNotNull { d ->
            val p = d.split('|')
            if (p.size < 2) null else CurfewRecord(p[0], p[1].toIntOrNull() ?: 0, p.getOrNull(2) == "true", p.getOrNull(3)?.toIntOrNull() ?: 0)
        }
    }
}

internal fun curfewReached(limitMinutes: Int?, r: CurfewRecord): Boolean =
    limitMinutes != null && limitMinutes > 0 && !r.unlocked && r.seconds >= limitMinutes * 60

private val UNSAFE_CINEMETA_GENRES = setOf("action", "biography", "crime", "history", "horror", "romance", "thriller", "war")

/** kids-filter.ts `dropUnsafeCinemetaKids`, for a profile without a TMDB key. */
internal fun kidCinemeta(metas: List<Meta>, yearNow: Int): List<Meta> = metas.filter { m ->
    val year = m.releaseInfo?.take(4)?.toIntOrNull()
    (year == null || year <= yearNow) &&
        m.genres.none { it.trim().lowercase() in UNSAFE_CINEMETA_GENRES } &&
        ("Family" in m.genres || ("Animation" in m.genres && "Comedy" in m.genres))
}

/** The Mac drops what isn't out yet and what TMDB marks adult from every kids' list. */
internal fun kidSafeTmdb(result: JsonObject, today: String): Boolean {
    fun s(k: String) = (result[k] as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotBlank() }
    if (s("adult") == "true") return false
    val out = s("release_date") ?: s("first_air_date") ?: return true
    return out.take(10) <= today
}

/** A kids' row as TMDB's discover takes it (kids-specs.ts). */
internal class KidRow(val title: String, val kind: String, val query: String)

/** Up to this age only what is rated for everyone; from it on, what a parent may want to look at too. */
private const val YOUNG_UNTIL = 6

private fun young(age: Int?) = age != null && age <= YOUNG_UNTIL

/** Below this age an animated film has to be a family film too: PG alone lets in thrillers. */
private const val FAMILY_ONLY_UNTIL = 10

private fun animated(age: Int?) = if (age != null && age < FAMILY_ONLY_UNTIL) "16,10751" else "16"

private fun kidMovie(age: Int?) = "&certification_country=US&certification.lte=${if (young(age)) "G" else "PG"}&include_adult=false"
private const val NO_SCARES = "&without_genres=27,53"

private fun movies(age: Int?, title: String, genres: String, votes: Int, without: String = NO_SCARES) =
    KidRow(title, "movie", "&with_genres=$genres&vote_count.gte=$votes&sort_by=popularity.desc$without${kidMovie(age)}")

private fun shows(title: String, genres: String) =
    KidRow(title, "tv", "&with_genres=$genres&sort_by=popularity.desc$NO_SCARES&include_adult=false")

/** For the youngest no Family TV: TMDB rates no shows, and that genre runs to teenagers'. */
internal fun kidRows(age: Int?): List<KidRow> = listOfNotNull(
    movies(age, "Trending for Kids", "10751,16", 200),
    movies(age, "Animated Movies", animated(age), 150),
    movies(age, if (young(age)) "Family Movies" else "G and PG Picks", "10751", 100, without = "&without_genres=16,27,53"),
    shows("Kids TV", "10762"),
    shows("Family TV Nights", "10751").takeIf { !young(age) },
    movies(age, "Adventures", "12,10751", 120),
    movies(age, "Sing-Along and Musicals", "10402,10751", 50),
)

/** The three lists the Mac's Kids hero is drawn from. */
internal fun kidHeroLists(age: Int?): List<String> = listOf(
    "&with_genres=10751&vote_average.gte=7.0&vote_count.gte=800&sort_by=vote_average.desc$NO_SCARES${kidMovie(age)}",
    "&with_genres=${animated(age)}&vote_count.gte=500&sort_by=popularity.desc$NO_SCARES${kidMovie(age)}",
    "&with_genres=10751&vote_count.gte=400&sort_by=popularity.desc$NO_SCARES${kidMovie(age)}",
)

/** As the Mac's Kids page: a title shows once, and a row left with under four is not shown. */
internal fun kidShelves(rows: List<Row>, shown: Set<String>): List<Row> {
    val seen = shown.toHashSet()
    return rows.map { r -> Row(r.title, r.items.filter { seen.add(it.id) }) }.filter { it.items.size >= 4 }
}
