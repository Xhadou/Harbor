package app.harbor.core.subtitles

import app.harbor.core.streams.JS
import app.harbor.core.streams.Rx
import java.text.Collator
import java.util.Locale
import kotlin.math.max
import kotlin.math.min

/** A subtitle a provider answered with, and everything it said about it (SubResult in subtitles/types.ts). */
data class OnlineSubtitle(
    val id: String,
    val url: String,
    val lang: String,
    val source: Source,
    var langName: String? = null,
    var title: String? = null,
    var displayTitle: String? = null,
    var label: String? = null,
    var format: String? = null,
    var encoding: String? = null,
    var fps: Double? = null,
    var hearingImpaired: Boolean? = null,
    var forced: Boolean? = null,
    var foreignOnly: Boolean? = null,
    var machineTranslated: Boolean? = null,
    var fromTrusted: Boolean? = null,
    var release: String? = null,
    var downloads: Double? = null,
    var author: String? = null,
    var uploadedAt: String? = null,
    var rating: Rating? = null,
    var productionType: String? = null,
    var releaseType: String? = null,
    var archive: Boolean? = null,
    var rawFilename: String? = null,
    var fileSize: Double? = null,
    var checksum: String? = null,
    var season: Double? = null,
    var episode: Double? = null,
    var langConfirmed: Boolean? = null,
    var episodeConfirmed: Boolean? = null,
    var idConfirmed: Boolean? = null,
    var match: Match? = null,
    /** Fetching it takes the viewer's key. */
    var needsKey: Boolean? = null,
    var upstream: String? = null,
    /** The provider found it by the film file itself. */
    var exactFile: Boolean? = null,
    /** From an add-on on the viewer's own network, which may be fetched there. */
    var localTrusted: Boolean? = null,
) {
    enum class Source(val label: String) {
        addon("Addon"), opensubtitles("OpenSubtitles"), wyzie("Wyzie"), podnapisi("Podnapisi"), gestdown("Gestdown"), subdl("SubDL"), subsource("SubSource");

        /** Add-ons come first, as the viewer chose them; the others are level. */
        val priority: Int get() = if (ordinal == 0) 3 else 2
    }

    /** How sure a provider is that it is for this very film. */
    data class Match(
        val score: Double? = null,
        val sure: Sure? = null,
        val by: List<String>? = null,
        val reasons: List<String>? = null,
        val degraded: Boolean? = null,
    ) {
        enum class Sure { unknown, low, medium, high, exact;
            val rank: Int get() = ordinal + 1
            companion object { fun of(name: String?): Sure? = entries.firstOrNull { it.name == name } }
        }

        val level: Double
            get() {
                val s = score?.takeIf { it.isFinite() } ?: return 0.0
                return max(0.0, min(1.0, if (s > 1) s / 100 else s))
            }
    }

    data class Rating(val score: Double? = null, val good: Double? = null, val bad: Double? = null, val total: Double? = null)

    val from: String
        get() {
            if (source != Source.addon) return source.label
            val t = title
            if (upstream != null && !t.isNullOrEmpty() && upstream != t) return "$upstream · $t"
            return upstream ?: t ?: source.label
        }

    /** Its release, where it has one worth showing (releaseOf in provider-label.ts). */
    val releaseName: String?
        get() {
            fun meaningful(s: String?): String? = JS.trim(s ?: "").takeIf { it.length > 3 && twoLetters.containsMatchIn(it) }
            return meaningful(release) ?: if (source == Source.addon) null else meaningful(title)
        }

    internal val text: String get() = "${release ?: ""} ${title ?: ""} $url"

    /** What the provider said that another copy of the same subtitle may lack. */
    internal val richness: Int
        get() {
            val texts = listOf(langName, title, displayTitle, label, format, encoding, release, author, uploadedAt, productionType, releaseType, rawFilename, checksum, upstream)
            val numbers = listOf(fps, downloads, fileSize, season, episode)
            val flags = listOf(hearingImpaired, forced, foreignOnly, machineTranslated, fromTrusted, archive, langConfirmed, episodeConfirmed, idConfirmed, exactFile, localTrusted)
            var n = 1 + texts.count { !it.isNullOrEmpty() } + numbers.count { it != null } + flags.count { it != null } + if (rating == null) 0 else 4
            if (match != null) n += 5
            if (needsKey == true) n += 2
            return n
        }

    /** The fields this copy lacks, from another. */
    internal fun filled(o: OnlineSubtitle): OnlineSubtitle = copy(
        langName = langName ?: o.langName, title = title ?: o.title, displayTitle = displayTitle ?: o.displayTitle, label = label ?: o.label,
        format = format ?: o.format, encoding = encoding ?: o.encoding, fps = fps ?: o.fps, hearingImpaired = hearingImpaired ?: o.hearingImpaired,
        forced = forced ?: o.forced, foreignOnly = foreignOnly ?: o.foreignOnly, machineTranslated = machineTranslated ?: o.machineTranslated,
        fromTrusted = fromTrusted ?: o.fromTrusted, release = release ?: o.release, downloads = downloads ?: o.downloads, author = author ?: o.author,
        uploadedAt = uploadedAt ?: o.uploadedAt, rating = rating ?: o.rating, productionType = productionType ?: o.productionType,
        releaseType = releaseType ?: o.releaseType, archive = archive ?: o.archive, rawFilename = rawFilename ?: o.rawFilename,
        fileSize = fileSize ?: o.fileSize, checksum = checksum ?: o.checksum, season = season ?: o.season, episode = episode ?: o.episode,
        langConfirmed = langConfirmed ?: o.langConfirmed, episodeConfirmed = episodeConfirmed ?: o.episodeConfirmed,
        idConfirmed = idConfirmed ?: o.idConfirmed, match = match ?: o.match, needsKey = needsKey ?: o.needsKey, upstream = upstream ?: o.upstream,
        exactFile = exactFile ?: o.exactFile, localTrusted = localTrusted ?: o.localTrusted,
    )

    private companion object {
        val twoLetters = Regex("[A-Za-z0-9]{2}")
    }
}

/** The order online subtitles are listed in (deduplicateAndRankSubtitleResults in subtitles/search.ts). */
object SubtitleOrder {
    /** How one fits the film being watched. */
    internal class Fit(s: OnlineSubtitle, film: ReleaseTags?) {
        var score = 0
        var confidence = 2
        var rank = 1
        var exact = false

        init {
            if (film != null) {
                val f = film.fit(s.text)
                exact = s.exactFile == true
                score = f.score + (if (exact) 200 else 0) - if (s.hearingImpaired == true) 25 else 0
                confidence = if (exact) 5 else when (f.confidence) {
                    ReleaseTags.Fit.Confidence.high -> 4
                    ReleaseTags.Fit.Confidence.medium -> 3
                    ReleaseTags.Fit.Confidence.low -> 2
                    ReleaseTags.Fit.Confidence.wrong -> 0
                }
                rank = f.sourceRank
            }
        }
    }

    private class Entry(var s: OnlineSubtitle, var fit: Fit, val lang: Int)

    private val collator: Collator get() = Collator.getInstance(Locale.US)

    /** Below zero when `a` goes first. */
    private fun compare(a: Entry, b: Entry): Int {
        if (a.fit.exact != b.fit.exact) return if (a.fit.exact) -1 else 1
        for ((x, y) in listOf(a.fit.confidence to b.fit.confidence, a.fit.rank to b.fit.rank, a.fit.score to b.fit.score)) if (x != y) return y - x
        val d = (b.s.downloads ?: 0.0) - (a.s.downloads ?: 0.0)
        if (d != 0.0) return if (d < 0) -1 else 1
        return collator.compare(a.s.title ?: "", b.s.title ?: "")
    }

    private fun copies(a: Entry, b: Entry): Int {
        fun flag(x: Boolean, y: Boolean) = if (x == y) 0 else if (x) -1 else 1
        for (r in listOf(
            flag(a.fit.exact || a.s.exactFile == true, b.fit.exact || b.s.exactFile == true), flag(a.s.needsKey == true, b.s.needsKey == true),
            (b.s.match?.sure?.rank ?: 0) - (a.s.match?.sure?.rank ?: 0),
        )) if (r != 0) return r
        val p = (b.s.match?.level ?: 0.0) - (a.s.match?.level ?: 0.0)
        if (p != 0.0) return if (p < 0) -1 else 1
        for (r in listOf(compare(a, b), b.s.richness - a.s.richness, b.s.source.priority - a.s.source.priority)) if (r != 0) return r
        fun key(s: OnlineSubtitle) = listOf(s.source.name, s.id, s.upstream ?: "", s.release ?: "", s.rawFilename ?: "", s.match?.sure?.name ?: "", JS.string(s.match?.level ?: 0.0))
            .joinToString("|").lowercase()
        return key(a.s).compareTo(key(b.s)).coerceIn(-1, 1)
    }

    /** One of each, the best of the viewer's languages first, then every source in turn so that none buries the others. */
    fun list(all: List<OnlineSubtitle>, langs: List<String>, film: ReleaseTags?, standIn: Boolean = false): List<OnlineSubtitle> {
        val groups = LinkedHashMap<String, MutableList<Entry>>()
        for (s in all) {
            if (!(s.localTrusted == true || standIn || SubtitleAddress.isSafe(s.url))) continue
            val key = "${SubLang.normalize(s.lang)}|${s.url}|${s.title ?: ""}|${s.format ?: ""}"
            groups.getOrPut(key) { mutableListOf() } += Entry(s, Fit(s, film), SubLang.score(s.lang, langs))
        }
        val list = groups.values.map { entries ->
            val group = entries.sortedWith(::copies)
            val one = group[0]
            for (o in group.drop(1)) one.s = one.s.filled(o.s)
            val matches = group.mapNotNull { it.s.match }
            matches.firstOrNull()?.let { m ->
                one.s = one.s.copy(match = m.copy(reasons = matches.flatMap { it.reasons.orEmpty() }.distinct().sorted(), by = matches.flatMap { it.by.orEmpty() }.distinct().sorted()))
            }
            one.fit = Fit(one.s, film)
            one
        }
        val byLanguage = Comparator<Entry> { a, b -> if (a.lang != b.lang) b.lang - a.lang else compare(a, b) }
        val buckets = list.groupBy { it.s.source }.mapValues { it.value.sortedWith(byLanguage) }
        // `groupBy` keeps the order they were first seen in, and the sort keeps it among equals.
        val sources = buckets.keys.sortedByDescending { it.priority }

        val wanted = list.filter { it.lang > 0 }
        val out = mutableListOf<OnlineSubtitle>()
        val seen = HashSet<OnlineSubtitle>()
        wanted.ifEmpty { list }.sortedWith(byLanguage).firstOrNull()?.let {
            out += it.s
            seen += it.s
        }
        for (every in listOf(false, true)) {
            var depth = 0
            var more = true
            while (more) {
                more = false
                for (s in sources) {
                    val b = buckets.getValue(s)
                    if (depth >= b.size) continue
                    more = true
                    val e = b[depth]
                    if ((every || e.lang > 0) && seen.add(e.s)) out += e.s
                }
                depth++
            }
        }
        return out
    }
}
