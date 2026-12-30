package app.harbor.core.usage

import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.ZoneId
import kotlin.math.roundToLong

/** What Harbor fetched and sent, by day, network, kind and title. It stays on this device. HarborKit's UsageBook.swift
 *  keeps the same book and answers the same examples (Fixtures/usage.json). */
@Serializable
data class UsageBook(
    /** The day counting began. */
    val since: String,
    val lines: List<Line> = emptyList(),
    val titles: Map<String, Title> = emptyMap(),
    /** The month in which the viewer was told that the limit is near, and that it is reached. */
    val toldNear: String? = null,
    val toldOver: String? = null,
) {
    enum class Network { wifi, mobile }
    enum class Kind { film, download, trailer, live, other }
    enum class Period { today, month, all }

    /** One sum. [day] is "2026-12-30", or "2026-12" once a year has gone by. */
    @Serializable
    data class Line(
        val day: String,
        val network: Network,
        val kind: Kind,
        val title: String? = null,
        /** Whose watching it was: nobody else is shown the title. */
        val profile: String? = null,
        val quality: String? = null,
        val received: Long = 0,
        val sent: Long = 0,
        /** How long of it was played. */
        val seconds: Double = 0.0,
    ) {
        internal fun joins(o: Line) =
            day == o.day && network == o.network && kind == o.kind && title == o.title && profile == o.profile && quality == o.quality
    }

    @Serializable
    data class Title(val name: String, val poster: String? = null)

    data class Sum(
        val received: Long = 0, val sent: Long = 0, val wifi: Long = 0, val mobile: Long = 0, val kinds: Map<Kind, Long> = emptyMap(),
    ) {
        val total get() = received + sent
    }

    data class TitleUse(
        val id: String,
        val name: String,
        val poster: String?,
        /** Of what cost the most. */
        val quality: String?,
        val total: Long,
        /** Null until enough was played to say. */
        val perHour: Long?,
    )

    // Writing

    fun add(line: Line, named: Title? = null) = add(listOf(line to named))

    fun add(all: List<Pair<Line, Title?>>): UsageBook {
        val now = lines.toMutableList()
        val names = titles.toMutableMap()
        for ((line, named) in all) {
            if (!now.put(line)) continue
            if (line.title != null && named != null) names[line.title] = named
        }
        return copy(lines = now, titles = names)
    }

    /** Days of more than a year ago become months. */
    fun fold(today: String): UsageBook {
        val edge = yearBefore(today)
        fun old(l: Line) = l.day.length == 10 && l.day < edge
        if (lines.none(::old)) return this
        return copy(lines = joined(lines.map { if (old(it)) it.copy(day = it.day.take(7)) else it }))
    }

    fun reset(today: String) = UsageBook(since = today)

    /** A profile that is gone leaves its sums, without whose they were or of what. */
    fun forget(profile: String): UsageBook {
        val left = joined(lines.map { if (it.profile == profile) it.copy(profile = null, title = null, quality = null) else it })
        val kept = left.mapNotNullTo(mutableSetOf()) { it.title }
        return copy(lines = left, titles = titles.filterKeys { it in kept })
    }

    // Reading

    fun sum(period: Period, today: String): Sum {
        var received = 0L; var sent = 0L; var wifi = 0L; var mobile = 0L
        val kinds = mutableMapOf<Kind, Long>()
        for (l in lines) {
            if (!falls(l.day, period, today)) continue
            val n = l.received + l.sent
            received += l.received; sent += l.sent
            if (l.network == Network.mobile) mobile += n else wifi += n
            if (n > 0) kinds[l.kind] = (kinds[l.kind] ?: 0) + n
        }
        return Sum(received, sent, wifi, mobile, kinds)
    }

    /** What cost the most first, of this profile only. */
    fun titles(period: Period, today: String, profile: String): List<TitleUse> =
        lines.filter { it.title != null && it.profile == profile && falls(it.day, period, today) }.groupBy { it.title!! }.mapNotNull { (id, all) ->
            val total = all.sumOf { it.received + it.sent }
            val t = titles[id]
            if (total <= 0 || t == null) return@mapNotNull null
            val qualities = all.filter { it.quality != null }.groupBy { it.quality!! }.mapValues { (_, q) -> q.sumOf { it.received + it.sent } }
            val played = all.filter { it.kind == Kind.film }
            val seconds = played.sumOf { it.seconds }
            val fetched = played.sumOf { it.received }
            TitleUse(
                id, t.name, t.poster,
                qualities.entries.minWithOrNull(compareByDescending<Map.Entry<String, Long>> { it.value }.thenBy { it.key })?.key,
                total, if (seconds >= 300 && fetched > 0) (fetched * 3600.0 / seconds).roundToLong() else null,
            )
        }.sortedWith(compareByDescending<TitleUse> { it.total }.thenBy { it.id })

    companion object {
        // Days

        fun day(at: Long, zone: ZoneId = ZoneId.systemDefault()): String = Instant.ofEpochMilli(at).atZone(zone).toLocalDate().toString()

        internal fun falls(day: String, period: Period, today: String) = when (period) {
            Period.today -> day == today
            Period.month -> day.take(7) == today.take(7)
            Period.all -> true
        }

        internal fun yearBefore(day: String) = (day.take(4).toIntOrNull()?.let { "%04d".format(java.util.Locale.ROOT, it - 1) } ?: "0000") + day.drop(4)

        private fun joined(all: List<Line>) = mutableListOf<Line>().apply { all.forEach { put(it) } }

        /** False for a line that says nothing. */
        private fun MutableList<Line>.put(line: Line): Boolean {
            if (line.received <= 0 && line.sent <= 0 && line.seconds <= 0) return false
            val i = indexOfLast { it.joins(line) }
            if (i < 0) add(line)
            else this[i] = this[i].let { it.copy(received = it.received + line.received, sent = it.sent + line.sent, seconds = it.seconds + line.seconds) }
            return true
        }
    }
}

/** How much may come over the mobile network in a month. */
data class MobileLimit(
    /** As the phones write sizes: a gigabyte is a thousand million bytes. */
    val gigabytes: Int?,
    val then: Then = Then.ask,
) {
    enum class Then { ask, smaller }
    enum class State { off, fine, near, over }

    fun state(used: Long): State {
        if (gigabytes == null || gigabytes <= 0) return State.off
        val limit = gigabytes * 1_000_000_000L
        return if (used >= limit) State.over else if (used * 5 >= limit * 4) State.near else State.fine
    }
}
