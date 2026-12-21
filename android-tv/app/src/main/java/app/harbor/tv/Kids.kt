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

/** One day's watching by a kid profile, kept on this TV as the Mac keeps its own (curfew.ts). */
data class CurfewRecord(val day: String, val seconds: Int, val unlocked: Boolean) {
    fun write(): String = "$day|$seconds|$unlocked"

    companion object {
        fun read(stored: String?, today: String): CurfewRecord {
            val parts = stored?.split('|')
            if (parts == null || parts.size != 3 || parts[0] != today) return CurfewRecord(today, 0, false)
            return CurfewRecord(today, parts[1].toIntOrNull() ?: 0, parts[2] == "true")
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
