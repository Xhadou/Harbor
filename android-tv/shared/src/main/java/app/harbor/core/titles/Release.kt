package app.harbor.core.titles

import kotlinx.serialization.json.JsonObject
import java.time.LocalDate
import java.time.temporal.ChronoUnit

/** When a title comes out, or came out (movie-release-dates.ts, helpers.ts `isTitleUpcoming`). */
data class ReleaseDates(
    /** A film's release or a show's first episode. */
    val date: String?,
    val status: String?,
    /** A film's first day in the cinema and at home, in the viewer's country or else anywhere. */
    val releases: List<Release> = emptyList(),
) {
    data class Release(val kind: Kind, val date: String, val country: String) {
        enum class Kind { cinema, digital }
    }

    fun isUpcoming(today: String): Boolean {
        days(date, today)?.let { return it > 0 }
        val s = status.orEmpty().lowercase()
        return listOf("upcoming", "unreleased", "tba").any { it in s } || s == "planned" || s == "rumored"
    }

    /** Both days while one of them is still to come. */
    fun ahead(today: String): List<Release> = if (releases.any { (days(it.date, today) ?: 0) > 0 }) releases else emptyList()

    companion object {
        fun from(raw: JsonObject, kind: String, region: String): ReleaseDates {
            val date = raw[if (kind == "movie") "release_date" else "first_air_date"].content
            val status = raw["status"].content
            if (kind != "movie") return ReleaseDates(date, status)
            val all = raw["release_dates"].objects("results").flatMap { c ->
                val country = c["iso_3166_1"].content ?: return@flatMap emptyList()
                c.objects("release_dates").mapNotNull { r ->
                    val type = r["type"].int ?: return@mapNotNull null
                    val at = r["release_date"].content?.take(10)?.takeIf { day(it) != null } ?: return@mapNotNull null
                    Triple(type, at, country)
                }
            }
            val releases = listOf(Release.Kind.cinema to listOf(2, 3), Release.Kind.digital to listOf(4)).mapNotNull { (k, types) ->
                val of = all.filter { it.first in types }
                of.filter { it.third == region.uppercase() }.ifEmpty { of }
                    .minWithOrNull(compareBy({ it.second }, { it.third }))?.let { Release(k, it.second, it.third) }
            }
            return ReleaseDates(date, status, releases)
        }

        private fun day(s: String): LocalDate? = runCatching {
            val p = s.take(10).split("-").mapNotNull { it.toIntOrNull() }
            LocalDate.of(p[0], p[1], p[2])
        }.getOrNull()

        /** Days from `today` to `date`: 1 is tomorrow. */
        fun days(date: String?, today: String): Int? {
            val a = day(today) ?: return null
            val b = date?.let(::day) ?: return null
            return ChronoUnit.DAYS.between(a, b).toInt()
        }

        /** Without TMDB only the year is known. */
        fun isUpcomingYear(year: String?, today: String): Boolean {
            val y = year?.take(4)?.toIntOrNull() ?: return false
            val now = today.take(4).toIntOrNull() ?: return false
            return y > now
        }
    }
}
