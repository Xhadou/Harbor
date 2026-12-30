package app.harbor.core.subtitles

// The notes for the hard of hearing in subtitles with a layout of their own (ASS): the same rules as for
// plain lines, with the styling between the words left where it is.

private const val LINE = "\\N"
private val styling = Regex("""\{[^}]*\}""")

/** [what] taken out of the words, but for its first group. Styling inside of it stays. */
private fun String.without(what: Regex): String {
    val words = StringBuilder()
    val at = ArrayList<Int>()
    var i = 0
    while (i < length) {
        val end = if (this[i] == '{') indexOf('}', i) else -1
        if (end > 0) { i = end + 1; continue }
        val line = startsWith(LINE, i)
        words.append(if (line) '\n' else this[i]); at += i
        i += if (line) LINE.length else 1
    }
    val gone = BooleanArray(length)
    for (m in what.findAll(words)) {
        var end = m.range.last + 1
        while (end < words.length && words[end] == ' ') end++
        for (n in m.range.first + (m.groupValues.getOrNull(1)?.length ?: 0) until end) {
            gone[at[n]] = true
            if (words[n] == '\n') gone[at[n] + 1] = true
        }
    }
    return if (gone.none { it }) this else filterIndexed { n, _ -> !gone[n] }
}

/** The words of one styled line without its notes; empty where it was only a note. */
fun withoutStyledNotes(text: String): String {
    val left = text.without(bracketed).without(speaker)
    if (left == text) return text
    val lines = ArrayList<String>()
    var carried = ""
    for (l in left.split(LINE)) {
        if (l.replace(styling, "").any { it != '-' && !it.isWhitespace() }) { lines += carried + l; carried = "" }
        else carried += styling.findAll(l).joinToString("") { it.value }
    }
    return lines.joinToString(LINE)
}

/** One event, whose words come after so many commas. */
fun styledEventWithoutNotes(event: String, commas: Int): String {
    var at = -1
    repeat(commas) { at = event.indexOf(',', at + 1); if (at < 0) return event }
    return event.substring(0, at + 1) + withoutStyledNotes(event.substring(at + 1))
}

/** A whole file. */
fun styledFileWithoutNotes(file: String): String {
    var commas = 9
    var events = false
    return file.split('\n').joinToString("\n") { raw ->
        val line = raw.trimEnd('\r')
        if (line.startsWith("[")) events = line.trim().equals("[Events]", ignoreCase = true)
        when {
            !events -> raw
            line.startsWith("Format:") -> raw.also { commas = line.count { it == ',' } }
            line.startsWith("Dialogue:") -> styledEventWithoutNotes(line, commas) + raw.substring(line.length)
            else -> raw
        }
    }
}
