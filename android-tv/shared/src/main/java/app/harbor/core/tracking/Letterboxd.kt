package app.harbor.core.tracking

import app.harbor.core.browse.CatalogueClient
import app.harbor.core.streams.bool
import app.harbor.core.streams.content
import app.harbor.core.streams.obj
import app.harbor.tv.Addon
import app.harbor.tv.Catalog
import app.harbor.tv.LibItem
import app.harbor.tv.Meta
import app.harbor.tv.Parser
import app.harbor.tv.addonUrl
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneOffset
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.util.concurrent.ConcurrentHashMap

// Letterboxd. Its lists come from the Stremboxd addon, where the profile has installed an address it got at stremboxd.com:
// their developer allows that and nothing else, so Loaf signs nobody in there, makes no address of its own and asks their
// server only what any addon is asked. Reviews are read from letterboxd.com itself.

/** The `letterboxd` part of the settings, as far as it still says something. The rest stays as it was. */
class LetterboxdChoice(settings: JsonObject?) {
    private var o: JsonObject = settings?.get("letterboxd").obj ?: JsonObject(emptyMap())

    /** It was used before there was an address to paste, and wasn't taken off since. */
    var enabled: Boolean
        get() = o["enabled"].bool ?: false
        set(v) { o = JsonObject(o + ("enabled" to JsonPrimitive(v))) }
    /** The member whose friends' reviews can be read, where one was named before. */
    var username: String
        get() = o["username"].content?.trim() ?: ""
        set(v) { o = JsonObject(o + ("username" to JsonPrimitive(v.trim()))) }
    val stored: JsonObject get() = o
}

data class LetterboxdReview(
    val text: String,
    val author: String,
    val authorPage: String? = null,
    val avatar: String? = null,
    /** "★★★½" */
    val stars: String? = null,
    val language: String? = null,
    val date: Long? = null,
    val page: String,
    internal val rest: String? = null,
) {
    val id: String get() = author + "\u0000" + text.take(80)

    /** "★★★½" → 3.5 */
    val score: Double?
        get() {
            val s = stars ?: return null
            val n = s.count { it == '★' } + if ('½' in s) 0.5 else 0.0
            return n.takeIf { it > 0 }
        }
}

data class LetterboxdReviews(
    val list: List<LetterboxdReview> = emptyList(),
    /** A later page was refused, and the film's own page filled in. */
    val partial: Boolean = false,
    /** The order asked for couldn't be had: the film's page has no dates. */
    val unsorted: Boolean = false,
) {
    enum class Sort(internal val path: String) {
        popular("by/activity/"), newest("by/added/"), highest("by/entry-rating/"), lowest("by/entry-rating-lowest/"), longest("by/activity/"),
    }
}

class Letterboxd(
    private val signins: Signins,
    private val send: Send = overNetwork,
) {
    private val slugs = ConcurrentHashMap<String, String>()

    // The old sign-in

    /**
     * The sign-in of earlier versions goes, once its name stands in the profile's settings. Only call it after the account
     * was read: the settings kept here can be older than what another device changed. `own` are the profile's own, `seen`
     * the ones it goes by; `save` writes the `letterboxd` part and says whether it was taken.
     */
    suspend fun dropOldSignIn(profile: String, own: () -> JsonObject?, seen: () -> JsonObject?, save: suspend (JsonObject) -> Boolean) {
        val session = signins.kept(profile, KEY) ?: return
        val name = runCatching { Parser.parseToJsonElement(session) }.getOrNull().obj?.get("username").content?.trim().orEmpty()
        if (name.isNotEmpty() && LetterboxdChoice(own()).username.isEmpty()) {
            val choice = LetterboxdChoice(seen())
            if (choice.username.isEmpty()) choice.username = name
            // Not saved: the sign-in stays until the next time.
            if (!save(choice.stored)) return
        }
        signins.keep(profile, KEY, null)
    }

    // Reviews

    /** A page of letterboxd.com; null when it is refused or asks whether this is a person. */
    private suspend fun html(url: String): String? {
        val headers = mapOf("Accept" to "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", "Accept-Language" to "en-US,en;q=0.9")
        val r = request(url, headers)?.takeIf { it.ok } ?: return null
        return r.body.takeUnless { "Just a moment..." in it || "__cf_chl_opt" in it }
    }

    private fun slug(imdb: String, film: String?): String? {
        slugs[imdb]?.let { return it }
        val found = film?.let { filmLink.find(it) } ?: return null
        return found.groupValues[1].also { slugs[imdb] = it }
    }

    /** A film's reviews: the first pages in the order asked for, one after another. Where those are refused, what stands on the film's own page. */
    suspend fun reviews(imdb: String, sort: LetterboxdReviews.Sort): LetterboxdReviews = withContext(Dispatchers.Default) {
        var film = if (slugs[imdb] == null) html(Letterboxd.page(imdb)) else null
        if (slugs[imdb] == null && film == null) return@withContext LetterboxdReviews()
        val slug = slug(imdb, film)
        val base = slug?.let { "https://letterboxd.com/film/$it/reviews/" } ?: Letterboxd.page(imdb)
        val out = mutableListOf<LetterboxdReview>()
        var refused = slug == null
        if (slug != null) {
            for (n in 1..3) {
                val page = html(base + sort.path + if (n > 1) "page/$n/" else "")
                if (page == null) { refused = true; break }
                val found = reviews(page, base)
                if (found.isEmpty()) break
                out += found
            }
        }
        val some = out.isNotEmpty()
        if (refused) {
            if (film == null) film = html(Letterboxd.page(imdb))
            val seen = out.map { it.id }.toSet()
            film?.let { f -> out += reviews(f, base).filter { it.id !in seen } }
        }
        var list = whole(out.distinctBy { it.id })
        list = when {
            sort == LetterboxdReviews.Sort.longest -> list.sortedByDescending { it.text.length }
            // One without stars goes last either way.
            sort == LetterboxdReviews.Sort.highest && refused -> list.sortedByDescending { it.score ?: -1.0 }
            sort == LetterboxdReviews.Sort.lowest && refused -> list.sortedBy { it.score ?: 6.0 }
            else -> list
        }
        LetterboxdReviews(list, partial = some && refused, unsorted = sort == LetterboxdReviews.Sort.newest && refused && list.isNotEmpty())
    }

    /** What the people a member follows wrote. */
    suspend fun friendsReviews(username: String, imdb: String): List<LetterboxdReview> {
        if (!memberName.matches(username)) return emptyList()
        val slug = slugs[imdb] ?: slug(imdb, html(Letterboxd.page(imdb))) ?: return emptyList()
        val url = "https://letterboxd.com/$username/friends/film/$slug/reviews/"
        return html(url)?.let { reviews(it, url) }.orEmpty().distinctBy { it.id }
    }

    /** Lists cut a long review short; the rest stands on a page of its own. */
    private suspend fun whole(list: List<LetterboxdReview>): List<LetterboxdReview> {
        val out = list.toMutableList()
        val cut = list.indices.filter { i ->
            (list[i].text.endsWith("…") || list[i].text.endsWith("...")) && list[i].rest?.let { fullTextPath.matches(it) } == true
        }
        for (batch in cut.chunked(3)) {
            coroutineScope {
                batch.map { i -> async { i to html("https://letterboxd.com" + list[i].rest)?.let { fullText(it) } } }.awaitAll()
            }.forEach { (i, text) -> if (text != null) out[i] = out[i].copy(text = text) }
        }
        return out
    }

    // Requests

    /** Null when nobody answered. */
    private suspend fun request(url: String, headers: Map<String, String>): Reply? =
        quietly { send.call("GET", url, headers = headers) }

    private suspend fun <T> quietly(work: suspend () -> T): T? = try {
        work()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null
    }

    companion object {
        /** The sign-in of earlier versions, which nothing uses any more. */
        const val KEY = "harbor.letterboxd.session.v1"
        /** What their addon calls itself, whatever it was set to show. */
        const val ADDON = "community.stremboxd"
        const val SITE = "https://stremboxd.com"

        private val filmLink = Regex("""letterboxd\.com/film/([^/"'?\s#]+)""")
        private val memberName = Regex("[A-Za-z0-9_]+")
        private val fullTextPath = Regex("""/s/full-text/[\w:-]+/?""")
        private val article = Regex("""<article\b[^>]*class="[^"]*\bproduction-viewing\b[^"]*"[^>]*>(.*?)</article>""", RegexOption.DOT_MATCHES_ALL)
        private val reviewBody = Regex("""<(\w+)\b[^>]*class="[^"]*\bjs-review-body\b[^"]*"[^>]*>""")
        private val anyBody = Regex("""<(\w+)\b[^>]*class="[^"]*\b(?:js-review-body|body-text)\b[^"]*"[^>]*>""")
        private val avatarLink = Regex("""<a\b[^>]*class="[^"]*\bavatar\b[^"]*"[^>]*>(.*?)</a>""", RegexOption.DOT_MATCHES_ALL)
        private val rating = Regex("""class="[^"]*\binline-rating\b[^"]*"[^>]*>.*?<svg\b[^>]*>""", RegexOption.DOT_MATCHES_ALL)
        private val svg = Regex("""<svg\b[^>]*>""")
        private val displayName = Regex("""<(\w+)\b[^>]*class="[^"]*\bdisplayname\b[^"]*"[^>]*>""")
        private val time = Regex("""<time\b[^>]*>""")
        private val img = Regex("""<img\b[^>]*>""")

        /** A film's own page on letterboxd.com, by its IMDb number. */
        fun page(imdb: String): String = "https://letterboxd.com/imdb/$imdb/"

        /** The list of the addon that is the member's watchlist. */
        fun watchlist(of: Addon): Catalog? = of.catalogs.firstOrNull { it.browsable && it.id.contains("watchlist", ignoreCase = true) }

        /** The films on the address's watchlist; none where it has no such list. Throws where the addon can't be read. */
        suspend fun films(of: Addon, client: CatalogueClient = CatalogueClient()): List<LibItem> {
            val list = watchlist(of) ?: return emptyList()
            return saved(client.titles(addonUrl(of.base, "catalog/${list.type}/${list.id}.json")))
        }

        /** Its films as My Library shows them, each once. */
        fun saved(films: List<Meta>): List<LibItem> =
            films.distinctBy { it.id }.map { LibItem(_id = it.id, name = it.name, type = it.type, poster = it.poster) }

        internal fun reviews(html: String, page: String): List<LetterboxdReview> = article.findAll(html).mapNotNull { match ->
            val a = match.groupValues[1]
            val open = reviewBody.find(a) ?: return@mapNotNull null
            val tag = open.value
            val text = Markup.text(Markup.inside(a, open.range.last + 1, open.groupValues[1]))
            if (text.isEmpty()) return@mapNotNull null
            fun absolute(p: String) = if (p.startsWith("http")) p else "https://letterboxd.com$p"
            val avatar = avatarLink.find(a)
            val stars = rating.find(a)?.let { m -> svg.findAll(m.value).lastOrNull()?.let { Markup.attribute("aria-label", it.value) } }
            val name = displayName.find(a)?.let { Markup.text(Markup.inside(a, it.range.last + 1, it.groupValues[1])) }
            val day = time.find(a)?.let { Markup.attribute("datetime", it.value) }
            LetterboxdReview(
                text = text, author = name ?: "",
                authorPage = avatar?.let { Markup.attribute("href", it.value.takeWhile { c -> c != '>' } + ">") }?.let(::absolute),
                avatar = avatar?.let { img.find(it.groupValues[1]) }?.let { Markup.attribute("src", it.value) }?.let(::absolute),
                stars = stars, language = Markup.attribute("lang", tag), date = day?.let { dateMs(it) }, page = page,
                rest = Markup.attribute("data-full-text-url", tag),
            )
        }.toList()

        internal fun fullText(html: String): String? {
            val open = anyBody.find(html)
            val h = when {
                open != null -> Markup.inside(html, open.range.last + 1, open.groupValues[1])
                "<html" in html || "<div" in html -> return null
                else -> html
            }
            return Markup.text(h).takeIf { it.isNotBlank() }
        }

        /** A moment with its offset (a space may stand for the T), or a day alone, at its start in UTC. */
        private fun dateMs(s: String): Long? =
            runCatching { OffsetDateTime.parse(s.replace(' ', 'T')).toInstant().toEpochMilli() }.getOrNull()
                ?: runCatching { LocalDate.parse(s).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli() }.getOrNull()
    }
}

/** The little of HTML that a page's text needs. */
internal object Markup {
    private val space = Regex("""\s+""")
    private val lineBreak = Regex("""<br\s*/?>""")
    private val paragraphEnd = Regex("""</p>\s*""")
    private val anyTag = Regex("""<[^>]+>""")
    private val blankLines = Regex("\n{3,}")
    private val entity = Regex("""&(#x?)?([0-9A-Za-z]+);""")
    private val named = mapOf(
        "amp" to "&", "lt" to "<", "gt" to ">", "quot" to "\"", "apos" to "'", "nbsp" to "\u00a0", "rsquo" to "’", "lsquo" to "‘",
        "rdquo" to "”", "ldquo" to "“", "hellip" to "…", "mdash" to "—", "ndash" to "–",
    )

    fun attribute(name: String, tag: String): String? {
        val start = " $name=\""
        val at = tag.indexOf(start)
        if (at < 0) return null
        return decoded(tag.substring(at + start.length).takeWhile { it != '"' }).takeIf { it.isNotBlank() }
    }

    /** What stands between an opened tag and its own end. */
    fun inside(html: String, from: Int, tag: String): String {
        var depth = 1
        var at = html.indexOf('<', from)
        while (at >= 0) {
            if (html.startsWith("/$tag>", at + 1)) {
                depth -= 1
                if (depth == 0) return html.substring(from, at)
            } else if (html.startsWith("$tag>", at + 1) || html.startsWith("$tag ", at + 1)) depth += 1
            at = html.indexOf('<', at + 1)
        }
        return html.substring(from)
    }

    /** Words alone, a blank line between paragraphs. */
    fun text(html: String): String {
        val marked = html.replace(space, " ").replace(lineBreak, "\n").replace(paragraphEnd, "\n\n").replace(anyTag, "")
        return decoded(marked).split('\n').joinToString("\n") { it.trim() }.replace(blankLines, "\n\n").trim()
    }

    fun decoded(s: String): String {
        if ('&' !in s) return s
        return entity.replace(s) { m ->
            val kind = m.groupValues[1]
            val v = m.groupValues[2]
            if (kind.isEmpty()) return@replace named[v] ?: m.value
            val code = v.toIntOrNull(if (kind.length == 2) 16 else 10)
            if (code != null && Character.isValidCodePoint(code) && code !in 0xD800..0xDFFF) String(Character.toChars(code)) else m.value
        }
    }
}
