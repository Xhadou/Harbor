package app.harbor.core.browse

import app.harbor.core.base.trKey

/**
 * A review's words as they are shown (critics-pick/linked-review.tsx): its few signs for slanted
 * and bold text read, and the film's people in it known by number.
 */
class CriticWords(text: String, people: List<Person>) {
    /** Someone of the film's, by TMDB's number. */
    data class Person(val id: Int, val name: String)

    data class Part(
        val text: String,
        val slanted: Boolean = false,
        val bold: Boolean = false,
        /** TMDB's number of who is named. */
        val person: Int? = null,
    )

    private val found = mutableListOf<Part>()
    val parts: List<Part> get() = found

    /** Who is named, each time they are. */
    val named: List<Int> get() = found.mapNotNull { it.person }

    private val names = HashMap<String, Int>()
    private val rx: Regex?

    init {
        for (p in people) if (p.name.isNotEmpty()) names.putIfAbsent(p.name, p.id)
        // Whole names, and last names only one of them has.
        val last = HashMap<String, MutableList<Int>>()
        for (p in people) {
            val w = p.name.split(Regex("\\s+")).filter { it.isNotEmpty() }
            if (w.size > 1 && w.last().length >= 3) last.getOrPut(w.last()) { mutableListOf() }.add(p.id)
        }
        for ((l, who) in last) if (who.size == 1) names.putIfAbsent(l, who[0])
        rx = if (names.isEmpty()) {
            null
        } else {
            val any = names.keys.sortedWith(compareByDescending<String> { it.length }.thenBy { it }).joinToString("|") { Regex.escape(it) }
            Regex("(?<![\\p{L}\\p{N}_])(?:$any)(?![\\p{L}\\p{N}_])")
        }
        read(text, false, false)
    }

    private fun read(s: String, slanted: Boolean, bold: Boolean) {
        val plain = StringBuilder()
        var i = 0
        fun flush() {
            add(plain.toString(), slanted, bold)
            plain.setLength(0)
        }
        while (i < s.length) {
            val c = s[i]
            if (c == '<') {
                val br = line.matchAt(s, i)
                if (br != null) {
                    plain.append('\n')
                    i = br.range.last + 1
                    continue
                }
                val m = tag.matchAt(s, i)
                if (m != null) {
                    flush()
                    val strong = m.groupValues[1].lowercase() in listOf("b", "strong")
                    read(m.groupValues[2], slanted || !strong, bold || strong)
                    i = m.range.last + 1
                    continue
                }
            }
            if (s.startsWith("**", i)) {
                val end = s.indexOf("**", i + 2)
                if (end > i + 2) {
                    flush()
                    read(s.substring(i + 2, end), slanted, true)
                    i = end + 2
                    continue
                }
            }
            if (c == '*' || c == '_') {
                val end = s.indexOf(c, i + 1)
                if (end > i + 1) {
                    val before = if (i == 0) ' ' else s[i - 1]
                    val after = if (end + 1 < s.length) s[end + 1] else ' '
                    val opens = if (c == '*') !s[i + 1].isWhitespace() else stands(before) && stands(after)
                    if (opens) {
                        flush()
                        read(s.substring(i + 1, end), true, bold)
                        i = end + 1
                        continue
                    }
                }
            }
            plain.append(c)
            i++
        }
        flush()
    }

    /** An underscore inside a word is part of it. */
    private fun stands(c: Char) = c.isWhitespace() || c in ".,!?;:\"')(]["

    private fun add(s: String, slanted: Boolean, bold: Boolean) {
        if (s.isEmpty()) return
        var text = s
        for ((sign, c) in signs) text = text.replace(sign, c)
        fun put(t: String, who: Int? = null) {
            if (t.isEmpty()) return
            val l = found.lastOrNull()
            if (who == null && l != null && l.person == null && l.slanted == slanted && l.bold == bold) {
                found[found.size - 1] = l.copy(text = l.text + t)
            } else {
                found.add(Part(t, slanted, bold, who))
            }
        }
        val rx = rx ?: return put(text)
        // What stands in quotes is what somebody says in the film: no names are looked for there.
        val quotes = quoted.findAll(text).map { it.range }.toList()
        var at = 0
        for (hit in rx.findAll(text)) {
            if (quotes.any { hit.range.first <= it.last && it.first <= hit.range.last }) continue
            put(text.substring(at, hit.range.first))
            put(hit.value, names[hit.value])
            at = hit.range.last + 1
        }
        put(text.substring(at))
    }

    private companion object {
        val tag = Regex("<(em|i|strong|b)>([\\s\\S]*?)</\\1>", RegexOption.IGNORE_CASE)
        val line = Regex("<br\\s*/?>", RegexOption.IGNORE_CASE)
        val quoted = Regex("\"[^\"]*\"|“[^”]*”")
        val signs = listOf("&lt;" to "<", "&gt;" to ">", "&quot;" to "\"", "&#39;" to "'", "&nbsp;" to " ", "&amp;" to "&")
    }
}

/** What a person's hover card says (person-hover-card.tsx). */
object PersonWords {
    /** "Actor", from TMDB's "Acting". */
    fun trade(department: String?): String? {
        val d = department?.takeIf { it.isNotBlank() } ?: return null
        return when (d.lowercase()) {
            "acting" -> trKey("Actor")
            "directing" -> trKey("Director")
            "writing" -> trKey("Writer")
            "production" -> trKey("Producer")
            "sound" -> trKey("Composer")
            "camera" -> trKey("Cinematographer")
            else -> d
        }
    }

    /** The three of their titles most people voted on; each given as name and votes. */
    fun bestKnown(titles: List<Pair<String, Int>>): List<String> =
        titles.filter { it.first.isNotEmpty() }.sortedByDescending { it.second }.map { it.first }.distinct().take(3)

    /** The first sentences about them. */
    fun shortBio(bio: String?): String? {
        val b = bio?.replace(Regex("\\s+"), " ")?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        if (b.length <= 240) return b
        val cut = b.take(240)
        return (if (' ' in cut) cut.substringBeforeLast(' ') else cut) + "…"
    }
}
