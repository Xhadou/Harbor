package app.harbor.core.streams

import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicReferenceArray
import java.util.regex.Matcher
import java.util.regex.Pattern

// The rules were written against JavaScript's regular expressions. Java's differ from them, and Android's (ICU)
// differ from Java's: \b, \w, \s, "ignore case" and $ mean three things in three places. So a pattern is given here
// as JavaScript has it, and handed on with every one of those written out: \w as [0-9A-Z_a-z], \b as what stands
// before and after it, a letter in either case as [xX]. What is left means the same everywhere.

/** The text patterns run over, with what makes most patterns cheap to rule out. Made once per text, for one thread. */
internal class Hay(val text: String) {
    val length: Int get() = text.length
    val ascii: Boolean = text.all { it.code < 128 }
    private var pairs: LongArray? = null
    private val singles = LongArray(4)

    private fun build(): LongArray {
        val out = LongArray(64)
        var before = -1
        for (ch in text) {
            var c = ch.code
            if (c in 0x41..0x5A) c += 0x20
            singles[(c and 255) shr 6] = singles[(c and 255) shr 6] or (1L shl (c and 63))
            if (before >= 0) {
                val bit = pair(before, c)
                out[bit shr 6] = out[bit shr 6] or (1L shl (bit and 63))
            }
            before = c
        }
        pairs = out
        return out
    }

    private fun pair(a: Int, b: Int): Int = (a * 61 + b) and 4095

    /** Whether the literal (ASCII letters of it in lower case) could be in the text. False: it certainly is not. */
    fun mayContain(literal: String): Boolean {
        val pairs = pairs ?: build()
        val first = literal[0].code and 255
        if (singles[first shr 6] and (1L shl (first and 63)) == 0L) return false
        for (i in 1 until literal.length) {
            val bit = pair(literal[i - 1].code, literal[i].code)
            if (pairs[bit shr 6] and (1L shl (bit and 63)) == 0L) return false
        }
        return true
    }
}

/** Where a pattern matched: group 0 is the whole match. */
internal class RxMatch(private val text: String, private val caps: IntArray) {
    val start: Int get() = caps[0]
    val end: Int get() = caps[1]
    val groups: Int get() = caps.size / 2
    fun startOf(group: Int): Int = caps[2 * group]
    fun endOf(group: Int): Int = caps[2 * group + 1]

    /** Null for a group that took no part. */
    operator fun get(group: Int): String? = if (caps[2 * group] < 0) null else text.substring(caps[2 * group], caps[2 * group + 1])
}

/** A pattern as in a JavaScript regex literal, with flags from `imsu`. Compiled once, for any thread. */
internal class Rx(val source: String, flags: String = "") {
    private val unicode = 'u' in flags
    private val pattern: Pattern
    /** One of these is in every text that matches. */
    private val required: List<String>?
    private val starts: Starts?
    /** Making a matcher is most of the work on a phone, so the last ones are kept, apart for threads that read side by side. */
    private val spare = AtomicReferenceArray<Matcher?>(SPARE)

    init {
        val writer = RxWriter(source, flags)
        pattern = Pattern.compile(writer.java)
        required = writer.required
        starts = writer.starts
    }

    val java: String get() = pattern.pattern()

    private inline fun <T> matching(text: String, work: (Matcher) -> T): T {
        val at = (Thread.currentThread().id and (SPARE - 1L)).toInt()
        val m = spare.getAndSet(at, null)?.reset(text) ?: pattern.matcher(text)
        try {
            return work(m)
        } finally {
            spare.set(at, m)
        }
    }

    private fun mayMatch(h: Hay): Boolean {
        val required = required ?: return true
        for (literal in required) if (h.mayContain(literal)) return true
        return false
    }

    fun test(h: Hay): Boolean = mayMatch(h) && test(h.text)
    fun test(text: String): Boolean = next(text, 0).let { at -> at >= 0 && matching(text) { it.find(at) } }

    /** Where it is worth starting to look from there on; -1: nowhere. */
    private fun next(text: String, from: Int): Int = if (starts == null) from else starts.next(text, from)

    fun firstMatch(h: Hay): RxMatch? = if (mayMatch(h)) firstMatch(h.text) else null
    fun firstMatch(text: String): RxMatch? {
        val at = next(text, 0)
        return if (at < 0) null else matching(text) { if (it.find(at)) read(text, it) else null }
    }

    private fun read(text: String, m: Matcher): RxMatch {
        val caps = IntArray(2 * (m.groupCount() + 1))
        for (g in 0..m.groupCount()) {
            caps[2 * g] = m.start(g)
            caps[2 * g + 1] = m.end(g)
        }
        return RxMatch(text, caps)
    }

    /** Every match, as `matchAll` finds them. */
    fun allMatches(h: Hay): List<RxMatch> = if (mayMatch(h)) allMatches(h.text) else emptyList()
    fun allMatches(text: String): List<RxMatch> {
        var from = next(text, 0)
        if (from < 0) return emptyList()
        return matching(text) { m ->
            val out = ArrayList<RxMatch>()
            while (from in 0..text.length && m.find(from)) {
                out += read(text, m)
                from = m.end()
                if (m.end() == m.start()) from += if (unicode && from + 1 < text.length && Character.isSurrogatePair(text[from], text[from + 1])) 2 else 1
                if (from <= text.length) from = next(text, from)
            }
            out
        }
    }

    /** `text.replace(/…/g, with)`, where `with` holds no `$`. */
    fun replaceAll(text: String, with: String): String {
        val all = allMatches(text)
        if (all.isEmpty()) return text
        val out = StringBuilder(text.length)
        var last = 0
        for (m in all) {
            out.append(text, last, m.start).append(with)
            last = m.end
        }
        return out.append(text, last, text.length).toString()
    }

    /** `text.replace(/…/, with)`: the first match only. */
    fun replaceFirst(text: String, with: String): String {
        val m = firstMatch(text) ?: return text
        return text.substring(0, m.start) + with + text.substring(m.end)
    }

    companion object {
        private const val SPARE = 8
        private val made = ConcurrentHashMap<String, Rx>()

        /** For a pattern with a number of the moment in it, as an episode's: made once while it is in use. */
        fun of(pattern: String, flags: String = ""): Rx {
            if (made.size > 200) made.clear()
            return made.getOrPut("$flags/$pattern") { Rx(pattern, flags) }
        }
    }
}

/**
 * Where a pattern can start: which two characters its matches begin with, and what has to stand before them. Few
 * places in a text will do, and finding none is far cheaper than a search. Characters from 128 on count as one.
 */
private class Starts(private val pairs: Array<LongArray>, private val atWordEdge: Boolean, private val atStart: Boolean) {
    fun next(text: String, from: Int): Int {
        if (atStart) return if (from == 0 && fits(text, 0)) 0 else -1
        for (i in from until text.length) if (fits(text, i)) return i
        return -1
    }

    private fun fits(text: String, i: Int): Boolean {
        if (i >= text.length) return false
        val row = pairs[kind(text[i])]
        val second = if (i + 1 < text.length) kind(text[i + 1]) else END
        if (row[second shr 6] and (1L shl (second and 63)) == 0L) return false
        if (!atWordEdge || text[i].code > 127) return true
        val before = if (i > 0) text[i - 1] else ' '
        return before.code > 127 || isWord(before) != isWord(text[i])
    }

    private fun isWord(c: Char): Boolean = c in 'a'..'z' || c in 'A'..'Z' || c in '0'..'9' || c == '_'

    companion object {
        const val END = 129
        fun kind(c: Char): Int = minOf(c.code, 128)
    }
}

/** Reads a JavaScript pattern and writes it out for Java's and Android's engines alike. */
private class RxWriter(private val p: String, flags: String) {
    private val ignoreCase = 'i' in flags
    private val multiline = 'm' in flags
    private val dotAll = 's' in flags
    private val unicode = 'u' in flags
    private var i = 0

    /** What a character may be: the ranges, and Unicode properties as both engines know them. */
    private class Chars(val ranges: List<IntRange>, val props: List<String> = emptyList(), val negated: Boolean = false)

    private sealed interface Node
    private data object Empty : Node
    private data object Begin : Node
    private data object End : Node
    private class Bound(val negated: Boolean) : Node
    private class One(val chars: Chars, val literal: Int? = null) : Node
    private class Seq(val items: List<Node>) : Node
    private class Alt(val items: List<Node>) : Node
    private class Group(val body: Node, val captures: Boolean) : Node
    private class Look(val body: Node, val opening: String) : Node
    private class Rep(val body: Node, val min: Int, val max: Int?, val lazy: Boolean) : Node

    /** Under `iu` the long s and the Kelvin sign are an s and a k. */
    private val word: List<IntRange> = listOf(0x30..0x39, 0x41..0x5A, 0x5F..0x5F, 0x61..0x7A) +
        if (ignoreCase && unicode) listOf(0x17F..0x17F, 0x212A..0x212A) else emptyList()
    private val wordText = ranges(word)

    val java: String
    val required: List<String>?
    val starts: Starts?

    init {
        val tree = alternatives()
        check(i == p.length) { "/$p/ can't be read at $i" }
        java = StringBuilder().also { write(tree, it) }.toString()
        required = required(tree)
        val lead = lead(tree)
        starts = if (lead.empty) null else Starts(lead.closed(), opensWith(tree) { it is Bound && !it.negated }, !multiline && opensWith(tree) { it is Begin })
    }

    // Reading

    private fun fail(): Nothing = error("/$p/ can't be read at $i")
    private fun peek(s: String) = p.startsWith(s, i)
    private fun eat(s: String): Boolean = peek(s).also { if (it) i += s.length }

    private fun alternatives(): Node {
        val out = mutableListOf(sequence())
        while (eat("|")) out += sequence()
        return out.singleOrNull() ?: Alt(out)
    }

    private fun sequence(): Node {
        val out = mutableListOf<Node>()
        while (i < p.length && p[i] != '|' && p[i] != ')') out += repeated(atom())
        return if (out.isEmpty()) Empty else out.singleOrNull() ?: Seq(out)
    }

    private fun repeated(body: Node): Node {
        val (min, max) = when {
            i >= p.length -> return body
            eat("*") -> 0 to null
            eat("+") -> 1 to null
            eat("?") -> 0 to 1
            else -> {
                val m = COUNT.matcher(p).region(i, p.length)
                if (!m.lookingAt()) return body
                i = m.end()
                val least = m.group(1)!!.toInt()
                least to if (m.group(2) == null) least else m.group(3)!!.toIntOrNull()
            }
        }
        return Rep(body, min, max, lazy = eat("?"))
    }

    private fun atom(): Node {
        when {
            eat("(?:") -> return Group(closed(), captures = false)
            eat("(?=") -> return Look(closed(), "(?=")
            eat("(?!") -> return Look(closed(), "(?!")
            eat("(?<=") -> return Look(closed(), "(?<=")
            eat("(?<!") -> return Look(closed(), "(?<!")
            peek("(?") -> fail()
            eat("(") -> return Group(closed(), captures = true)
            eat("[") -> return One(set())
            eat("^") -> return Begin
            eat("$") -> return End
            eat(".") -> return One(if (dotAll) Chars(listOf(0..0x10FFFF)) else Chars(LINE_ENDS, negated = true))
            eat("\\b") -> return Bound(false)
            eat("\\B") -> return Bound(true)
        }
        if (p[i] == '\\') shorthand()?.let { return One(it) }
        val c = character()
        return One(Chars(cases(c..c)), literal = c)
    }

    private fun closed(): Node = alternatives().also { if (!eat(")")) fail() }

    private fun shorthand(): Chars? {
        if (i + 1 >= p.length) fail()
        val (ranges, negated) = when (p[i + 1]) {
            'd' -> DIGITS to false
            'D' -> DIGITS to true
            'w' -> word to false
            'W' -> word to true
            's' -> SPACES to false
            'S' -> SPACES to true
            'p' -> {
                val end = p.indexOf('}', i)
                val name = p.substring(i + 3, end)
                i = end + 1
                return if (name == "DI") Chars(IGNORABLE) else Chars(emptyList(), listOf("\\p{$name}"))
            }
            else -> return null
        }
        i += 2
        return if (negated) Chars(without(ranges)) else Chars(ranges)
    }

    private fun character(): Int {
        if (p[i] != '\\') return p.codePointAt(i).also { i += Character.charCount(it) }
        val e = p[i + 1]
        i += 2
        fun hex(n: Int): Int = p.substring(i, i + n).toInt(16).also { i += n }
        return when (e) {
            'n' -> 0x0A
            'r' -> 0x0D
            't' -> 0x09
            'v' -> 0x0B
            'f' -> 0x0C
            '0' -> 0
            'x' -> hex(2)
            'u' -> if (eat("{")) {
                val end = p.indexOf('}', i)
                p.substring(i, end).toInt(16).also { i = end + 1 }
            } else {
                val high = hex(4)
                // Both halves of one character, written apart.
                if (high in 0xD800..0xDBFF && peek("\\u") && p.substring(i + 2, i + 6).toIntOrNull(16) in 0xDC00..0xDFFF) {
                    i += 2
                    0x10000 + ((high - 0xD800) shl 10) + (hex(4) - 0xDC00)
                } else high
            }
            else -> if (e.isLetterOrDigit()) fail() else e.code
        }
    }

    private fun set(): Chars {
        val negated = eat("^")
        val ranges = mutableListOf<IntRange>()
        val props = mutableListOf<String>()
        while (!eat("]")) {
            if (i >= p.length) fail()
            val many = if (p[i] == '\\') shorthand() else null
            if (many != null) {
                ranges += many.ranges
                props += many.props
                continue
            }
            val from = if (eat("\\b")) 8 else character()
            // A dash at the end, or before one of the shorthands, is a dash.
            val spans = peek("-") && i + 1 < p.length && p[i + 1] != ']' && !(p[i + 1] == '\\' && p[i + 2] in "dDwWsSp")
            if (spans) i++
            ranges += cases(from..if (spans) character() else from)
        }
        return Chars(ranges, props, negated)
    }

    /** The range, with the other case of what is in it where case is ignored. */
    private fun cases(r: IntRange): List<IntRange> {
        if (!ignoreCase) return listOf(r)
        val out = mutableListOf(r)
        for (c in maxOf(r.first, 0x41)..minOf(r.last, 0x5A)) out += (c + 0x20)..(c + 0x20)
        for (c in maxOf(r.first, 0x61)..minOf(r.last, 0x7A)) out += (c - 0x20)..(c - 0x20)
        if (unicode && ('s'.code in r || 'S'.code in r)) out += 0x17F..0x17F
        if (unicode && ('k'.code in r || 'K'.code in r)) out += 0x212A..0x212A
        if (unicode && 0x17F in r) out += listOf('s'.code..'s'.code, 'S'.code..'S'.code)
        if (unicode && 0x212A in r) out += listOf('k'.code..'k'.code, 'K'.code..'K'.code)
        if (r.last > 127 && r.last - r.first < 128) {
            for (c in maxOf(r.first, 128)..r.last) {
                for (other in intArrayOf(Character.toUpperCase(c), Character.toLowerCase(c), Character.toLowerCase(Character.toUpperCase(c)))) {
                    if (other != c && other > 127) out += other..other
                }
            }
        }
        return out
    }

    // Writing

    private fun write(n: Node, out: StringBuilder) {
        when (n) {
            Empty -> Unit
            Begin -> out.append(if (multiline) "(?:\\A|(?<=${ranges(LINE_ENDS)}))" else "\\A")
            End -> out.append(if (multiline) "(?:\\z|(?=${ranges(LINE_ENDS)}))" else "\\z")
            is Bound -> bound(n.negated, null, null, out)
            is One -> out.append(text(n))
            is Seq -> n.items.forEachIndexed { at, x ->
                if (x is Bound) bound(x.negated, lastOf(n.items.subList(0, at)), firstOf(n.items.subList(at + 1, n.items.size)), out) else write(x, out)
            }
            is Alt -> n.items.forEachIndexed { at, x ->
                if (at > 0) out.append('|')
                write(x, out)
            }
            is Group -> {
                out.append(if (n.captures) "(" else "(?:")
                write(n.body, out)
                out.append(')')
            }
            is Look -> {
                out.append(n.opening)
                write(n.body, out)
                out.append(')')
            }
            is Rep -> {
                val bare = n.body is One || n.body is Group
                if (!bare) out.append("(?:")
                write(n.body, out)
                if (!bare) out.append(')')
                out.append(
                    when {
                        n.min == 0 && n.max == null -> "*"
                        n.min == 1 && n.max == null -> "+"
                        n.min == 0 && n.max == 1 -> "?"
                        else -> "{${n.min}${if (n.max == n.min) "" else ",${n.max ?: ""}"}}"
                    },
                )
                if (n.lazy) out.append('?')
            }
        }
    }

    private fun text(n: One): String {
        val c = n.chars
        val only = c.ranges.singleOrNull()?.takeIf { it.first == it.last && c.props.isEmpty() && !c.negated }
        if (only != null) return escaped(only.first)
        return ranges(c.ranges, c.props, c.negated)
    }

    private fun ranges(ranges: List<IntRange>, props: List<String> = emptyList(), negated: Boolean = false): String {
        val out = StringBuilder(if (negated) "[^" else "[")
        for (r in merged(ranges)) {
            out.append(escaped(r.first))
            if (r.last > r.first + 1) out.append('-')
            if (r.last > r.first) out.append(escaped(r.last))
        }
        props.forEach(out::append)
        return out.append(']').toString()
    }

    private fun escaped(c: Int): String =
        if (c < 128 && Character.isLetterOrDigit(c)) c.toChar().toString() else "\\x{${c.toString(16)}}"

    private fun merged(ranges: List<IntRange>): List<IntRange> {
        val out = mutableListOf<IntRange>()
        for (r in ranges.sortedBy { it.first }) {
            val last = out.lastOrNull()
            if (last != null && r.first <= last.last + 1) out[out.size - 1] = last.first..maxOf(last.last, r.last) else out += r
        }
        return out
    }

    private fun without(ranges: List<IntRange>): List<IntRange> {
        val out = mutableListOf<IntRange>()
        var from = 0
        for (r in merged(ranges)) {
            if (r.first > from) out += from until r.first
            from = r.last + 1
        }
        if (from <= 0x10FFFF) out += from..0x10FFFF
        return out
    }

    // Word boundaries. Most stand beside a letter, which leaves only the other side to look at.

    private enum class Side { word, other, unknown }

    private fun bound(negated: Boolean, before: Side?, after: Side?, out: StringBuilder) {
        val w = wordText
        // What the side that isn't known has to be.
        val wantsWord = { known: Side -> (known == Side.word) == negated }
        when {
            after != null && after != Side.unknown -> out.append(if (wantsWord(after)) "(?<=$w)" else "(?<!$w)")
            before != null && before != Side.unknown -> out.append(if (wantsWord(before)) "(?=$w)" else "(?!$w)")
            negated -> out.append("(?:(?<=$w)(?=$w)|(?<!$w)(?!$w))")
            else -> out.append("(?:(?<=$w)(?!$w)|(?<!$w)(?=$w))")
        }
    }

    private fun side(c: Chars): Side {
        if (c.props.isNotEmpty()) return Side.unknown
        val ranges = if (c.negated) without(c.ranges) else merged(c.ranges)
        fun isWord(r: IntRange) = merged(word).any { r.first >= it.first && r.last <= it.last }
        return when {
            ranges.all(::isWord) -> Side.word
            ranges.none { r -> word.any { r.first <= it.last && it.first <= r.last } } -> Side.other
            else -> Side.unknown
        }
    }

    /** What the items surely begin with; null: they can be empty, and nothing is known. */
    private fun firstOf(items: List<Node>): Side? = edge(items) { first(it) }
    private fun lastOf(items: List<Node>): Side? = edge(items.asReversed()) { last(it) }

    private fun edge(items: List<Node>, of: (Node) -> Side?): Side? {
        for (x in items) {
            // Takes no room, so what stands behind it stands here too.
            if (x is Look || x is Bound || x is Begin || x is End || x is Empty) continue
            return of(x)
        }
        return null
    }

    private fun first(n: Node): Side? = within(n) { firstOf(it) }
    private fun last(n: Node): Side? = within(n) { lastOf(it) }

    private fun within(n: Node, seq: (List<Node>) -> Side?): Side? = when (n) {
        is One -> side(n.chars)
        is Seq -> seq(n.items)
        is Alt -> n.items.map { within(it, seq) }.let { all -> all.first().takeIf { a -> a != null && all.all { it == a } } }
        is Group -> within(n.body, seq)
        is Rep -> if (n.min > 0) within(n.body, seq) else null
        else -> null
    }

    // What a match begins with

    /** The first two characters of what a node can match: nothing, one of `ones`, or two and more. A bit for each kind. */
    private class Lead(val empty: Boolean, val ones: LongArray = LongArray(3), val twos: Array<LongArray> = Array(129) { NONE }) {
        private fun firsts(): LongArray = ones.copyOf().also { f -> for (a in 0..128) if (twos[a].any { it != 0L }) f.add(a) }

        fun or(o: Lead) = Lead(empty || o.empty, union(ones, o.ones), Array(129) { union(twos[it], o.twos[it]) })

        fun then(o: Lead): Lead {
            val next = o.firsts()
            // What counts as one character may be the first half of one.
            val nextOfOther = next.copyOf().also { it.add(128) }
            return Lead(
                empty && o.empty,
                union(if (empty) o.ones else NONE, if (o.empty) ones else NONE),
                Array(129) { a -> union(union(twos[a], if (empty) o.twos[a] else NONE), if (!ones.has(a)) NONE else if (a == 128) nextOfOther else next) },
            )
        }

        /** After a match of one character, anything can stand, or the end. */
        fun closed(): Array<LongArray> = Array(129) { a -> if (ones.has(a)) ANY else twos[a] }

        companion object {
            val NONE = LongArray(3)
            val ANY = LongArray(3) { -1L }
            fun LongArray.has(i: Int) = this[i shr 6] and (1L shl (i and 63)) != 0L
            fun LongArray.add(i: Int) { this[i shr 6] = this[i shr 6] or (1L shl (i and 63)) }
            fun union(a: LongArray, b: LongArray): LongArray = if (a === NONE) b else if (b === NONE) a else LongArray(3) { a[it] or b[it] }
        }
    }

    private fun lead(n: Node): Lead = when (n) {
        is One -> Lead(empty = false, ones = kinds(n.chars))
        is Seq -> n.items.map(::lead).reduce(Lead::then)
        is Alt -> n.items.map(::lead).reduce(Lead::or)
        is Group -> lead(n.body)
        is Rep -> lead(n.body).let { one ->
            val two = one.then(one)
            val least = if (n.min == 0) Lead(empty = true) else if (n.min == 1) one else two
            if (n.min >= 2) two else if (n.max == 1) least.or(one) else least.or(one).or(two)
        }
        else -> Lead(empty = true)
    }

    private fun kinds(c: Chars): LongArray {
        if (c.props.isNotEmpty()) return Lead.ANY
        val out = LongArray(3)
        with(Lead) {
            for (code in 0..127) if (c.ranges.any { code in it } != c.negated) out.add(code)
            if (c.negated || c.ranges.any { it.last > 127 }) out.add(128)
        }
        return out
    }

    /** Whether every match has to pass such an item before anything else. */
    private fun opensWith(n: Node, item: (Node) -> Boolean): Boolean = item(n) || when (n) {
        is Seq -> opensWith(n.items[0], item)
        is Alt -> n.items.all { opensWith(it, item) }
        is Group -> opensWith(n.body, item)
        is Rep -> n.min > 0 && opensWith(n.body, item)
        else -> false
    }

    // What a text has to hold

    private fun literal(n: Node): String? {
        val c = (n as? One)?.literal ?: return null
        if (c in 0x41..0x5A || c in 0x61..0x7A) {
            val l = c or 0x20
            return if (ignoreCase && unicode && (l == 's'.code || l == 'k'.code)) null else l.toChar().toString()
        }
        return if (n.chars.ranges.size == 1) String(Character.toChars(c)) else null
    }

    private fun required(n: Node): List<String>? = when (n) {
        is One -> literal(n)?.let(::listOf)
        is Seq -> {
            var best: List<String>? = null
            var bestScore = 0
            fun consider(r: List<String>) {
                val score = r.minOf { it.length } * 8 - r.size
                if (best == null || score > bestScore) {
                    best = r
                    bestScore = score
                }
            }
            val run = StringBuilder()
            fun end() {
                if (run.isNotEmpty()) consider(listOf(run.toString()))
                run.clear()
            }
            for (x in n.items) {
                val l = literal(x)
                when {
                    l != null -> run.append(l)
                    x is Begin || x is End || x is Bound || x is Look || x is Empty -> Unit
                    else -> {
                        end()
                        required(x)?.let(::consider)
                    }
                }
            }
            end()
            best
        }
        is Alt -> n.items.map { required(it) }.let { all -> if (all.any { it == null }) null else all.flatMap { it!! }.takeIf { it.size <= 90 } }
        is Group -> required(n.body)
        is Rep -> if (n.min > 0) required(n.body) else null
        else -> null
    }

    private companion object {
        val COUNT: Pattern = Pattern.compile("\\{([0-9]+)(,([0-9]*))?\\}")
        val DIGITS = listOf(0x30..0x39)
        val LINE_ENDS = listOf(0x0A..0x0A, 0x0D..0x0D, 0x2028..0x2029)
        val SPACES = listOf(0x09..0x0D, 0x20..0x20, 0xA0..0xA0, 0x1680..0x1680, 0x2000..0x200A, 0x2028..0x2029, 0x202F..0x202F, 0x205F..0x205F, 0x3000..0x3000, 0xFEFF..0xFEFF)

        /** Default_Ignorable_Code_Point, which Java has no name for. */
        val IGNORABLE = listOf(
            0xAD..0xAD, 0x34F..0x34F, 0x61C..0x61C, 0x115F..0x1160, 0x17B4..0x17B5, 0x180B..0x180F, 0x200B..0x200F, 0x202A..0x202E, 0x2060..0x206F, 0x3164..0x3164,
            0xFE00..0xFE0F, 0xFEFF..0xFEFF, 0xFFA0..0xFFA0, 0xFFF0..0xFFF8, 0x1BCA0..0x1BCA3, 0x1D173..0x1D17A, 0xE0000..0xE0FFF,
        )
    }
}
