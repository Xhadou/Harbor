package app.harbor.core.subtitles

import app.harbor.core.streams.JS
import app.harbor.core.streams.Rx
import java.nio.ByteBuffer
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction
import java.text.Normalizer
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * A subtitle's bytes as text (subtitles/encoding.ts). Many are in the old single-byte encodings of their language
 * and say so nowhere, so the likely ones are tried and the most readable one wins.
 */
class SubtitleText(bytes: ByteArray, declared: String? = null, lang: String? = null) {
    val text: String
    val encoding: String
    val score: Double
    val healthy: Boolean

    init {
        fun head(vararg b: Int) = bytes.size >= b.size && b.indices.all { bytes[it] == b[it].toByte() }
        val bom = when {
            head(0xFF, 0xFE) -> "utf-16le" to 2
            head(0xFE, 0xFF) -> "utf-16be" to 2
            head(0xEF, 0xBB, 0xBF) -> "utf-8" to 3
            else -> null
        }
        val body = bytes.copyOfRange(bom?.second ?: 0, bytes.size)
        val valid = (bom == null || bom.first == "utf-8") && isUTF8(body)
        val asked = declared?.takeIf { it.isNotEmpty() }?.let(::label)
        val tried = mutableListOf<Tried>()
        fun attempt(e: String) {
            decode(body, e)?.let { tried += assess(it, e, asked, lang, valid) }
        }
        var best: Tried? = null
        if (bom != null) {
            attempt(bom.first)
            best = tried.firstOrNull()
        } else if (valid) {
            attempt("utf-8")
            best = tried.firstOrNull()
        } else {
            val old = if (isArabic(lang)) listOf("windows-1256", "iso-8859-6", "windows-1252") else listOf("windows-1252", "windows-1256", "iso-8859-6")
            for (e in (listOfNotNull(asked, "utf-8") + old).distinct()) attempt(e)
            for (t in tried) if (best == null || t.score > best.score) best = t
        }
        val pick = best ?: assess("", "utf-8", asked, lang, false)
        // Arabic's two old encodings can both read well and mean different letters.
        var unsure = false
        if (bom == null && asked == null && isArabic(lang) && !valid) {
            val w = tried.firstOrNull { it.encoding == "windows-1256" }
            val i = tried.firstOrNull { it.encoding == "iso-8859-6" }
            if (w != null && i != null) unsure = w.text != i.text && abs(w.score - i.score) < 0.012
        }
        text = pick.text
        encoding = pick.encoding
        score = pick.score
        healthy = !unsure && pick.score >= 0.72 && pick.replaced == 0 && pick.controls == 0
    }

    private class Tried(val text: String, val encoding: String, val score: Double, val replaced: Int, val controls: Int)

    private companion object {
        val commonWords = setOf(
            "أنا", "أنت", "إلى", "الآن", "التي", "الذي", "السلام", "الله", "في", "كان", "لا", "لكن", "لم", "لن", "ما", "من", "هذا", "هذه",
            "هو", "هي", "وهو", "يا", "سلام", "عالم", "العالم", "بالعالم", "مرحبا",
        )
        val sequences = listOf(
            "ال", "لا", "بال", "وال", "لل", "من", "في", "على", "إلى", "أن", "إن", "ما", "هو", "هي", "هذا", "هذه", "كان", "مر", "رح", "حب",
            "عا", "عال", "الم",
        ).map { Rx(it) }
        val marks = Rx("[\\u0610-\\u061a\\u0640\\u064b-\\u065f\\u0670\\u06d6-\\u06ed]", "u")
        val arabicWord = Rx("""\p{Script=Arabic}{2,}""", "u")
        val mojibake = Rx("(?:Ã.|Â.|â.|Ø.|Ù.)", "u")
        val srtTime = Rx("""\d{1,2}:\d{2}:\d{2}[,.]\d{1,3}\s*-->""")
        val assTime = Rx("""^Dialogue:[^\n]*,\d+:\d{2}:\d{2}\.\d{1,3},""", "im")
        val farsi = mapOf(0x8A to "ٹ", 0x8F to "ڈ", 0x98 to "ک", 0x9A to "ڑ", 0x9F to "ں", 0xAA to "ھ", 0xC0 to "ہ", 0xFF to "ے")

        fun label(raw: String): String = when (val n = JS.lowercased(JS.trim(raw)).replace('_', '-')) {
            "utf8" -> "utf-8"
            "utf16le", "utf-16" -> "utf-16le"
            "utf16be" -> "utf-16be"
            "cp1256", "windows1256" -> "windows-1256"
            "cp1252", "windows1252" -> "windows-1252"
            "iso8859-6", "iso-8859-6-i" -> "iso-8859-6"
            else -> n
        }

        fun isArabic(lang: String?): Boolean {
            val n = JS.lowercased(JS.trim(lang ?: "")).replace('_', '-')
            return n == "ar" || n == "ara" || n == "arabic" || n.startsWith("ar-")
        }

        fun isUTF8(b: ByteArray): Boolean = runCatching {
            Charsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT).onUnmappableCharacter(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(b))
        }.isSuccess

        /** The bytes in one encoding, with U+FFFD where it has no such byte; null for an encoding that isn't known. */
        fun decode(bytes: ByteArray, encoding: String): String? {
            if (encoding == "utf-8") return String(bytes, Charsets.UTF_8)
            if (encoding == "utf-16le" || encoding == "utf-16be") {
                val big = encoding == "utf-16be"
                val out = StringBuilder(bytes.size / 2 + 1)
                var i = 0
                while (i + 1 < bytes.size) {
                    val a = bytes[i].toInt() and 0xFF
                    val b = bytes[i + 1].toInt() and 0xFF
                    out.append((if (big) (a shl 8) or b else (b shl 8) or a).toChar())
                    i += 2
                }
                if (i < bytes.size) out.append('\uFFFD')
                return out.toString()
            }
            val set = runCatching { Charset.forName(encoding) }.getOrNull() ?: return null
            val whole = String(bytes, set)
            if ('\uFFFD' !in whole || encoding !in listOf("windows-1252", "windows-1256", "iso-8859-6")) return whole
            val table = Array(256) { b ->
                val c = String(byteArrayOf(b.toByte()), set)
                when {
                    c.isNotEmpty() && c != "\uFFFD" -> c
                    encoding == "windows-1252" -> b.toChar().toString()
                    encoding == "windows-1256" -> farsi[b] ?: "\uFFFD"
                    else -> "\uFFFD"
                }
            }
            return buildString { for (b in bytes) append(table[b.toInt() and 0xFF]) }
        }

        fun arabicSense(text: String): Double {
            val words = arabicWord.allMatches(marks.replaceAll(Normalizer.normalize(text, Normalizer.Form.NFKC), "")).map { it[0]!! }
            if (words.isEmpty()) return 0.0
            val common = words.count { it in commonWords }.toDouble() / words.size
            val joined = words.joinToString(" ")
            val hits = sequences.sumOf { it.allMatches(joined).size }
            return common * 0.7 + min(1.0, hits / max(2.0, joined.length / 3.0)) * 0.3
        }

        fun isControl(c: Int): Boolean = c != 10 && c != 13 && c != 9 && (c < 0x20 || c in 0x7F..0x9F)

        fun assess(text: String, encoding: String, declared: String?, lang: String?, validUTF8: Boolean): Tried {
            var count = 0
            var content = 0
            var replaced = 0
            var controls = 0
            var badContent = 0
            var letters = 0
            var arabic = 0
            var i = 0
            while (i < text.length) {
                val s = text.codePointAt(i)
                i += Character.charCount(s)
                count++
                val space = s < 0x10000 && JS.isWhiteSpace(s.toChar())
                val control = isControl(s)
                if (!space) content++
                if (s == 0xFFFD) replaced++
                if (control) controls++
                if (!space && (control || s == 0xFFFD)) badContent++
                if (Character.isLetter(s)) letters++
                if (s >= 0x600 && Character.UnicodeScript.of(s) == Character.UnicodeScript.ARABIC) arabic++
            }
            val per = max(1, content).toDouble()
            val broken = mojibake.allMatches(text).size
            val printable = (content - badContent) / per
            val share = arabic.toDouble() / max(1, letters)
            val arabicWanted = isArabic(lang)
            val said = JS.trim(lang ?: "").isNotEmpty()
            var score = 0.16 + printable * 0.64
            if (replaced > 0) score -= 0.32 + min(0.4, replaced / per)
            score -= min(0.5, controls.toDouble() / max(1, count) * 6)
            score -= min(0.35, broken / per * 8)
            if (srtTime.test(text) || assTime.test(text)) score += 0.06
            if (!said && share >= 0.25) score += 0.03
            if (said && !arabicWanted && share >= 0.25) score -= 0.08
            if (declared == encoding) score += 0.07
            if (encoding == "utf-8" && validUTF8) score += 0.08
            if (arabicWanted) {
                if (share >= 0.25) score += 0.05 else if (letters >= 8) score -= 0.18
                if (letters >= 8) score -= (1 - share) * 0.08
                score += arabicSense(text) * 0.08
            }
            return Tried(text, encoding, min(1.0, max(0.0, score)), replaced, controls)
        }
    }
}
