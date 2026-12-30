package app.harbor.core.picker

import java.text.Normalizer

/**
 * Names as a reader sorts them: capitals, wide letters and accents aside, "2" before "10", signs before numbers
 * before letters. Its own rule and not the platform's Collator, which on Android and in the tests are two.
 */
internal object NameOrder : Comparator<String> {
    private const val signs = "_-,;:!?.'\"()[]{}@*/\\&#%`^+<=>|~$"
    private val letters = mapOf('ß' to "ss", 'æ' to "ae", 'œ' to "oe", 'ø' to "o", 'đ' to "d", 'ł' to "l", 'ı' to "i")
    private val marks = Regex("\\p{M}+")

    override fun compare(a: String, b: String): Int {
        val x = folded(a)
        val y = folded(b)
        return compareFolded(marks.replace(x, ""), marks.replace(y, "")).takeIf { it != 0 } ?: x.compareTo(y).takeIf { x != y && !sameNumbers(x, y) } ?: 0
    }

    private fun folded(s: String): String {
        val plain = Normalizer.normalize(s, Normalizer.Form.NFKD).lowercase()
        return if (plain.any { it in letters }) buildString { plain.forEach { append(letters[it] ?: it) } } else plain
    }

    /** They differ in the zeros before a number only. */
    private fun sameNumbers(x: String, y: String): Boolean = compareFolded(x, y) == 0

    private fun compareFolded(x: String, y: String): Int {
        var i = 0
        var j = 0
        while (i < x.length && j < y.length) {
            if (x[i].isDigit() && y[j].isDigit()) {
                val m = number(x, i)
                val n = number(y, j)
                (m.length - n.length).takeIf { it != 0 }?.let { return it }
                m.compareTo(n).takeIf { it != 0 }?.let { return it }
                while (i < x.length && x[i].isDigit()) i++
                while (j < y.length && y[j].isDigit()) j++
            } else {
                val c = x.codePointAt(i)
                val d = y.codePointAt(j)
                if (c != d) return place(c).compareTo(place(d))
                i += Character.charCount(c)
                j += Character.charCount(d)
            }
        }
        return (x.length - i).compareTo(y.length - j)
    }

    private fun number(s: String, from: Int): String = s.substring(from).takeWhile(Char::isDigit).trimStart('0')

    private fun place(c: Int): Long {
        val kind = when {
            Character.isWhitespace(c) || Character.isSpaceChar(c) -> 0L
            c < 128 && c.toChar() in signs -> 1L
            Character.isDigit(c) -> 3L
            Character.isLetter(c) -> 4L
            else -> 2L
        }
        return (kind shl 32) + if (kind == 1L) signs.indexOf(c.toChar()) else c
    }
}
