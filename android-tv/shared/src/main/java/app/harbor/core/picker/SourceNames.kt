package app.harbor.core.picker

import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.Hay
import app.harbor.core.streams.JS
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.Rx
import app.harbor.core.streams.StreamFilename

// What the Table calls a source (play-picker/modern/modern-rules.ts): its release group, else its
// file, else the addon's label; and what the addon says of it besides.

data class SourceTitle(val kind: Kind, val text: String) {
    enum class Kind { group, file, label }
}

data class SourceLine(val kind: Kind, val text: String) {
    enum class Kind { file, words }
}

object SourceNames {
    private val blanks = Rx("""[\s\p{DI}\u2800]+""", "u")
    private val visible = Rx("""[^\s\p{DI}\u2800]""", "u")
    private val videoEnding = Rx(
        """\.(?:mkv|mp4|m4v|avi|mov|webm|ts|mts|m2ts|wmv|asf|flv|f4v|mpg|mpeg|vob|iso|ogm|ogv|3gp|divx|rmvb)$""", "i",
    )
    private val episodeTag = Rx("""^(?:s\d{1,3}(?:e\d{1,4})*|e(?:p|pisode)?\d{1,4}|\d{1,3}x\d{1,4})(?:v\d)?$""", "i")

    /** What is left behind a name's last dash: WEB-DL, WEB-DL.H264, Blu-Ray, HDTV-720p, X-Men.2000. */
    private val technicalWord = Rx(
        """^(?:\d+|\d{3,4}[pi]|[48]k|[xh]26[45]|hevc|avc|av1|vp9|xvid|divx|(?:8|10|12)?bits?|e?ac3|aac\d*|ddp?\d*|dts|truehd|atmos|flac\d*|opus|mp3|audio|subs?|multi|dual|lat(?:ino)?|dl|rip|ray|hd|hq|web|webrip|bluray|bd|bdrip|brrip|dvd|dvdrip|hdrip|hdtv|hdts|hdcam|cam|ts|remux|hdr\d*|dv|sdr|complete|proper|repack)$""",
        "i",
    )

    /** Words of a text, and not parts of words. */
    internal fun mark(words: String): Rx = Rx("""(?<![a-z\d])(?:$words)(?![a-z\d])""", "i")

    private val year = mark("""(?:19|20)\d{2}""")
    private val episode = mark("""s\d{1,3}(?:[ ._-]?e\d{1,4})?|season[ ._-]?\d{1,2}|\d{1,2}x\d{2,4}|第\d{1,4}(?:[-~]\d{1,4})?[話话集回]""")

    /** A title with " - 05 ", " - 01-12 " or "(01-12)" behind it that counts nothing else. */
    private fun numbered(inFront: String, digits: Int): Rx = Rx(
        """^$inFront[\p{L}\p{N}].*?(?:[\s_]-[\s_]\d{$digits,4}(?:\.5|v\d)?(?![\p{L}\p{N}.])(?!\s(?:[kmg]i?b|[km]bps|fps|bits?|min(?:ute)?s?|seed(?:er)?s?|peers?)\b)|[(\[]\d{$digits,4}[-~]\d{$digits,4}[)\]])""",
        "iu",
    )

    /** With its group in brackets in front one digit is enough, without it there have to be two. */
    private val fansubEpisodes = listOf(numbered("""(?:[\[【][^\]】]+[\]】][\s_]*)+""", 1), numbered("", 2))
    private val madeOf = listOf(
        """\d{3,4}[pi]|[48]k|uhd""",
        """blu-?ray|bdrip|brrip|web-?dl|webrip|hdrip|hdtv|dvdrip|remux|hdcam|hdts""",
        """[xh][. ]?26[45]|hevc|avc|av1|xvid""",
    ).map(::mark)

    private val separator = Rx("""\s[|•·]\s""")
    private val sign = Rx("""\p{So}""", "u")
    private val letterOrNumber = Rx("""[\p{L}\p{N}]""", "u")
    private val labelBefore = Rx("""^\p{L}+:\s*$""", "u")
    private val bracketOrOneWord = Rx("""^[\[【]|^\S+$""")
    private val signsInFront = Rx("""^[\p{So}\p{M}\p{Cf}\s]+""", "u")
    private val nameLabel = Rx("""^name:\s+""", "i")
    private val libraryAddon = Rx("""^(?:rd|tb|ad|pm|dl)-library$""")
    private val opensName = Rx("""^[\p{L}\p{N}\[(【]""", "u")
    private val webAddress = Rx("""\.[a-z]{2,}$""", "i")

    /** What an uploader's tag has in front of it, a dashed word: -GROUP[ */
    private val dashedWord = Rx("""-[\s(\[{【]*[\p{L}\p{N}_]+[\s\])}】]*[\[({【]$""", "u")
    private val openBracketLast = Rx("""[\[({【]$""")
    private val blankLast = Rx("""\s$""")
    private val wordBreaks = Rx("""[.\s_]+""")

    // Text

    private fun rawLines(s: String?): List<String> = s?.split('\n').orEmpty()
    private fun head(s: String): String = separator.firstMatch(s)?.let { s.substring(0, it.start) } ?: s
    private fun evenly(s: String): String = JS.trim(blanks.replaceAll(s, " "))
    private fun lines(s: String?): List<String> = rawLines(s).map(JS::trim)
    internal fun firstLine(s: String?): String? = lines(s).firstOrNull { visible.test(it) }

    // What a line is

    private fun firstFact(s: String): Int? = Hay(s).let { h -> (madeOf + episode).mapNotNull { it.firstMatch(h)?.start }.minOrNull() }

    /** Facts in a row stand behind signs or a separator, or have a label or nothing before them. */
    private fun listsFacts(line: String): Boolean {
        if (sign.test(line)) return true
        val head = head(line)
        val at = firstFact(head) ?: return firstFact(line) != null
        val title = year.replaceFirst(head.substring(0, at), "")
        return !letterOrNumber.test(title) || labelBefore.test(title)
    }

    /**
     * The name of a release ends as a file, or says which film or episode it is and what it is made
     * of. One that is a single word or opens with its group in brackets need not say which, but more
     * of the rest.
     */
    private fun namesRelease(line: String): Boolean {
        if (videoEnding.test(line)) return true
        if (listsFacts(line)) return false
        val head = Hay(head(line))
        val made = madeOf.count { it.test(head) }
        val saysWhich = year.test(head) || episode.test(head) || fansubEpisodes.any { it.test(head) }
        return if (saysWhich) made > 0 else made > 1 && bracketOrOneWord.test(head)
    }

    private fun unmarked(line: String): String = nameLabel.replaceFirst(signsInFront.replaceFirst(line, ""), "")

    private fun bareName(line: String): String {
        val name = unmarked(line)
        val slash = name.lastIndexOf('/')
        return if (slash > 0 && namesRelease(name.substring(0, slash))) name.substring(slash + 1) else name
    }

    /** Of an addon's two texts the one the plain list prints. */
    private fun ownText(s: AddonStream): String? = if (firstLine(s.title) != null) s.title else s.description

    /** Harbor's own debrid library keeps the file's name where addons have their label. */
    internal fun fileInLabel(s: AddonStream): String? = if (libraryAddon.test(s.addonId)) firstLine(s.name) else null

    private fun handedName(s: AddonStream): String? =
        firstLine(s.behaviorHints?.filename) ?: firstLine(s.behaviorHints?.fileName) ?: fileInLabel(s)

    // Its line, title and words

    /**
     * A torrent's first line is its name. An addon that gathers others hands over a plain title where
     * it knows no file name; that is its words.
     */
    fun line(s: AddonStream): SourceLine? {
        val handed = handedName(s)
        val first = firstLine(ownText(s))
        val words = handed ?: first ?: return null
        if (s.opensPage) return SourceLine(SourceLine.Kind.words, words)
        if (handed != null && (namesRelease(handed) || handed == fileInLabel(s))) return SourceLine(SourceLine.Kind.file, handed)
        val own = first?.takeUnless { handed != null && evenly(it) == evenly(handed) } ?: ""
        val named = !s.infoHash.isNullOrEmpty() && opensName.test(own)
        if (named && firstLine(s.title) != null) return SourceLine(SourceLine.Kind.file, own)
        val best = StreamFilename.line(AddonStream(addonId = "", addonName = "", title = s.title, description = s.description))
        listOf(best, own).map(::bareName).firstOrNull(::namesRelease)?.let { return SourceLine(SourceLine.Kind.file, it) }
        if (named && !listsFacts(own)) return SourceLine(SourceLine.Kind.file, own)
        return SourceLine(SourceLine.Kind.words, words)
    }

    /** A bracket that opens the text does not count: the whole name can stand in it. */
    private fun endsInBracket(s: String): Boolean {
        val open = ArrayDeque<Int>()
        s.forEachIndexed { at, c -> if (c in "[({【") open.addLast(at) else if (c in "])}】") open.removeLastOrNull() }
        return open.any { it > 0 }
    }

    /**
     * A group stands right behind a bracket, or behind a dash and what its release says of itself.
     * Behind a dash in a later bracket stands a language: [POR-BR]
     */
    private fun endsRelease(line: String, group: String): Boolean {
        val at = line.lastIndexOf(group)
        val before = if (at < 0) line.dropLast(1) else line.substring(0, at)
        if (openBracketLast.test(before)) return !dashedWord.test(before)
        if (blankLast.test(before) || endsInBracket(before)) return false
        return year.test(before) || episode.test(before) || madeOf.any { it.test(before) }
    }

    /**
     * The parser takes what stands last in a text for the group, so it reads one where there is none.
     * A group has words of its own and a place of its own in the name of a release; a word that stands
     * only elsewhere, in the addon's label or among its other words, is a word of those.
     */
    private fun believableGroup(p: ParsedStream): String? {
        val s = p.stream
        val group = videoEnding.replaceFirst(JS.trim(p.releaseGroup ?: return null), "")
        if (group.isEmpty() || webAddress.test(group)) return null
        if (wordBreaks.replaceAll(group, " ").split(" ").any { technicalWord.test(it) || episodeTag.test(it) }) return null
        val handed = listOfNotNull(s.behaviorHints?.filename, s.behaviorHints?.fileName, fileInLabel(s)).filter { group in it }
        if (handed.any { namesRelease(it) && endsRelease(it, group) }) return group
        val said = handed + (rawLines(s.title) + rawLines(s.description)).filter { group in it }
        if (said.map(::unmarked).any { !listsFacts(it) && endsRelease(it, group) }) return group
        return group.takeUnless { said.isNotEmpty() || s.name?.contains(group) == true }
    }

    fun title(p: ParsedStream): SourceTitle {
        believableGroup(p)?.let { return SourceTitle(SourceTitle.Kind.group, it) }
        line(p.stream)?.takeIf { it.kind == SourceLine.Kind.file }?.let { return SourceTitle(SourceTitle.Kind.file, it.text) }
        return SourceTitle(SourceTitle.Kind.label, firstLine(p.stream.name) ?: p.stream.addonName)
    }

    /**
     * The rest of the addon's label, and then all or the first of its other words, none twice. Of a
     * web page only the words.
     */
    fun words(p: ParsedStream, all: Boolean = true): List<String> {
        val s = p.stream
        val said = HashSet<String>()

        /** The same words behind two signs are two things: what is spoken, and what is written. */
        fun isFresh(text: String): Boolean {
            val line = evenly(text)
            val words = unmarked(line)
            if (line.isEmpty() || line in said || words in said || "\n$line" in said) return false
            said += line
            said += "\n$words"
            return true
        }
        isFresh(title(p).text)
        val label = if (s.opensPage) emptyList() else lines(s.name).filter(::isFresh)
        val words = lines(handedName(s)).filter(::isFresh) + lines(ownText(s)).filter(::isFresh)
        return label + (if (all) words else words.take(1))
    }
}

/** An entry that only opens a web page has no file behind it, whatever its text says of one. */
val AddonStream.opensPage: Boolean get() = url.isNullOrEmpty() && infoHash.isNullOrEmpty() && !externalUrl.isNullOrEmpty()
