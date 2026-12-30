package app.harbor.core.subtitles

import app.harbor.tv.Addon
import app.harbor.core.streams.JS
import app.harbor.core.streams.Rx
import app.harbor.core.streams.array
import app.harbor.core.streams.bool
import app.harbor.core.streams.looseDouble
import app.harbor.core.streams.obj
import app.harbor.core.streams.string
import app.harbor.core.streams.text
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.util.Locale
import kotlin.math.max
import kotlin.math.min

/** Which sources a profile searches, and with which keys (Settings › Subtitles › Sources). */
data class SubtitleSourcePrefs(
    val openSubtitles: Boolean = true,
    val addons: Boolean = true,
    val wyzie: Boolean = false,
    val subdl: Boolean = false,
    val subsource: Boolean = false,
    val keys: SubtitleKeys = SubtitleKeys(),
) {
    /** The keyed ones that can really be asked. */
    val extras: Boolean get() = (subdl && keys.subdl != null) || (subsource && keys.subsource != null)

    companion object {
        fun of(settings: JsonObject?, keys: SubtitleKeys = SubtitleKeys()): SubtitleSourcePrefs {
            val on = settings?.get("subProvidersEnabled").obj
            fun said(k: String, or: Boolean) = on?.get(k).bool ?: or
            return SubtitleSourcePrefs(said("opensubtitles", true), said("addons", true), said("wyzie", false), said("subdl", false), said("subsource", false), keys)
        }
    }
}

/** What the providers said lately, and which want to be left alone. One for the app's life. */
class SubtitleProviderMemory {
    private val until = HashMap<OnlineSubtitle.Source, Long>()
    private val answers = HashMap<String, Pair<Long, List<OnlineSubtitle>>>()

    @Synchronized fun pause(s: OnlineSubtitle.Source, seconds: Double) {
        until[s] = System.currentTimeMillis() + (max(1.0, seconds) * 1000).toLong()
    }

    @Synchronized fun isPaused(s: OnlineSubtitle.Source): Boolean = (until[s] ?: 0) > System.currentTimeMillis()

    /** A month for what was found and six hours for nothing, as the released app keeps them. */
    @Synchronized fun keep(items: List<OnlineSubtitle>, key: String) {
        if (answers.size > 200) answers.clear()
        answers[key] = System.currentTimeMillis() + (if (items.isEmpty()) 6 * 3600L else 30 * 86400L) * 1000 to items
    }

    @Synchronized fun kept(key: String): List<OnlineSubtitle>? = answers[key]?.takeIf { it.first > System.currentTimeMillis() }?.second
}

/** Every online source at once: the add-ons, OpenSubtitles, Wyzie, SubDL, SubSource, Podnapisi and Gestdown (searchSubtitles in subtitles/search.ts). */
class OnlineSubtitles(
    private val prefs: SubtitleSourcePrefs,
    private val memory: SubtitleProviderMemory,
    private val http: SubtitleHTTP = OkHttpSubtitleHTTP(),
    /** Reads the answers and puts them in order. */
    private val work: CoroutineDispatcher = Dispatchers.Default,
) {
    /**
     * The whole list so far, in order, each time a source answers. `everywhere` also asks Podnapisi and Gestdown when
     * no key is in use, as a search by hand does; `again` passes over what is kept. `byFile`: only those that can find
     * one by the film's fingerprint. `left` hears how many are still out. Where OpenSubtitles can't be asked, those
     * two stand in for it.
     */
    fun run(
        q: SubtitleQuery, addons: List<Addon>, film: ReleaseTags?, everywhere: Boolean = false, again: Boolean = false, byFile: Boolean = false,
        timeout: Double = 16.0, left: ((Int) -> Unit)? = null,
    ): Flow<List<OnlineSubtitle>> = channelFlow {
        val jobs = jobs(q, addons, everywhere, again, byFile, timeout)
        left?.invoke(jobs.size)
        val answers = MutableList(jobs.size) { emptyList<OnlineSubtitle>() }
        val done = Channel<Pair<Int, List<OnlineSubtitle>>>(Channel.UNLIMITED)
        jobs.forEachIndexed { i, job ->
            launch(work) { done.send(i to (job() ?: emptyList())) }
        }
        for (waiting in jobs.size - 1 downTo 0) {
            val (i, some) = done.receive()
            answers[i] = some
            left?.invoke(waiting)
            send(withContext(work) { SubtitleOrder.list(answers.flatten(), q.langs, film, http.isStandIn) })
        }
    }

    private fun jobs(q: SubtitleQuery, addons: List<Addon>, everywhere: Boolean, again: Boolean, byFile: Boolean, timeout: Double): List<suspend () -> List<OnlineSubtitle>?> {
        val i = q.byImdb
        val p = SubtitleProviders(http, prefs.keys, memory)
        val out = mutableListOf<suspend () -> List<OnlineSubtitle>?>()
        suspend fun within(ask: suspend () -> List<OnlineSubtitle>?) = withTimeoutOrNull((timeout * 1000).toLong()) { runCatchingSubtitle { ask() } }
        // With no id to go by, Wyzie is the one that can look by name.
        if (!byFile && (prefs.wyzie || (everywhere && q.imdb == null && q.title != null))) out += { p.wyzie(i) }
        if (prefs.addons && !byFile) for (a in addons) out += { addon(a, q, timeout) }
        if (everywhere || prefs.extras || q.hash != null) {
            // By the file alone, only Podnapisi has something to add.
            val all = everywhere || prefs.extras
            fun add(s: OnlineSubtitle.Source, ask: suspend () -> List<OnlineSubtitle>?) {
                out += { kept(s, i, again, ask) }
            }
            add(OnlineSubtitle.Source.podnapisi) { p.podnapisi(i) }
            if (prefs.subdl && prefs.keys.subdl != null) add(OnlineSubtitle.Source.subdl) { p.subdl(i) }
            if (all && i.isSeries) add(OnlineSubtitle.Source.gestdown) { p.gestdown(i) }
            if (prefs.subsource && prefs.keys.subsource != null) add(OnlineSubtitle.Source.subsource) { p.subsource(i) }
        }
        val asked = out.map { ask -> suspend { within(ask) } }
        if (!prefs.openSubtitles || byFile) return asked
        val spare = buildList<suspend () -> List<OnlineSubtitle>?> {
            if (!everywhere && !prefs.extras) {
                if (q.hash == null) add { kept(OnlineSubtitle.Source.podnapisi, i, again) { p.podnapisi(i) } }
                if (i.isSeries) add { kept(OnlineSubtitle.Source.gestdown, i, again) { p.gestdown(i) } }
            }
        }
        // They have the whole time to themselves: it may have taken all of its own.
        val first: suspend () -> List<OnlineSubtitle>? = {
            within { openSubtitles(i) } ?: coroutineScope { spare.map { async { within(it).orEmpty() } }.awaitAll().flatten() }
        }
        return listOf(first) + asked
    }

    private suspend fun kept(s: OnlineSubtitle.Source, q: SubtitleQuery, again: Boolean, ask: suspend () -> List<OnlineSubtitle>?): List<OnlineSubtitle>? {
        val key = "${s.name}|${q.tt ?: ""}|${q.tmdb ?: ""}|${q.type}|${q.title?.lowercase() ?: ""}|${q.year ?: 0}|${q.season ?: -1}|${q.episode ?: -1}|${q.wanted.sorted()}|${q.hash ?: ""}|${q.file?.lowercase() ?: ""}"
        if (!again) memory.kept(key)?.let { return it }
        if (memory.isPaused(s)) return null
        val new = ask() ?: return null
        memory.keep(new, key)
        return new
    }

    // OpenSubtitles and the add-ons

    /** Null where no answer came, or none that can be read. */
    private suspend fun rowsOrNone(url: String, timeout: Double, local: Boolean = false): List<JsonObject>? {
        val r = runCatchingSubtitle { http.get(SubtitleRequest(url, mapOf("Accept" to "application/json")), timeout, 8 shl 20, local) }
        if (r == null || !r.ok) return null
        val o = runCatching { Json.parseToJsonElement(String(r.body, Charsets.UTF_8)) as? JsonObject }.getOrNull() ?: return null
        return o["subtitles"].array.orEmpty().mapNotNull { it.obj }
    }

    private suspend fun rows(url: String, timeout: Double, local: Boolean = false): List<JsonObject> = rowsOrNone(url, timeout, local).orEmpty()

    /** Null where it can't be asked. */
    private suspend fun openSubtitles(q: SubtitleQuery): List<OnlineSubtitle>? {
        val imdb = q.imdb?.takeIf { it.isNotEmpty() } ?: return emptyList()
        val tt = if (imdb.startsWith("tt")) imdb else "tt$imdb"
        val path = q.episode?.let { "series/$tt:${q.season ?: 1}:$it" } ?: "${q.type}/$tt"
        val seen = HashSet<String>()
        val count = HashMap<String, Int>()
        return rowsOrNone("$OPEN_SUBTITLES/subtitles/$path.json", 12.0)?.mapNotNull { o ->
            val url = o["url"].string
            if (url.isNullOrEmpty() || !seen.add("${o["lang"].text ?: ""}|$url")) return@mapNotNull null
            val lang = SubLang.normalize(o["lang"].text)
            val id = o["id"].text
            val n = (count[lang] ?: 0) + 1
            count[lang] = n
            val s = OnlineSubtitle(
                "os3:${id ?: url}", url, lang, OnlineSubtitle.Source.opensubtitles,
                title = "OpenSubtitles V3 #$n",
                format = o["SubFormat"].string?.takeIf { it.isNotEmpty() }?.lowercase(),
                encoding = o["encoding"].string,
                fps = o["fps"].looseDouble,
                release = o["m"].string?.takeIf { it.isNotEmpty() },
            )
            classify(s, o, listOf(o["m"].string, id, url))
        }
    }

    private suspend fun addon(a: Addon, q: SubtitleQuery, timeout: Double): List<OnlineSubtitle> {
        if (!a.has("subtitles")) return emptyList()
        val known = q.ids.sortedBy { id -> PREFIXES.indexOfFirst(id::startsWith).let { if (it < 0) 999 else it } }
        var own = q.id?.let(JS::trim)?.takeIf { it.isNotEmpty() } ?: q.imdb?.let { if (it.startsWith("tt")) it else "tt$it" }
        if (q.season != null && q.episode != null && own != null && !numbered.containsMatchIn(own)) own = "$own:${q.season}:${q.episode}"
        fun serves(id: String) = a.serves("subtitles", q.type, id)
        // One that doesn't list this kind of title is asked anyway: many manifests say too little.
        val first = known.firstOrNull(::serves) ?: own?.takeIf(::serves) ?: known.firstOrNull { it.startsWith("tt") } ?: own ?: known.firstOrNull() ?: return emptyList()
        // Then the title's other ids, for one that takes them all and only knows IMDb's.
        val others = q.ids.filter { it != first && serves(it) }
        val tries = (listOf(first) + others.filter { it.startsWith("tt") } + others.filter { !it.startsWith("tt") }).distinct()

        val extra = mutableListOf<String>()
        if (!q.hash.isNullOrEmpty()) extra += "videoHash=" + encodeComponent(q.hash)
        q.size?.let { extra += "videoSize=$it" }
        if (!q.file.isNullOrEmpty()) extra += "filename=" + encodeComponent(q.file)
        val local = SubtitleAddress.isLocalAddon(a.base, a.base)
        val end = System.nanoTime() + (timeout * 1e9).toLong()
        fun leftSeconds() = (end - System.nanoTime()) / 1e9
        var found = emptyList<JsonObject>()
        for (id in tries.take(3)) {
            if (found.isNotEmpty() || leftSeconds() <= 0) break
            val path = "subtitles/${q.type}/$id"
            if (extra.isNotEmpty()) found = rows(resource(a, "$path/${extra.joinToString("&")}.json"), min(4.0, max(1.5, leftSeconds() / 3)), local)
            // The film's details confuse some servers; without them they answer.
            if (found.isEmpty()) found = rows(resource(a, "$path.json"), max(1.0, leftSeconds()), local)
        }
        val slug = a.name.lowercase().replace(notSlug, "-")
        val shown = shownTitle(q)
        return found.mapIndexedNotNull { i, o ->
            val url = o["url"].string
            if (url.isNullOrEmpty() || !SubLang.isPlausible(o["lang"].text)) return@mapIndexedNotNull null
            val trusted = SubtitleAddress.isLocalAddon(url, a.base)
            if (!(trusted || SubtitleAddress.isSafe(url))) return@mapIndexedNotNull null
            val id = o["id"].text?.takeIf { it.isNotEmpty() }
            fun said(k: String) = o[k].string?.let(JS::trim)?.takeIf { it.isNotEmpty() }
            val s = OnlineSubtitle(
                "$slug-${id ?: "$i"}", url, SubLang.normalize(o["lang"].text), OnlineSubtitle.Source.addon,
                title = a.name,
                displayTitle = shown,
                label = said("label"),
                format = o["SubFormat"].string?.takeIf { it.isNotEmpty() }?.lowercase(),
                release = o["m"].string?.takeIf { it.isNotEmpty() },
                fps = fps(o["fps"], o["m"].string),
                author = said("author") ?: said("uploader"),
                localTrusted = if (trusted) true else null,
                upstream = upstream(listOf(o["provider"].string, o["source"].string, o["name"].string, o["addon"].string, id, url)),
            )
            classify(s, o, listOf(o["m"].string, o["name"].string, id, url))
        }
    }

    companion object {
        private const val OPEN_SUBTITLES = "https://opensubtitles-v3.strem.io"
        private val PREFIXES = listOf("kitsu", "mal", "anidb", "anilist", "tt", "tmdb")
        private val numbered = Regex(":[0-9]+:[0-9]+$")
        private val notSlug = Regex("[^a-z0-9]")

        private fun resource(a: Addon, path: String): String {
            val q = a.base.indexOf('?')
            return if (q < 0) "${a.base}/$path" else "${a.base.substring(0, q)}/$path${a.base.substring(q)}"
        }

        /** "The Wire · S01E02", for a subtitle that says nothing of itself (subtitleContextTitle). */
        private fun shownTitle(q: SubtitleQuery): String? {
            val parts = mutableListOf<String>()
            q.title?.let(JS::trim)?.takeIf { it.length > 3 }?.let { parts += it }
            if (q.season != null && q.episode != null) parts += String.format(Locale.ROOT, "S%02dE%02d", q.season, q.episode)
            return parts.joinToString(" · ").takeIf { it.isNotEmpty() }
        }

        private val subdl = Rx("""(?:^|[^a-z])sub[ ._-]*dl(?:[^a-z]|$)|subdl\.com|subdl\.strem\.""", "i")
        private val subsource = Rx("""(?:^|[^a-z])sub[ ._-]*source(?:[^a-z]|$)|subsource\.(?:net|strem\.)""", "i")

        /** Many add-ons pass on another service's subtitles; the list names that one. */
        fun upstream(words: List<String?>): String? {
            for (w in words.filterNotNull()) {
                if (subdl.test(w)) return "SubDL"
                if (subsource.test(w)) return "Subsource"
            }
            return null
        }

        private val named = Rx("""(?:^|[^\d])((?:1[0-9]|[2-9][0-9]|1[01][0-9])(?:\.\d{1,3})?)\s*fps\b""", "i")
        fun fps(v: JsonElement?, label: String?): Double? {
            v.looseDouble?.takeIf { it in 10.0..120.0 }?.let { return it }
            return label?.let { named.firstMatch(it)?.get(1) }?.toDoubleOrNull()?.takeIf { it in 10.0..120.0 }
        }

        private val sdh = Rx("""(?:^|\s)(?:sdh|hearing impaired|closed captions?)(?:\s|$)""", "u")
        private val forced = Rx("""(?:^|\s)(?:forced|foreign parts?)(?:\s|$)""", "u")
        private val foreign = Rx("""(?:^|\s)foreign (?:only|parts?)(?:\s|$)""", "u")
        private val machine = Rx("""(?:^|\s)(?:machine|ai) translat(?:ed|ion)(?:\s|$)""", "u")
        private val marks = Rx("""[._\-/\\()[\]]+""", "u")
        private val spaces = Rx("""\s+""", "u")

        /** What kind it is: the provider's word first, then its name's (provider-classification.ts). */
        fun classify(s: OnlineSubtitle, o: JsonObject, labels: List<String?>): OnlineSubtitle {
            val words = JS.trim(spaces.replaceAll(marks.replaceAll(JS.lowercased(labels.filterNotNull().filter { JS.trim(it).isNotEmpty() }.joinToString(" ")), " "), " "))
            fun said(vararg keys: String, or: Rx): Boolean? {
                for (k in keys) {
                    val p = o[k] as? JsonPrimitive ?: continue
                    if (p.isString) {
                        val t = JS.lowercased(JS.trim(p.content))
                        if (t in listOf("true", "yes", "1")) return true
                        if (t in listOf("false", "no", "0")) return false
                    } else {
                        if (p.content == "true") return true
                        if (p.content == "false") return false
                        val n = p.content.toDoubleOrNull()
                        if (n == 0.0 || n == 1.0) return n == 1.0
                    }
                }
                return if (or.test(words)) true else null
            }
            return s.copy(
                hearingImpaired = said("hearingImpaired", "hearing_impaired", "hi", "sdh", or = sdh),
                forced = said("forced", or = forced),
                foreignOnly = said("foreignOnly", "foreign_only", "foreignParts", "foreign_parts", or = foreign),
                machineTranslated = said("machineTranslated", "machine_translated", "aiTranslated", "ai_translated", or = machine),
            )
        }
    }
}
