package app.harbor.core.streams

import java.math.BigDecimal
import java.math.MathContext
import java.math.RoundingMode
import java.text.Normalizer
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone
import kotlin.math.abs
import kotlin.math.floor

/**
 * What JavaScript's strings and numbers do where Kotlin's differ. The rules this app carries over were written
 * against them, and a ranking is only the same if the same text and the same numbers come out.
 */
internal object JS {
    // Strings

    fun isWhiteSpace(c: Char): Boolean = when (c.code) {
        in 0x09..0x0D, 0x20, 0xA0, 0x1680, in 0x2000..0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF -> true
        else -> false
    }

    fun trim(s: String): String = s.trim(::isWhiteSpace)
    fun lowercased(s: String): String = s.lowercase(Locale.ROOT)
    fun uppercased(s: String): String = s.uppercase(Locale.ROOT)
    fun normalizedNFKD(s: String): String = if (s.all { it.code < 128 }) s else Normalizer.normalize(s, Normalizer.Form.NFKD)

    /** What the URL parser strips from both ends: every C0 control and the space. */
    fun trimURL(s: String): String = s.trim { it.code <= 0x20 }

    /** A number as a condition: false for 0 and NaN. */
    fun truthy(d: Double?): Boolean = d != null && d != 0.0 && !d.isNaN()
    fun truthy(s: String?): Boolean = !s.isNullOrEmpty()

    // Numbers

    /** `parseInt(text, 10)`; null for NaN. Reads the leading whitespace, sign and digits and ignores the rest. */
    fun parseInt(s: String): Double? {
        var i = 0
        while (i < s.length && isWhiteSpace(s[i])) i++
        val negative = i < s.length && s[i] == '-'
        if (i < s.length && (s[i] == '+' || s[i] == '-')) i++
        val start = i
        while (i < s.length && s[i] in '0'..'9') i++
        if (i == start) return null
        val v = if (i - start <= 15) s.substring(start, i).toLong().toDouble() else s.substring(start, i).toDouble()
        return if (negative) -v else v
    }

    /** `parseFloat(text)`; null for NaN. */
    fun parseFloat(s: String): Double? {
        var i = 0
        while (i < s.length && isWhiteSpace(s[i])) i++
        val start = i
        if (i < s.length && (s[i] == '+' || s[i] == '-')) i++
        if (s.startsWith("Infinity", i)) return if (s[start] == '-') Double.NEGATIVE_INFINITY else Double.POSITIVE_INFINITY
        fun digits(): Int {
            val from = i
            while (i < s.length && s[i] in '0'..'9') i++
            return i - from
        }
        var count = digits()
        if (i < s.length && s[i] == '.') {
            i++
            count += digits()
        }
        if (count == 0) return null
        if (i < s.length && (s[i] == 'e' || s[i] == 'E')) {
            val back = i++
            if (i < s.length && (s[i] == '+' || s[i] == '-')) i++
            if (digits() == 0) i = back
        }
        return s.substring(start, i).toDouble()
    }

    /** `Math.round`: halves go toward positive infinity. */
    fun round(x: Double): Double {
        if (x.isNaN() || x.isInfinite()) return x
        val f = floor(x)
        return if (x - f >= 0.5) f + 1 else f
    }

    /** `Number.prototype.toString()`: the fewest digits that read back as the same number. */
    fun string(d: Double): String {
        if (d.isNaN()) return "NaN"
        if (d == 0.0) return "0"
        if (d.isInfinite()) return if (d < 0) "-Infinity" else "Infinity"
        if (d < 0) return "-" + string(-d)
        if (d < 1e15 && d == floor(d)) return d.toLong().toString()
        val exact = BigDecimal(d)
        // Fifteen digits are always kept by a number of this kind, but for the very smallest.
        var shortest = exact
        for (precision in (if (d < 1e-290) 1 else 15)..17) {
            shortest = exact.round(MathContext(precision, RoundingMode.HALF_EVEN))
            if (shortest.toDouble() == d) break
        }
        shortest = shortest.stripTrailingZeros()
        val digits = shortest.unscaledValue().toString()
        val k = digits.length
        val n = k - shortest.scale()
        if (n in k..21) return digits + "0".repeat(n - k)
        if (n in 1..21) return digits.substring(0, n) + "." + digits.substring(n)
        if (n in -5..0) return "0." + "0".repeat(-n) + digits
        val e = (if (n - 1 < 0) "e-" else "e+") + abs(n - 1)
        return if (k == 1) digits + e else digits.substring(0, 1) + "." + digits.substring(1) + e
    }

    /** `Number.prototype.toFixed`. */
    fun toFixed(x: Double, fractionDigits: Int): String {
        if (x.isNaN()) return "NaN"
        if (abs(x) >= 1e21) return string(x)
        // A negative that rounds to zero keeps its sign; -0 itself has none.
        val text = BigDecimal(abs(x)).setScale(fractionDigits, RoundingMode.HALF_UP).toPlainString()
        return if (x < 0) "-$text" else text
    }

    // Dates

    /**
     * `Date.parse`, as milliseconds since 1970, or null for NaN. A date without a time is UTC, one with a time
     * and no offset is read in `timeZone`. Of the older spellings the common ones are read.
     */
    fun parseDate(s: String, timeZone: TimeZone): Double? = parseISODate(s, timeZone) ?: parseLegacyDate(s, timeZone)

    private val iso = Rx(
        """^([+-]\d{6}|\d{4})(?:-(\d{2})(?:-(\d{2}))?)?(?:(T)(\d{2}):(\d{2})(?::(\d{2})(?:\.(\d+))?)?(z|[+-]\d{2}:?\d{2})?)?$""", "i",
    )
    private val legacyNumeric = Rx(
        """^\s*(\d{4})[-/](\d{1,2})[-/](\d{1,2})(?:\s+(\d{1,2}):(\d{2})(?::(\d{2})(?:\.(\d+))?)?)?\s*(z|gmt|utc|[+-]\d{2}:?\d{2})?\s*$""",
        "i",
    )
    private val legacyMonthFirst = Rx("""^\s*(?:[a-z]+,?\s+)?([a-z]{3,9})\.?\s+(\d{1,2}),?\s+(\d{4})\s*$""", "i")
    private val legacyDayFirst = Rx("""^\s*(?:[a-z]+,?\s+)?(\d{1,2})\s+([a-z]{3,9})\.?,?\s+(\d{4})\s*$""", "i")
    private val legacySlash = Rx("""^\s*(\d{1,2})/(\d{1,2})/(\d{4})\s*$""")
    private val monthNames =
        listOf("january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december")

    private fun parseISODate(s: String, timeZone: TimeZone): Double? {
        val m = iso.firstMatch(s) ?: return null
        if (m[1] == "-000000") return null
        val offset = m[9]?.let(::offset)
        return moment(
            m[1]!!.toInt(), m.num(2) ?: 1, m.num(3) ?: 1, m.num(5) ?: 0, m.num(6) ?: 0, m.num(7) ?: 0, millis(m[8]),
            if (m[4] == null) 0 else offset, timeZone,
        )
    }

    /** `2024-6-5`, `2024/06/15 10:20`, `June 15, 2024`, `15 Jun 2024` and `6/15/2024`: read in `timeZone` unless an offset says otherwise. */
    private fun parseLegacyDate(s: String, timeZone: TimeZone): Double? {
        fun month(word: String): Int? {
            val w = lowercased(word)
            val i = monthNames.indexOfFirst { w.startsWith(it.substring(0, 3)) }
            return if (i >= 0 && (w.length == 3 || monthNames[i].startsWith(w))) i + 1 else null
        }
        legacyNumeric.firstMatch(s)?.let { m ->
            return moment(m.num(1)!!, m.num(2)!!, m.num(3)!!, m.num(4) ?: 0, m.num(5) ?: 0, m.num(6) ?: 0, millis(m[7]), m[8]?.let(::offset), timeZone)
        }
        legacyMonthFirst.firstMatch(s)?.let { m ->
            month(m[1]!!)?.let { return moment(m.num(3)!!, it, m.num(2)!!, 0, 0, 0, 0, null, timeZone) }
        }
        legacyDayFirst.firstMatch(s)?.let { m ->
            month(m[2]!!)?.let { return moment(m.num(3)!!, it, m.num(1)!!, 0, 0, 0, 0, null, timeZone) }
        }
        val m = legacySlash.firstMatch(s) ?: return null
        return moment(m.num(3)!!, m.num(1)!!, m.num(2)!!, 0, 0, 0, 0, null, timeZone)
    }

    private fun RxMatch.num(group: Int): Int? = this[group]?.toInt()
    private fun millis(fraction: String?): Int = fraction?.take(3)?.padEnd(3, '0')?.toInt() ?: 0

    /** Minutes ahead of UTC. */
    private fun offset(text: String): Int {
        val digits = text.filter { it in '0'..'9' }
        if (digits.isEmpty()) return 0
        return (if (text[0] == '-') -1 else 1) * (digits.take(2).toInt() * 60 + digits.takeLast(2).toInt())
    }

    private fun moment(
        year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int, millis: Int, offset: Int?, timeZone: TimeZone,
    ): Double? {
        // Any day from 1 to 31 is taken and carries into the next month: 30 February is 1 or 2 March.
        if (month !in 1..12 || day !in 1..31 || minute > 59 || second > 59) return null
        if (hour > 24 || (hour == 24 && (minute > 0 || second > 0 || millis > 0))) return null
        val y = (if (month <= 2) year - 1 else year).toLong()
        val era = Math.floorDiv(y, 400L)
        val yearOfEra = y - era * 400
        val dayOfYear = (153 * ((month + 9) % 12) + 2) / 5 + day - 1
        val days = era * 146097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear - 719468
        var ms = days * 86_400_000L + hour * 3_600_000L + minute * 60_000L + second * 1000L + millis
        ms -= if (offset != null) offset * 60_000L else timeZone.getOffset(ms).toLong()
        return if (abs(ms) <= 8_640_000_000_000_000L) ms.toDouble() else null
    }
}

/**
 * The moment and place rules are judged at: dates are read against it, and a film's age is counted from its year.
 * The app passes the real ones; the tests pass the moment the expected answers were made at.
 */
class StreamClock(val nowMilliseconds: Long, val year: Int, val timeZone: TimeZone) {
    /** `Date.parse`, as milliseconds, or null when it is not a date. */
    internal fun parse(s: String): Double? = JS.parseDate(s, timeZone)

    companion object {
        val system: StreamClock
            get() {
                val now = Calendar.getInstance()
                return StreamClock(now.timeInMillis, now.get(Calendar.YEAR), now.timeZone)
            }
    }
}
