package app.harbor.core.browse

import app.harbor.core.base.looksLikeJson
import app.harbor.core.base.reading
import app.harbor.tv.Meta
import app.harbor.tv.Net
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset

/* What the browsing rules stand on: the network they are handed, the clock, repeatable chance, JSON. */

class Answer(val status: Int, val body: String) {
    val ok: Boolean get() = status in 200..299
    /** Read once; what comes from the network has it read already. */
    val json: JsonElement? by lazy { runCatching { Json.parseToJsonElement(body) }.getOrNull() }
}

/** One request; a POST where there is a body. Throws where nothing answered. */
fun interface Fetch {
    suspend fun send(url: String, headers: Map<String, String>, body: String?): Answer
}

suspend fun Fetch.get(url: String, headers: Map<String, String> = emptyMap()): Answer = send(url, headers, null)

/** Through `client`, asked for with each request: the app makes its own late. */
internal fun fetching(client: () -> OkHttpClient) = Fetch { url, headers, body ->
    val request = Request.Builder().url(url)
    headers.forEach { (k, v) -> request.header(k, v) }
    if (body != null) request.post(body.toRequestBody("application/json".toMediaType()))
    client().newCall(request.build()).reading { r -> Answer(r.code, r.body?.string().orEmpty()).also { if (looksLikeJson(it.body)) it.json } }
}

object NetFetch : Fetch by fetching({ Net.client })

/** Where small settings are kept between launches: text under a key. */
interface KeyStore {
    fun string(key: String): String?
    fun set(key: String, value: String?)
    /** The same for a long text: a store that writes on a thread of its own may put it together there. */
    fun setLater(key: String, value: () -> String) = set(key, value())
}

class MemoryStore(initial: Map<String, String> = emptyMap()) : KeyStore {
    private val values = java.util.concurrent.ConcurrentHashMap(initial)
    override fun string(key: String): String? = values[key]
    override fun set(key: String, value: String?) {
        if (value == null) values.remove(key) else values[key] = value
    }
}

internal fun JsonElement?.obj(): JsonObject? = this as? JsonObject
internal fun JsonElement?.arr(): JsonArray? = this as? JsonArray

/** A string or a number as text. */
internal fun JsonElement?.text(): String? = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content
internal fun JsonObject.obj(key: String): JsonObject? = this[key] as? JsonObject
internal fun JsonObject.arr(key: String): JsonArray? = this[key] as? JsonArray
internal fun JsonObject.str(key: String): String? = (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.content
/** Text that says something. */
internal fun JsonObject.content(key: String): String? = this[key].text()?.takeIf { it.isNotBlank() }
internal fun JsonObject.int(key: String): Int? = this[key].text()?.toDoubleOrNull()?.toInt()
internal fun JsonObject.num(key: String): Double? = this[key].text()?.toDoubleOrNull()
internal fun JsonObject.bool(key: String): Boolean? = (this[key] as? JsonPrimitive)?.booleanOrNull
internal fun JsonObject.strings(key: String): List<String>? =
    arr(key)?.mapNotNull { (it as? JsonPrimitive)?.takeIf { p -> p.isString }?.content }

const val DAY_MS = 86_400_000L

/** The time and the zone a page is drawn in, so what changes by the day or the hour can be tested. */
class BrowseClock(val now: () -> Long = System::currentTimeMillis, val zone: ZoneId = ZoneId.systemDefault()) {
    /** A moment as the clock on the wall shows it. */
    data class Wall(val year: Int, val month: Int, val day: Int, val hour: Int, val minute: Int) {
        /** "2026-12-22" */
        val date: String get() = "%04d-%02d-%02d".format(java.util.Locale.ROOT, year, month, day)
    }

    fun wall(ms: Long = now()): Wall {
        val t = Instant.ofEpochMilli(ms).atZone(zone)
        return Wall(t.year, t.monthValue, t.dayOfMonth, t.hour, t.minute)
    }

    /** When a day begins here. */
    fun start(year: Int, month: Int, day: Int): Long = LocalDate.of(year, month, day).atStartOfDay(zone).toInstant().toEpochMilli()

    val today: String get() = wall().date

    /** The day `days` from now in UTC, as TMDB's date filters take it. */
    fun utcDate(days: Int = 0): String = Instant.ofEpochMilli(now() + days * DAY_MS).atZone(ZoneOffset.UTC).toLocalDate().toString()

    /** Whole days since 1970, in UTC. */
    val dayIndex: Int get() = (now() / DAY_MS).toInt()

    /** 20261222. */
    val dailySeed: Int get() = wall().let { it.year * 10000 + it.month * 100 + it.day }

    /** 1 on the first of January. */
    val dayOfYear: Int get() = Instant.ofEpochMilli(now()).atZone(zone).dayOfYear
}

/** "2026-12-22" or a full instant, as milliseconds; null where it is neither. */
fun dateMs(text: String): Long? =
    runCatching { java.time.OffsetDateTime.parse(text).toInstant().toEpochMilli() }.getOrNull()
        ?: runCatching { LocalDate.parse(text).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli() }.getOrNull()

fun comesLater(released: String?, year: String?, now: Long): Boolean {
    released?.let(::dateMs)?.let { return it > now }
    val y = year?.trim()?.take(4)?.toIntOrNull() ?: return false
    return y > Instant.ofEpochMilli(now).atZone(ZoneId.systemDefault()).year
}

/**
 * The Mac's repeatable chance (tags.ts, daily-rows-types.ts): the same day gives the same page
 * here as there, so the arithmetic is JavaScript's, on 32 bits. `UInt` wraps as it does.
 */
object Chance {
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

        fun copy() = Numbers(s)

        fun next(): Double {
            s += 0x6D2B79F5u
            var t = s
            t = (t xor (t shr 15)) * (t or 1u)
            t = t xor (t + (t xor (t shr 7)) * (t or 61u))
            return (t xor (t shr 14)).toDouble() / 4_294_967_296.0
        }

        fun index(n: Int): Int = (next() * n).toInt()

        fun <T> shuffled(list: List<T>): List<T> {
            val a = list.toMutableList()
            var i = a.size - 1
            while (i > 0) {
                java.util.Collections.swap(a, i, index(i + 1))
                i--
            }
            return a
        }
    }

    /** tags.ts `pickRandom`: the product passes 2^53, so it is rounded as a JavaScript number is. */
    fun <T> pick(list: List<T>, n: Int, seed: Int): List<T> {
        val a = list.toMutableList()
        var s = seed.toLong()
        var i = a.size - 1
        while (i > 0) {
            val product = s.toDouble() * 1_103_515_245.0 + 12_345.0
            s = (product % 4_294_967_296.0).toLong() and 0x7FFF_FFFFL
            java.util.Collections.swap(a, i, (s % (i + 1)).toInt())
            i--
        }
        return a.take(n)
    }

    /** daily-rows-select.ts `weightedPickWithoutReplacement`. The numbers given are not used up. */
    fun <T> weighted(values: List<T>, n: Int, numbers: Numbers, weight: (T) -> Double): List<T> {
        val rand = numbers.copy()
        val pool = values.map { it to maxOf(0.0, weight(it)) }.toMutableList()
        val out = mutableListOf<T>()
        while (out.size < n && pool.isNotEmpty()) {
            val total = pool.sumOf { it.second }
            var at = 0
            if (total <= 0) at = rand.index(pool.size) else {
                var r = rand.next() * total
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

/** Each title once. */
fun List<Meta>.distinctTitles(): List<Meta> = distinctBy { it.id }

/** The first of each list, then the second of each, as far as the `depth`th; each title once. */
fun List<List<Meta>>.interleaved(depth: Int): List<Meta> {
    val most = minOf(depth, maxOfOrNull { it.size } ?: 0)
    return (0 until most).flatMap { i -> mapNotNull { it.getOrNull(i) } }.distinctTitles()
}
