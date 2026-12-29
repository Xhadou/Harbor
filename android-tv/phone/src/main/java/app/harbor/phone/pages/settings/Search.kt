package app.harbor.phone.pages.settings

import java.text.Normalizer

/** Settings' search (SettingsSearch.swift): names and explanations, forgiving a slip and another word for the same. */
class SettingsSearch(private val entries: List<Entry>) {
    /** [label]: the row's name in the app's language; [words]: the rest it can be found by. */
    class Entry(val label: String, val words: List<String> = emptyList())
    private class Indexed(val hay: String, val tokens: List<String>)

    private val indexed = entries.map { e ->
        val hay = (listOf(e.label) + e.words).joinToString("\n", transform = ::normalize)
        Indexed(hay, tokens(hay))
    }
    private val vocabulary = indexed.flatMap { it.tokens }.toSet()

    /** Indices of the entries that match, best first; entries alike keep their order. */
    fun matches(query: String): List<Int> {
        val needle = needle(query)
        if (needle.isEmpty()) return emptyList()
        val required = required(needle)
        return indexed.indices.filter { i ->
            val e = indexed[i]
            e.hay.contains(needle) || (required.isNotEmpty() && required.count { hits(it, e) } >= required.size - required.size / 4)
        }.map { it to rank(needle, entries[it]) }.sortedWith(compareBy({ it.second }, { it.first })).map { it.first }
    }

    private fun required(needle: String): List<String> {
        val words = tokens(needle).filter { w -> forms(w).none { it in filler } }
        val known = words.filter { w -> forms(w).any { it in vocabulary } || fuzzy(w, vocabulary) || synonymsOf(w).any { it in vocabulary } }
        val candidates = known.ifEmpty { words }
        return candidates.filter { it !in searchWeakWords }.ifEmpty { candidates }
    }

    private fun rank(needle: String, e: Entry): Double {
        val name = normalize(e.label)
        val words = e.words.map(::normalize)
        val tier = when {
            name == needle -> 0
            name.startsWith(needle) -> 1
            needle in name -> 2
            needle in words -> 3
            words.any { it.startsWith(needle) } -> 4
            else -> 5
        }
        val length = name.length / 500.0
        if (tier < 5) return tier * 1000 + (name.indexOf(needle).takeIf { it >= 0 } ?: 200) + length
        val asked = tokens(needle).filter { w -> forms(w).none { it in filler } }
        val nameTokens = tokens(name)
        val said = asked.filter { w -> forms(w).any { it in name } || fuzzy(w, nameTokens) }
        val meant = asked.filter { it !in said && means(it, nameTokens) }
        return 5000 - said.size * 100.0 - meant.size * 60.0 + length
    }

    private companion object {
        val filler = ("a an the my me i is are was be to of on in at for and or it its this that these those with from by how do does did can cant dont doesnt wont " +
            "when why what where which who not no so too very just get got keep turn want wants need needs please make makes off").split(' ').toSet()
        val marks = Regex("\\p{Mn}+|['\u2018\u2019\u201A\u201B\u2032\u2035]")
        val quotes = Regex("[\"\u201C\u201D\u201E\u201F\u2033\u2036]")
        val spaces = Regex("[\\s\\p{Z}]+")

        fun normalize(s: String): String =
            Normalizer.normalize(s.lowercase(), Normalizer.Form.NFD).replace(marks, "").replace(quotes, " ").split(spaces).filter { it.isNotEmpty() }.joinToString(" ")

        fun tokens(s: String): List<String> = s.split(Regex("[^\\p{L}\\p{M}\\p{N}]+")).filter { it.length > 1 }

        fun needle(query: String): String {
            var s = " ${normalize(query)} "
            for ((from, to) in searchPhrases) s = s.replace(" $from ", " $to ")
            return s.trim()
        }

        fun forms(w: String): List<String> = if (w.length > 3 && w.endsWith("s")) listOf(w, w.dropLast(1)) else listOf(w)

        val synonyms: Map<String, List<String>> = buildMap<String, MutableList<String>> {
            for (line in searchConcepts) for (w in line) getOrPut(w) { mutableListOf() }.let { out -> out += line.filter { it != w && it !in out } }
        }

        /** Other words for the same idea; a word on no line is first read as a misspelling of one. */
        fun synonymsOf(word: String): List<String> {
            for (f in forms(word)) synonyms[f]?.let { return it }
            val budget = budget(word)
            if (budget == 0) return emptyList()
            for (line in searchConcepts) for (known in line) if (distance(word, known, budget) <= budget) return listOf(known) + synonyms[known].orEmpty()
            return emptyList()
        }

        fun means(word: String, tokens: List<String>): Boolean {
            val other = synonymsOf(word)
            return other.isNotEmpty() && tokens.any { t -> forms(t).any { it in other } }
        }

        fun hits(word: String, e: Indexed): Boolean = forms(word).any { it in e.hay } || fuzzy(word, e.tokens) || means(word, e.tokens)

        fun budget(w: String): Int = if (w.length >= 8) 2 else if (w.length >= 4) 1 else 0

        fun fuzzy(word: String, candidates: Iterable<String>): Boolean {
            val max = budget(word)
            return max > 0 && candidates.any { distance(word, it, max) <= max }
        }

        /** Edits (and swaps of neighbours) from one word to the other; over [max] it stops counting. */
        fun distance(a: String, b: String, max: Int): Int {
            if (kotlin.math.abs(a.length - b.length) > max) return max + 1
            if (a.isEmpty() || b.isEmpty()) return maxOf(a.length, b.length)
            var before = IntArray(0)
            var last = IntArray(b.length + 1) { it }
            for (i in 1..a.length) {
                val row = IntArray(b.length + 1).also { it[0] = i }
                for (j in 1..b.length) {
                    var v = minOf(last[j] + 1, row[j - 1] + 1, last[j - 1] + if (a[i - 1] == b[j - 1]) 0 else 1)
                    if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) v = minOf(v, before[j - 2] + 1)
                    row[j] = v
                }
                if (row.min() > max) return max + 1
                before = last
                last = row
            }
            return last[b.length]
        }
    }
}
