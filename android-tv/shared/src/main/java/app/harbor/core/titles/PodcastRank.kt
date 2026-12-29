package app.harbor.core.titles

import java.text.Normalizer
import kotlin.math.roundToInt
import kotlinx.serialization.json.JsonObject

/**
 * Which of the episodes Apple finds are really about the film (podcast-criticism/match.ts): a podcast
 * about films, the title said as a title, and not a sequel's.
 */
object PodcastRank {
    private val curated by lazy {
        listOf(
            "weird studies", "filmspotting", "the big picture", "the rewatchables", "blank check", "you must remember this", "the film comment podcast",
            "the next picture show", "the projection booth", "pure cinema podcast", "unspooled", "the cine-files", "mubi podcast", "little gold men",
            "indiewire's filmmaker toolkit", "the director's cut", "film at lincoln center podcast", "the business", "someone else's movie", "the curzon film podcast",
            "script apart", "team deakins", "the important cinema club", "faculty of horror", "the evolution of horror", "the treatment", "slate's spoiler specials",
            "now playing", "kermode", "the empire film podcast", "truth & movies", "maltin on movies", "the plot thickens", "the kingcast", "wrong reel",
            "show me the meaning", "deep cut", "cut and splice", "verbal diorama", "criterioncast", "first impressions: thinking aloud about film", "eros + massacre",
            "the last thing i saw", "the film stage show", "filmwax radio", "the a24 podcast", "the bechdel cast", "switchblade sisters", "how did this get made",
            "the flop house", "we hate movies", "this had oscar buzz", "soundtracking", "the q&a with jeff goldsmith", "the movies that made me", "the film programme",
            "ecran large", "middle class film class", "all the right movies", "her head in films", "dear movies, i love you", "the cinematography podcast",
            "the filmmakers podcast",
        ).map(::normal)
    }
    private val genres = setOf("tv & film", "film reviews", "film history", "film interviews", "tv reviews", "after shows")
    private val stems by lazy {
        listOf(
            "film", "cinem", "cine", "cinephil", "cinefil", "movie", "kino", "pelicul", "screen", "celluloid", "reel", "picture", "projector", "criterion", "letterbox",
            "widescreen", "matinee", "flick", "кино", "фильм", "синема", "سينما", "فيلم", "أفلام",
        ).map(::normal)
    }
    private val sequels = (
        "chapter part pt ii iii iv 2 3 4 two three four returns reloaded revolutions resurrections begins again redux episode volume vol forever rises awakens legacy " +
            "origins capitulo capitolo parte partie teil deel segunda segundo deux trois zwei drei due tre dos tres"
        ).split(" ").toSet()
    private val common = (
        "her him it us we me you up down out in on no yes go if she he they them the and or but so home heat love life room big gone away drive alien time man men women " +
            "woman boy girl king queen son father mother brother sister friends one two dog cat car gun war sun moon star stars water fire earth air light dark night day " +
            "end start after before now then here there this that what who when why how all some none new old"
        ).split(" ").toSet()

    private val wordTypes = setOf(
        Character.UPPERCASE_LETTER, Character.LOWERCASE_LETTER, Character.TITLECASE_LETTER, Character.MODIFIER_LETTER,
        Character.OTHER_LETTER, Character.DECIMAL_DIGIT_NUMBER, Character.LETTER_NUMBER, Character.OTHER_NUMBER,
    ).map { it.toInt() }.toSet()

    private val markTypes = setOf(
        Character.START_PUNCTUATION, Character.END_PUNCTUATION, Character.INITIAL_QUOTE_PUNCTUATION, Character.FINAL_QUOTE_PUNCTUATION,
        Character.DASH_PUNCTUATION,
    ).map { it.toInt() }.toSet()

    private fun flat(s: String): IntArray =
        Normalizer.normalize(s, Normalizer.Form.NFD).replace(Regex("\\p{Mn}+"), "").lowercase().codePoints().toArray()

    private class Token(val word: String, val start: Int, val end: Int)

    private fun tokens(t: IntArray): List<Token> {
        val out = mutableListOf<Token>()
        var i = 0
        while (i < t.size) {
            if (Character.getType(t[i]) !in wordTypes) { i++; continue }
            val start = i
            while (i < t.size && Character.getType(t[i]) in wordTypes) i++
            out.add(Token(String(t, start, i - start), start, i))
        }
        return out
    }

    private fun words(s: String): List<String> = tokens(flat(s)).map { it.word }
    fun normal(s: String): String = words(s).joinToString(" ")

    /** So short or ordinary that finding its words proves nothing. */
    fun isRisky(title: String): Boolean {
        val w = words(title)
        return w.joinToString("").length <= 4 || (w.size <= 2 && w.all { it in common })
    }

    private class Site(val before: Int?, val after: Int?, val colon: Boolean, val next: List<String>, val quoted: Boolean)

    private fun sites(track: String, title: String): List<Site> {
        val needle = words(title)
        val text = flat(track)
        val all = tokens(text)
        if (needle.isEmpty() || all.size < needle.size) return emptyList()
        val out = mutableListOf<Site>()
        var i = 0
        while (i + needle.size <= all.size) {
            if (needle.indices.any { needle[it] != all[i + it].word }) { i++; continue }
            val start = all[i].start
            val end = all[i + needle.size - 1].end
            val before = if (start > 0) text[start - 1] else null
            val after = if (end < text.size) text[end] else null
            val colon = text.drop(end).firstOrNull { !Character.isWhitespace(it) && !Character.isSpaceChar(it) } == ':'.code
            val quoted = before != null && "\"'‘“«".any { it.code == before } && after != null && "\"'’”»".any { it.code == after }
            out.add(Site(before, after, colon, all.drop(i + needle.size).take(3).map { it.word }, quoted))
            i += needle.size
        }
        return out
    }

    private fun isMark(u: Int?, others: String): Boolean =
        u == null || Character.getType(u) in markTypes || others.any { it.code == u }

    private fun isAbout(s: Site, risky: Boolean, year: String?, surnames: Set<String>, known: Boolean): Boolean {
        val next = s.next.firstOrNull()
        if ((s.after == null || s.after == ' '.code) && next != null) {
            if (next in sequels) return false
            if (Regex("(19|20)\\d\\d").matches(next) && next != year) return false
        }
        if (s.colon) return !risky && next !in sequels && known
        if (!risky || s.quoted || (year != null && next == year)) return true
        return isMark(s.before, "\"'|:,.#/") && (isMark(s.after, "\"'|,.!?;/&+") || s.next.any { it in surnames })
    }

    private class Found(val score: Int, val date: String, val show: String, val audio: String, val talk: PodcastTalk)

    fun kept(raw: List<JsonObject>, titles: List<String>, year: Int?, directors: List<String>): List<PodcastTalk> {
        val needles = titles.map { it.trim() }.filter { it.isNotEmpty() }
        val surnames = directors.flatMap(::words).filter { it.length >= 4 }.toSet()
        val said4 = year?.toString()
        val found = mutableListOf<Found>()
        for (e in raw) {
            val audio = e["episodeUrl"].content?.trim() ?: continue
            val track = e["trackName"].content ?: continue
            val show = e["collectionName"].content ?: continue
            if ((e["episodeContentType"].content ?: "audio") != "audio") continue
            val ms = e["trackTimeMillis"].int?.takeIf { it >= 600_000 } ?: continue
            val name = normal(show)
            val listed = curated.any { name == it || name.startsWith("$it ") }
            val byGenre = e["genres"].list.any { (it["name"].content ?: "").lowercase() in genres }
            val byName = words(show).any { w -> stems.any { w.startsWith(it) } }
            if (!(listed || byGenre || byName)) continue
            val said = words(track).toSet()
            val blob = said + words("${e["description"].content.orEmpty()} ${e["shortDescription"].content.orEmpty()}")
            val inTrack = surnames.any { it in said }
            val anywhere = inTrack || surnames.any { it in blob }
            val dated = said4 != null && said4 in blob
            var accepted = false
            var quoted = false
            search@ for (n in needles) {
                val risky = isRisky(n)
                for (s in sites(track, n)) {
                    if (s.quoted) quoted = true
                    if (isAbout(s, risky, said4, surnames, anywhere || dated)) {
                        accepted = true
                        break@search
                    }
                }
            }
            if (!accepted) continue
            val score = (if (listed) 8 else 0) + (if (byGenre) 2 else 0) + (if (byName) 2 else 0) + (if (inTrack) 3 else if (anywhere) 1 else 0) +
                (if (dated) 1 else 0) + (if (quoted) 2 else 0) + (if (ms >= 1_200_000) 1 else 0)
            val date = e["releaseDate"].content.orEmpty()
            found.add(
                Found(
                    score, date, name, audio,
                    PodcastTalk(
                        "podcast:${e["trackId"].content ?: e["episodeGuid"].content ?: audio}", track, show, e["trackViewUrl"].content,
                        e["artworkUrl160"].content ?: e["artworkUrl600"].content ?: e["artworkUrl60"].content, (ms / 60_000.0).roundToInt(),
                        date.take(4).toIntOrNull()?.takeIf { it > 1900 },
                    ),
                ),
            )
        }
        val seen = mutableSetOf<String>()
        val per = mutableMapOf<String, Int>()
        val out = mutableListOf<PodcastTalk>()
        for (f in found.sortedWith(compareByDescending<Found> { it.score }.thenByDescending { it.date })) {
            val key = "${f.show}|${normal(f.talk.title)}"
            if (key in seen || f.audio in seen) continue
            seen.add(key)
            seen.add(f.audio)
            if ((per[f.show] ?: 0) >= 2) continue
            per[f.show] = (per[f.show] ?: 0) + 1
            out.add(f.talk)
            if (out.size == 6) break
        }
        return out
    }
}
