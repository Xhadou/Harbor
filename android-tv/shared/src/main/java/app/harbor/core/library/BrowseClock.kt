package app.harbor.core.library

import java.time.Instant
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneId
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** The time and the zone a page is drawn in, so what changes by the day or the hour can be tested. */
class BrowseClock(val now: () -> Long = System::currentTimeMillis, val zone: ZoneId = ZoneId.systemDefault()) {
    /** A moment as the clock on the wall shows it. */
    data class Wall(val year: Int, val month: Int, val day: Int, val hour: Int, val minute: Int) {
        val date: String get() = "${pad(year, 4)}-${pad(month, 2)}-${pad(day, 2)}"
    }

    fun wall(ms: Long = now()): Wall {
        val t = Instant.ofEpochMilli(ms).atZone(zone)
        return Wall(t.year, t.monthValue, t.dayOfMonth, t.hour, t.minute)
    }

    /** When a day begins here; `month` may run past 12. */
    fun start(year: Int, month: Int, day: Int): Long =
        LocalDate.of(year, 1, 1).plusMonths(month - 1L).plusDays(day - 1L).atStartOfDay(zone).toInstant().toEpochMilli()

    val today: String get() = wall().date

    /** The day `days` from now in UTC, as TMDB's date filters take it. */
    fun utcDate(days: Int = 0): String = Instant.ofEpochMilli(now() + days * dayLength).toString().take(10)

    /** tags.ts `dayIndex`: whole days since 1970, in UTC. */
    val dayIndex: Long get() = now() / dayLength

    /** tags.ts `dailySeed`: 20261222. */
    val dailySeed: Int get() = wall().let { it.year * 10000 + it.month * 100 + it.day }

    /** 1 on the first of January. */
    val dayOfYear: Int get() = wall().let { LocalDate.of(it.year, it.month, it.day).dayOfYear }
}

const val dayLength = 86_400_000L

fun pad(n: Int, width: Int): String = (if (n < 0) "-" else "") + Math.abs(n).toString().padStart(width, '0')

// The Mac's repeatable chance (tags.ts, daily-rows-types.ts): the same day gives the same page
// here as there, so the arithmetic is JavaScript's, on 32 bits.
object Chance {
    fun imul(a: UInt, b: UInt): UInt = a * b

    fun mixSeed(base: UInt, salt: UInt): UInt = base * 2_654_435_761u + salt

    /** FNV-1a over the UTF-16 units. */
    fun hash(s: String): UInt {
        var h = 2_166_136_261u
        for (u in s) h = (h xor u.code.toUInt()) * 16_777_619u
        return h
    }

    /** `mulberry32(seed)`: each call gives the next number in 0..<1. */
    class Numbers(private var s: UInt) {
        constructor(base: UInt, salt: String) : this(mixSeed(base, hash(salt)))

        fun next(): Double {
            s += 0x6D2B79F5u
            var t = s
            t = (t xor (t shr 15)) * (t or 1u)
            t = t xor (t + ((t xor (t shr 7)) * (t or 61u)))
            return (t xor (t shr 14)).toDouble() / 4_294_967_296.0
        }

        fun index(n: Int): Int = (next() * n).toInt()

        fun <T> shuffled(list: List<T>): List<T> {
            val a = list.toMutableList()
            for (i in a.size - 1 downTo 1) java.util.Collections.swap(a, i, index(i + 1))
            return a
        }
    }

    /** tags.ts `pickRandom`. The product passes 2^53, so it is rounded as a JavaScript number is. */
    fun <T> pick(list: List<T>, n: Int, seed: Int): List<T> {
        val a = list.toMutableList()
        var s = seed.toLong()
        for (i in a.size - 1 downTo 1) {
            val product = s.toDouble() * 1_103_515_245.0 + 12_345.0
            s = (product % 4_294_967_296.0).toLong() and 0x7FFF_FFFFL
            java.util.Collections.swap(a, i, (s % (i + 1)).toInt())
        }
        return a.take(n)
    }

    /** daily-rows-select.ts `weightedPickWithoutReplacement`. */
    fun <T> weighted(values: List<T>, n: Int, numbers: Numbers, weight: (T) -> Double): List<T> {
        val pool = values.map { it to maxOf(0.0, weight(it)) }.toMutableList()
        val out = mutableListOf<T>()
        while (out.size < n && pool.isNotEmpty()) {
            val total = pool.sumOf { it.second }
            var at = 0
            if (total <= 0) at = numbers.index(pool.size) else {
                var r = numbers.next() * total
                for (i in pool.indices) {
                    r -= pool[i].second
                    if (r <= 0) { at = i; break }
                }
            }
            out.add(pool.removeAt(at).first)
        }
        return out
    }
}

internal fun JsonElement?.jObj(): JsonObject? = this as? JsonObject
internal fun JsonElement?.jList(): List<JsonElement> = (this as? JsonArray).orEmpty()
internal fun JsonElement?.jText(): String? = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content
internal fun JsonElement?.jFull(): String? = jText()?.takeIf { it.isNotBlank() }
internal fun JsonElement?.jLong(): Long? = jText()?.let { it.toLongOrNull() ?: it.toDoubleOrNull()?.toLong() }
internal fun JsonElement?.jInt(): Int? = jLong()?.toInt()
internal fun JsonElement?.jDouble(): Double? = jText()?.toDoubleOrNull()
internal fun JsonElement?.jBool(): Boolean? = jText()?.toBooleanStrictOrNull()
internal fun JsonElement?.jAt(key: String): JsonElement? = jObj()?.get(key)
internal fun JsonElement?.jStrings(): List<String>? = (this as? JsonArray)?.mapNotNull { it.jText() }

internal fun isoInstant(text: String): Long? =
    runCatching { OffsetDateTime.parse(text).toInstant().toEpochMilli() }.getOrNull()

internal fun isDay(date: String): Boolean = runCatching { LocalDate.parse(date) }.isSuccess

internal fun oneDecimal(n: Double): String = "%.1f".format(java.util.Locale.US, n)

internal fun imageUrl(path: String, width: String) = "https://image.tmdb.org/t/p/$width$path"

internal fun queryPart(s: String): String = java.net.URLEncoder.encode(s, "UTF-8").replace("+", "%20")
