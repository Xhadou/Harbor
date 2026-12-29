package app.harbor.core.subtitles

import app.harbor.core.streams.JS
import app.harbor.core.streams.Rx
import app.harbor.core.streams.array
import app.harbor.core.streams.bool
import app.harbor.core.streams.isNull
import app.harbor.core.streams.looseDouble
import app.harbor.core.streams.obj
import app.harbor.core.streams.string
import app.harbor.core.streams.text
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import org.w3c.dom.Element
import java.io.ByteArrayInputStream
import java.util.Locale
import javax.xml.parsers.DocumentBuilderFactory

/** What a provider is asked for (SubSearchQuery in subtitles/types.ts). */
class SubtitleQuery(
    type: String,
    val imdb: String? = null,
    val tmdb: String? = null,
    /** The id the viewer opened, and the others the title is known by. */
    val id: String? = null,
    val ids: List<String> = emptyList(),
    val title: String? = null,
    val year: Int? = null,
    val season: Int? = null,
    val episode: Int? = null,
    val langs: List<String> = emptyList(),
    val hash: String? = null,
    val size: Long? = null,
    val file: String? = null,
) {
    val type: String = if (episode != null) "series" else if (type == "movie") "movie" else "series"

    /**
     * The providers that go by IMDb need its numbers for the episode, which an anime's own entry may count otherwise
     * (subtitleProviderQuery). Two that disagree change nothing.
     */
    val byImdb: SubtitleQuery
        get() {
            if (episode == null) return this
            val own = imdb?.let { if (digits.matches(it)) "tt$it" else it }
            val mapped = (ids + (id ?: "")).filter { numbered.matches(it) }.toSet().filter { own == null || it.substringBefore(':') == own }
            val p = mapped.singleOrNull()?.split(':') ?: return this
            return SubtitleQuery(type, p[0], tmdb, id, ids, title, year, p[1].toIntOrNull(), p[2].toIntOrNull(), langs, hash, size, file)
        }

    val isSeries: Boolean get() = type == "series" || (season != null && episode != null)
    val wanted: List<String> get() = langs.map(SubLang::normalize).filter { it.isNotEmpty() }
    val tt: String? get() = SubtitleProviders.tt(imdb)

    private companion object {
        val digits = Regex("[0-9]+")
        val numbered = Regex("tt[0-9]+:[0-9]+:[0-9]+")
    }
}

/**
 * The sources built into the released app besides OpenSubtitles and the add-ons: Wyzie, and with their keys SubDL and
 * SubSource, which bring Podnapisi and Gestdown along (subtitles/providers, autosync/sub-source-*.ts).
 */
class SubtitleProviders(private val http: SubtitleHTTP, private val keys: SubtitleKeys, private val memory: SubtitleProviderMemory) {
    private suspend fun ask(url: String, who: OnlineSubtitle.Source?, json: Boolean = true): SubtitleAnswer? {
        val accept = if (json) "application/json" else "application/xml"
        val r = runCatchingSubtitle { http.get(keys.signed(url, mapOf("User-Agent" to "Harbor", "Accept" to accept)), 12.0, 8 shl 20, false) } ?: return null
        if (r.status == 429 && who != null) {
            memory.pause(who, if (who == OnlineSubtitle.Source.subdl || who == OnlineSubtitle.Source.subsource) r.pause() else 30.0)
        }
        return r.takeIf { it.ok }
    }

    // Wyzie

    suspend fun wyzie(q: SubtitleQuery): List<OnlineSubtitle> {
        val p = mutableListOf<Pair<String, String>>()
        val imdb = q.imdb?.takeIf { it.isNotEmpty() }
        val tmdb = q.tmdb?.takeIf { it.isNotEmpty() }
        val title = q.title?.takeIf { it.isNotEmpty() }
        if (imdb != null) p += "id" to if (imdb.startsWith("tt")) imdb else "tt$imdb"
        else if (tmdb != null) p += "id" to tmdb
        else if (title != null) p += "query" to title
        else return emptyList()
        q.season?.let { p += "season" to "$it" }
        q.episode?.let { p += "episode" to "$it" }
        p += "source" to "all"
        if (q.langs.isNotEmpty()) p += "language" to q.langs.joinToString(",") { SubLang.normalize(it) }
        val rows = parse(ask("https://sub.wyzie.io/search?" + params(p), null)).array ?: return emptyList()
        return rows.mapNotNull { it.obj }.mapNotNull { r ->
            val url = r["url"].string?.takeIf { it.isNotEmpty() } ?: return@mapNotNull null
            val lang = r["language"].string
            val name = r["display"].string
            val release = r["release"].string
            OnlineSubtitle(
                "wyzie:${text(r["id"]) ?: url}", url, SubLang.normalize(if (!SubLang.isKnown(lang) && SubLang.isKnown(name)) name else lang), OnlineSubtitle.Source.wyzie,
                langName = name, title = release, release = release,
                format = r["format"].string?.takeIf { it.isNotEmpty() }?.lowercase(),
                encoding = r["encoding"].string,
                fps = r["fps"].looseDouble,
                hearingImpaired = r["isHearingImpaired"].bool == true || r["hi"].bool == true,
                downloads = r["downloads"].looseDouble,
                author = r["author"].string ?: r["uploader"].string,
            )
        }
    }

    // Podnapisi

    suspend fun podnapisi(q: SubtitleQuery): List<OnlineSubtitle>? {
        val hash = q.hash
        if (!hash.isNullOrEmpty()) {
            val r = ask("$PODNAPISI/subtitles/search/old?sMH=${encodeComponent(hash)}&sXML=1", OnlineSubtitle.Source.podnapisi, json = false)
            val rows = r?.let { xmlRows(it.body) }.orEmpty()
            if (rows.isNotEmpty()) return rows.map { podnapisi(it, q) }
        }
        val title = q.title?.takeIf { it.isNotEmpty() } ?: return emptyList()
        val p = mutableListOf("keywords" to title, "movie_type" to if (q.isSeries) "tv-series" else "movie")
        q.year?.takeIf { it != 0 }?.let { p += "year" to "$it" }
        q.season?.let { p += "seasons" to "$it" }
        q.episode?.let { p += "episodes" to "$it" }
        p += q.wanted.map { "language" to it }
        val r = ask("$PODNAPISI/subtitles/search/advanced?" + params(p), OnlineSubtitle.Source.podnapisi) ?: return null
        val want = q.wanted.toSet()
        return parse(r).obj?.get("data").array.orEmpty().mapNotNull { it.obj }.map { o ->
            val lang = SubLang.normalize(o["language"].string)
            val release = o["releases"].array?.firstOrNull().string
            val path = o["download"].string ?: o["url"].string?.let { "$it/download" }
            OnlineSubtitle(
                "podnapisi:${text(o["id"]) ?: "$lang:${release ?: ""}"}",
                path?.let { PODNAPISI + if (it.startsWith("/")) it else "/$it" } ?: "", lang, OnlineSubtitle.Source.podnapisi,
                langName = SubLang.name(lang), release = release, fps = o["fps"].looseDouble,
                hearingImpaired = if (o["hearing_impaired"].bool == true) true else null,
                foreignOnly = if (o["foreign"].bool == true) true else null,
                langConfirmed = if (want.isEmpty() || lang in want) true else null,
            )
        }
    }

    private fun podnapisi(o: Map<String, String>, q: SubtitleQuery): OnlineSubtitle {
        val pid = o["pid"] ?: o["id"]
        val lang = SubLang.normalize(o["language"] ?: o["languageId"])
        val flags = (o["flags"] ?: "").lowercase()
        return OnlineSubtitle(
            "podnapisi:${pid ?: "$lang:${o["release"] ?: ""}"}", pid?.let { "$PODNAPISI/subtitles/$it/download" } ?: "", lang, OnlineSubtitle.Source.podnapisi,
            langName = SubLang.name(lang), release = o["release"],
            fps = o["fps"]?.toDoubleOrNull()?.takeIf { it != 0.0 },
            downloads = o["downloads"]?.toDoubleOrNull()?.takeIf { it != 0.0 },
            hearingImpaired = if ("h" in flags) true else null,
            foreignOnly = if ("f" in flags) true else null,
            langConfirmed = if (q.wanted.isEmpty() || lang in q.wanted) true else null,
            exactFile = true,
        )
    }

    // Gestdown

    suspend fun gestdown(q: SubtitleQuery): List<OnlineSubtitle>? {
        val base = "https://api.gestdown.info"
        val season = q.season ?: return emptyList()
        val episode = q.episode ?: return emptyList()
        val title = q.title?.takeIf { it.isNotEmpty() } ?: return emptyList()
        val found = parse(ask("$base/shows/search/${encodeComponent(title)}", null)).obj ?: return emptyList()
        val show = (found["id"].string ?: found["shows"].array?.firstOrNull().obj?.get("id").string)?.takeIf { it.isNotEmpty() } ?: return emptyList()
        val out = mutableListOf<OnlineSubtitle>()
        for (code in q.wanted.ifEmpty { listOf("en") }) {
            val r = runCatchingSubtitle {
                http.get(SubtitleRequest("$base/subtitles/get/$show/$season/$episode/${encodeComponent(code)}", mapOf("User-Agent" to "Harbor", "Accept" to "application/json")), 12.0, 8 shl 20, false)
            } ?: continue
            if (r.status == 423) return null
            if (r.status == 429) {
                memory.pause(OnlineSubtitle.Source.gestdown, 30.0)
                return null
            }
            if (!r.ok) continue
            for (o in parse(r).obj?.get("matchingSubtitles").array.orEmpty().mapNotNull { it.obj }) {
                val path = o["downloadUri"].string
                if (o["completed"].bool != true || path.isNullOrEmpty()) continue
                val lang = SubLang.normalize(o["language"].string ?: code)
                out += OnlineSubtitle(
                    "gestdown:${o["subtitleId"].string ?: path}", base + path, lang, OnlineSubtitle.Source.gestdown,
                    langName = SubLang.name(lang), release = o["version"].string, format = "srt",
                    hearingImpaired = if (o["hearingImpaired"].bool == true) true else null,
                    fromTrusted = true, langConfirmed = true, episodeConfirmed = true,
                )
            }
        }
        return out
    }

    // SubDL

    suspend fun subdl(q: SubtitleQuery): List<OnlineSubtitle>? {
        if (keys.subdl == null) return null
        val url = subdlAddress(q) ?: return emptyList()
        val o = parse(ask(url, OnlineSubtitle.Source.subdl)).obj ?: return null
        if (o["status"].bool == false) {
            val e = o["error"]
            return if (e == null || e.isNull || e.string == "") emptyList() else null
        }
        val first = o["results"].array?.firstOrNull().obj
        val tmdb = q.tmdb
        val sameTitle = if (q.tt != null) tt(text(first?.get("imdb_id"))) == q.tt else !tmdb.isNullOrEmpty() && text(first?.get("tmdb_id")) == tmdb
        val out = mutableListOf<OnlineSubtitle>()
        for (row in o["subtitles"].array.orEmpty().mapNotNull { it.obj }) {
            val files = row["unpack_files"].array.orEmpty().mapNotNull { it.obj }.filter { f ->
                val e = q.episode ?: return@filter true
                if ((number(f["episode"]) ?: number(row["episode"])) != e.toDouble()) return@filter false
                q.season == null || (number(f["season"]) ?: number(row["season"])) == q.season.toDouble()
            }
            if (files.isEmpty()) subdl(row, null, q, sameTitle)?.let { out += it } else out += files.mapNotNull { subdl(row, it, q, sameTitle) }
        }
        return out
    }

    private fun subdl(row: JsonObject, file: JsonObject?, q: SubtitleQuery, sameTitle: Boolean): OnlineSubtitle? {
        val raw = text(file?.get("url")) ?: text(row["url"])
        val url = resolve(raw, "https://dl.subdl.com/") ?: return null
        val lang = SubLang.normalize(text(file?.get("language")) ?: text(file?.get("lang")) ?: text(row["language"]) ?: text(row["lang"]))
        val season = number(file?.get("season")) ?: number(row["season"])
        val episode = number(file?.get("episode")) ?: number(row["episode"])
        val format = format(url, text(file?.get("format")) ?: text(row["format"]))
        val name = text(file?.get("name")) ?: text(row["name"])
        val kind = text(row["production_type"])?.let { mapOf("0" to "standard", "1" to "translation", "2" to "original", "3" to "machine-translated")[it] ?: it }
        val sameEpisode = q.episode != null && episode == q.episode.toDouble() && (q.season == null || season == q.season.toDouble())
        val id = text(file?.get("file_n_id")) ?: text(file?.get("md5")) ?: text(row["n_id"]) ?: raw ?: name ?: "$lang:${JS.string(season ?: 0.0)}:${JS.string(episode ?: 0.0)}"
        fun flag(k: String) = yes(file?.get(k)?.takeIf { !it.isNull } ?: row[k])

        val s = OnlineSubtitle(
            "subdl:$id", url, lang, OnlineSubtitle.Source.subdl,
            langName = SubLang.name(lang),
            format = if (format == "zip") null else format,
            release = text(file?.get("release_name")) ?: text(file?.get("name")) ?: text(row["release_name"])
                ?: row["releases"].array?.mapNotNull(::text)?.takeIf { it.isNotEmpty() }?.joinToString(" ") ?: text(row["name"]),
            hearingImpaired = if (flag("hi")) true else null,
            forced = if (flag("forced")) true else null,
            machineTranslated = if (yes(row["machine_translated"]) || kind == "machine-translated") true else null,
            fps = number(row["fps"]) ?: number(row["framerate"])?.let { mapOf(2.0 to 23.976, 6.0 to 23.98, 5.0 to 24.0, 3.0 to 25.0, 4.0 to 29.97, 7.0 to 30.0)[it] },
            downloads = number(row["downloads"])?.takeIf { it != 0.0 },
            fromTrusted = if (yes(row["trusted"])) true else null,
            langConfirmed = if (q.wanted.isEmpty() || lang in q.wanted) true else null,
            episodeConfirmed = if (sameEpisode) true else null,
            idConfirmed = if (sameTitle) true else null,
            author = text(row["author"]) ?: text(row["uploader"]),
            uploadedAt = text(row["uploaded_at"]) ?: text(row["created_at"]),
            rating = rating(row["rating"], explicit = true),
            productionType = kind,
            releaseType = text(row["quality"]),
            archive = if (file == null && (format == "zip" || yes(row["full_season"]))) true else null,
            rawFilename = name,
            fileSize = number(file?.get("size")) ?: number(row["size"]),
            checksum = text(file?.get("md5")) ?: text(row["md5"]),
            season = season,
            episode = episode,
        )
        val said = match(file ?: row) ?: match(row)
        val by = said?.by.orEmpty().toMutableList()
        val reasons = said?.reasons.orEmpty().toMutableList()
        if (sameTitle && "id" !in by) {
            by += "id"
            reasons += "SubDL returned the requested provider ID"
        }
        if (sameEpisode && "episode" !in by) {
            by += "episode"
            reasons += "SubDL unpack metadata matched the requested episode"
        }
        if (said != null || by.isNotEmpty()) {
            s.match = OnlineSubtitle.Match(
                said?.score ?: if (sameTitle) (if (sameEpisode) 0.85 else 0.7) else 0.6,
                said?.sure ?: if (sameTitle) (if (sameEpisode) OnlineSubtitle.Match.Sure.high else OnlineSubtitle.Match.Sure.medium) else OnlineSubtitle.Match.Sure.low,
                by, reasons, said?.degraded,
            )
        }
        return s
    }

    // SubSource

    private suspend fun subsourceRows(url: String): List<JsonObject>? {
        val o = parse(ask(url, OnlineSubtitle.Source.subsource)).obj ?: return null
        if (o["success"].bool == false) return null
        return o["data"].array.orEmpty().mapNotNull { it.obj }
    }

    suspend fun subsource(q: SubtitleQuery): List<OnlineSubtitle>? {
        if (keys.subsource == null) return null
        val url = subsourceTitles(q) ?: return emptyList()
        val titles = subsourceRows(url) ?: return null
        val movie = pick(q, titles) ?: return emptyList()
        val id = text(movie["movieId"]) ?: return emptyList()
        val release = release(q.file)
        val asks = mutableListOf<Pair<String, Boolean>>()
        for (lang in q.wanted.ifEmpty { listOf(null) }) {
            if (release != null) asks += subsourceSubtitles(id, lang, release) to true
            asks += subsourceSubtitles(id, lang, null) to false
        }
        val answers = coroutineScope { asks.map { a -> async { subsourceRows(a.first) } }.map { it.await() } }
        if (answers.all { it == null }) return null
        val out = mutableListOf<OnlineSubtitle>()
        val seen = HashSet<String>()
        asks.forEachIndexed { i, a ->
            for (row in answers[i].orEmpty()) {
                val s = subsource(row, movie, q, a.second) ?: continue
                if (seen.add("${s.id}|${s.lang}")) out += s
            }
        }
        return out
    }

    private fun subsource(row: JsonObject, movie: JsonObject, q: SubtitleQuery, exact: Boolean): OnlineSubtitle? {
        val id = text(row["subtitleId"]) ?: return null
        val lang = SubLang.normalize(text(row["language"]))
        val kind = text(row["productionType"])
        val k = kind?.lowercase() ?: ""
        val tmdb = q.tmdb
        val same = if (q.tt != null) tt(text(movie["imdbId"])) == q.tt else !tmdb.isNullOrEmpty() && text(movie["tmdbId"]) == tmdb
        val names = row["contributors"].array.orEmpty().mapNotNull { text(it.obj?.get("displayname")) }
        val releases = row["releaseInfo"].array
        return OnlineSubtitle(
            "subsource:$id", "$SUBSOURCE/subtitles/${encodeComponent(id)}/download", lang, OnlineSubtitle.Source.subsource,
            langName = SubLang.name(lang),
            release = if (releases != null) releases.mapNotNull(::text).takeIf { it.isNotEmpty() }?.joinToString(" ") else text(row["releaseInfo"]),
            hearingImpaired = if (yes(row["hearingImpaired"])) true else null,
            forced = if (k == "forced") true else null,
            foreignOnly = if (yes(row["foreignParts"]) || k == "forced") true else null,
            machineTranslated = if ("machine" in k || ai.containsMatchIn(k)) true else null,
            fps = number(row["framerate"]),
            downloads = number(row["downloads"])?.takeIf { it != 0.0 },
            fromTrusted = if (k == "retail") true else null,
            langConfirmed = if (q.wanted.isEmpty() || lang in q.wanted) true else null,
            idConfirmed = if (same) true else null,
            author = if (names.isEmpty()) text(row["uploaderId"]) else names.joinToString(", "),
            uploadedAt = text(row["createdAt"]),
            rating = rating(row["rating"], explicit = false),
            productionType = kind,
            releaseType = text(row["releaseType"]),
            archive = true,
            fileSize = number(row["size"]),
            season = number(movie["season"]) ?: q.season?.toDouble(),
            needsKey = true,
            match = OnlineSubtitle.Match(
                if (exact) 0.95 else if (same) 0.8 else 0.6,
                if (exact) OnlineSubtitle.Match.Sure.high else if (same) OnlineSubtitle.Match.Sure.medium else OnlineSubtitle.Match.Sure.low,
                listOf(if (same) "id" else "title") + if (exact) listOf("release") else emptyList(),
                listOf(if (same) "SubSource matched the requested provider ID" else "SubSource matched the title search") +
                    if (exact) listOf("SubSource matched its exact release-info filter") else emptyList(),
            ),
        )
    }

    companion object {
        private const val PODNAPISI = "https://www.podnapisi.net"
        private const val SUBSOURCE = "https://api.subsource.net/api/v1"
        private val ai = Regex("(?<![\\p{L}\\p{N}_])ai(?![\\p{L}\\p{N}_])")
        private val nonWords = Regex("[^\\p{L}\\p{N}]+")
        private val video = Rx("""\.(?:mkv|mp4|m4v|avi|mov|ts|m2ts|webm)$""", "i")

        fun tt(raw: String?): String? {
            val digits = (raw ?: "").filter { it in '0'..'9' }
            return if (digits.isEmpty()) null else "tt" + digits.padStart(7, '0')
        }

        /** `URLSearchParams.toString()`. */
        fun params(pairs: List<Pair<String, String>>): String {
            fun e(s: String) = buildString {
                for (b in s.toByteArray()) {
                    val v = b.toInt() and 0xFF
                    val c = v.toChar()
                    if (c in 'a'..'z' || c in 'A'..'Z' || c in '0'..'9' || c in "*-._") append(c)
                    else if (c == ' ') append('+')
                    else append(String.format(Locale.ROOT, "%%%02X", v))
                }
            }
            return pairs.joinToString("&") { "${e(it.first)}=${e(it.second)}" }
        }

        private fun parse(a: SubtitleAnswer?): JsonElement? = a?.let { runCatching { Json.parseToJsonElement(String(it.body, Charsets.UTF_8)) }.getOrNull() }

        private fun primitive(v: JsonElement?): JsonPrimitive? = (v as? JsonPrimitive)?.takeIf { !v.isNull }

        fun text(v: JsonElement?): String? {
            val p = primitive(v) ?: return null
            if (p.isString) return JS.trim(p.content).takeIf { it.isNotEmpty() }
            if (p.content == "true" || p.content == "false") return null
            return p.content.toDoubleOrNull()?.let(JS::string)
        }

        fun number(v: JsonElement?): Double? {
            val p = primitive(v) ?: return null
            if (p.isString) {
                if (p.content.isEmpty()) return null
                val t = JS.trim(p.content)
                return if (t.isEmpty()) 0.0 else t.toDoubleOrNull()?.takeIf { it.isFinite() }
            }
            return when (p.content) { "true" -> 1.0; "false" -> 0.0; else -> p.content.toDoubleOrNull() }
        }

        fun yes(v: JsonElement?): Boolean {
            val p = primitive(v) ?: return false
            return if (p.isString) p.content == "1" || p.content == "true" else p.content == "true" || p.content.toDoubleOrNull() == 1.0
        }

        private val hints = listOf("""\bzip\b""" to "zip", """\b(?:vtt|webvtt)\b""" to "vtt", """\bass\b""" to "ass", """\bssa\b""" to "ssa", """\b(?:srt|subrip)\b""" to "srt", """\bsub\b""" to "sub")
            .map { Rx(it.first) to it.second }

        fun format(url: String, hint: String?): String? {
            val h = JS.lowercased(JS.trim(hint ?: ""))
            hints.firstOrNull { it.first.test(h) }?.let { return it.second }
            val ext = SubtitleArchive.ext(url)
            return ext.takeIf { it in listOf("zip", "vtt", "ass", "ssa", "srt", "sub") }
        }

        fun subdlAddress(q: SubtitleQuery): String? {
            val p = mutableListOf("subs_per_page" to "30", "comment" to "1", "releases" to "1", "hi" to "1", "unpack" to "1", "client" to "stremio")
            val file = q.file?.let(JS::trim)?.takeIf { it.isNotEmpty() }
            if (file != null) p += "file_name" to file
            val tt = q.tt
            val tmdb = q.tmdb
            val title = q.title
            if (tt != null) p += "imdb_id" to tt
            else if (!tmdb.isNullOrEmpty()) p += "tmdb_id" to tmdb
            else if (!title.isNullOrEmpty()) p += "film_name" to title
            else if (file == null) return null
            p += "type" to if (q.isSeries) "tv" else "movie"
            val langs = q.wanted.map { (mapOf("pt-br" to "BR", "es-419" to "ES", "zh" to "ZH")[it] ?: SubLang.base(it)).uppercase() }
            if (langs.isNotEmpty()) p += "languages" to langs.joinToString(",")
            q.season?.let { p += "season_number" to "$it" }
            q.episode?.let { p += "episode_number" to "$it" }
            q.year?.let { p += "year" to "$it" }
            return "https://api.subdl.com/api/v1/subtitles?" + params(p)
        }

        private fun resolve(raw: String?, base: String): String? =
            raw?.let { base.toHttpUrlOrNull()!!.resolve(it)?.toString() }

        private fun match(o: JsonObject): OnlineSubtitle.Match? {
            val raw = number(o["match_score"] ?: o["matchScore"])
            val sure = OnlineSubtitle.Match.Sure.of(text(o["match_confidence"] ?: o["confidence"])?.lowercase())
            val type = text(o["match_type"] ?: o["matchType"])?.lowercase()
            val by = type?.takeIf { it in listOf("hash", "filename", "id", "episode", "title", "release") }?.let { listOf(it) }
            val why = o["match_reasons"] ?: o["reasons"]
            val reasons = why.array?.mapNotNull(::text) ?: text(why)?.let { listOf(it) }
            val degraded = o["degraded"].bool
            if (raw == null && sure == null && by == null && reasons == null && degraded == null) return null
            return OnlineSubtitle.Match(raw?.let { if (it > 1) it / 100 else it }, sure, by, reasons, degraded)
        }

        private fun rating(v: JsonElement?, explicit: Boolean): OnlineSubtitle.Rating? {
            if (explicit) primitive(v)?.takeIf { !it.isString }?.content?.toDoubleOrNull()?.let { return OnlineSubtitle.Rating(score = it) }
            val o = v.obj ?: return null
            val good = number(o["good"])
            val bad = number(o["bad"])
            val total = number(o["total"]) ?: if (good != null || bad != null) (good ?: 0.0) + (bad ?: 0.0) else null
            val score = (if (explicit) number(o["score"]) else null) ?: if (total != null && total != 0.0 && good != null) good / total else null
            return if (score == null && good == null && bad == null && total == null) null else OnlineSubtitle.Rating(score, good, bad, total)
        }

        fun subsourceTitles(q: SubtitleQuery): String? {
            val tt = q.tt
            val title = q.title?.let(JS::trim)
            val p = if (tt != null) mutableListOf("searchType" to "imdb", "imdb" to tt)
            else if (!title.isNullOrEmpty()) mutableListOf("searchType" to "text", "q" to title)
            else return null
            p += "type" to if (q.isSeries) "series" else "movie"
            q.year?.let { p += "year" to "$it" }
            q.season?.let { p += "season" to "$it" }
            return "$SUBSOURCE/movies/search?" + params(p)
        }

        fun subsourceSubtitles(movie: String, lang: String?, release: String?): String {
            val p = mutableListOf("movieId" to movie, "limit" to "100", "sort" to "rating")
            if (lang != null) {
                p += "language" to (mapOf("fa" to "farsi_persian", "pt-br" to "brazilian_portuguese", "es-419" to "spanish_latin_america")[lang]
                    ?: SubLang.name(lang).lowercase().split(' ').filter { it.isNotEmpty() }.joinToString("_"))
            }
            if (release != null) p += "releaseInfo" to release
            return "$SUBSOURCE/subtitles?" + params(p)
        }

        /** A film's file name, as SubSource's releases are written. */
        fun release(file: String?): String? {
            val name = JS.trim(file ?: "").substringBefore('?').substringBefore('#').split('/', '\\').last()
            return JS.trim(video.replaceFirst(name, "")).takeIf { it.isNotEmpty() }
        }

        private fun pick(q: SubtitleQuery, rows: List<JsonObject>): JsonObject? {
            val some = rows.filter { r ->
                val t = text(r["type"])?.lowercase() ?: return@filter true
                if (q.isSeries) t in listOf("series", "tv", "tvseries", "show") else t == "movie"
            }
            q.tt?.let { want -> return some.firstOrNull { tt(text(it["imdbId"])) == want } }
            val tmdb = q.tmdb
            if (!tmdb.isNullOrEmpty()) return some.firstOrNull { text(it["tmdbId"]) == tmdb }
            fun plain(s: String?) = JS.trim(JS.lowercased(s ?: "").replace(nonWords, " "))
            val want = plain(q.title)
            if (want.isEmpty()) return null
            return some.mapNotNull { r ->
                val score = if (plain(text(r["title"])) == want) 2 else if (plain(text(r["alternateTitle"])) == want) 1 else 0
                if (score == 0 || (q.year != null && number(r["releaseYear"]) != q.year.toDouble()) || (q.season != null && number(r["season"]) != q.season.toDouble())) null
                else Triple(r, score, number(r["movieId"]) ?: Double.MAX_VALUE)
            }.minWithOrNull(compareByDescending<Triple<JsonObject, Int, Double>> { it.second }.thenBy { it.third })?.first
        }

        /** Podnapisi's answer to a search by file, which it only gives as XML. */
        private fun xmlRows(data: ByteArray): List<Map<String, String>> = runCatching {
            // Its answers declare no entities; one that does isn't read.
            if ("<!DOCTYPE" in String(data, Charsets.ISO_8859_1)) return emptyList()
            val doc = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(ByteArrayInputStream(data))
            val rows = doc.getElementsByTagName("subtitle")
            (0 until rows.length).map { i ->
                val row = LinkedHashMap<String, String>()
                val inside = (rows.item(i) as Element).getElementsByTagName("*")
                for (j in 0 until inside.length) {
                    val e = inside.item(j) as Element
                    // Its own words, not its children's.
                    val own = (0 until e.childNodes.length).map { e.childNodes.item(it) }
                        .filter { it.nodeType == org.w3c.dom.Node.TEXT_NODE || it.nodeType == org.w3c.dom.Node.CDATA_SECTION_NODE }
                        .joinToString("") { it.nodeValue }.trim()
                    if (own.isNotEmpty()) row.putIfAbsent(e.tagName, own)
                }
                row
            }
        }.getOrDefault(emptyList())
    }
}
