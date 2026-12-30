package app.harbor.core.picker

import app.harbor.core.debrid.TorrentRules
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.EpisodeFile
import app.harbor.core.streams.JS
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.Resolution
import app.harbor.core.streams.Rx
import app.harbor.core.streams.ScoredStream
import app.harbor.core.streams.StreamParser
import app.harbor.core.streams.StreamScoring
import app.harbor.core.streams.StreamTrust
import app.harbor.core.streams.array
import app.harbor.core.streams.string
import kotlinx.serialization.json.JsonObject

/**
 * What may start by itself and in which order: one rule for Play, the next episode and what is fetched ahead
 * (play-picker/use-auto-candidates.ts, use-auto-fire.ts).
 */
data class AutoChoice(
    val name: String = "",
    /** Everything the title is known by; an anime's sources may call it any of them. */
    val titles: List<String> = emptyList(),
    /** Null for a film, and for an anime listing, which counts its episodes its own way. */
    val season: Int? = null,
    val episode: Int? = null,
    val isAnime: Boolean = false,
    /** The safety filter is off: names aren't held against a source either. */
    val unchecked: Boolean = false,
    val languages: List<String> = emptyList(),
    /** A child's profile: 1080p before 4K. */
    val prefers1080: Boolean = false,
    /** A season keeps to its source: one that holds all of it is welcome. */
    val prefersPacks: Boolean = false,
    /** What this very video was played from. */
    val played: PlayedSource? = null,
    /** What the show is watched from, and whether that is the season's own, which goes before `played`. */
    val series: PlayedSource? = null,
    val locked: Boolean = false,
    /** Nothing but those two may start: the profile picks everything else by hand. */
    val knownOnly: Boolean = false,
    /** The addons in the profile's order, by id, and whether one is among them that finds more than Torrentio: see `taking`. */
    val addons: List<String> = emptyList(),
    val strong: Boolean = false,
    val torrents: TorrentRules = TorrentRules(),
    /** Torrents may start by themselves. */
    val peers: Boolean = false,
    /** What a party's host has on. */
    val host: RoomSource? = null,
    val dead: DeadSources.List = DeadSources.List(),
    /** Failed since the app was opened, by `sourceKey`. */
    val failed: Set<String> = emptySet(),
    /** What this phone can show. What it can't is tried after everything it can. */
    val here: PlayableHere? = null,
    /** Mobile data is to be spared: 720p at most, or the smallest there is. */
    val smaller: Boolean = false,
) {
    fun taking(list: List<Addon>): AutoChoice = copy(addons = list.map { it.id }, strong = list.any { finders.test(it.name) })

    // Facts of a source

    private fun covers(p: ParsedStream, season: Int, episode: Int): Boolean =
        p.season == season && p.episode != null && episode >= p.episode && episode <= (p.episodeEnd ?: p.episode)

    /** The file says another episode. */
    internal fun isOther(p: ParsedStream): Boolean {
        if (episode == null || p.episode == null) return false
        return if (season != null && p.season != null) !covers(p, season, episode) else p.episode != episode
    }

    internal fun isExact(p: ParsedStream): Boolean {
        if (episode == null) return false
        return if (season != null && p.season != null) covers(p, season, episode) else p.episode == episode
    }

    private fun isPack(p: ParsedStream): Boolean = episode != null && (p.seasonPack || (!isExact(p) && p.size != null && p.size > pack))

    internal fun isNamed(p: ParsedStream): Boolean {
        if (unchecked || p.seasonPack || p.fileIdx != null || p.parsedTitle.isEmpty()) return true
        if (isAnime) return titles.isEmpty() || titles.any { StreamTrust.titleTokensPresent(it, p.parsedTitle) }
        return name.isEmpty() || StreamTrust.titleTokensPresent(name, p.parsedTitle)
    }

    private fun hasFailed(s: AddonStream): Boolean = dead.has(s) || (failed.isNotEmpty() && s.sourceKey?.let(failed::contains) == true)

    internal fun shows(p: ParsedStream): Boolean = here?.check(p)?.plays != false

    /** Whether it can start without a question. */
    fun starts(p: ParsedStream): Boolean = isReady(p) || !p.url.isNullOrEmpty() || (peers && torrents.allows(p))

    // The order

    private fun sorted(all: List<ScoredStream>): List<ScoredStream> {
        val places = addons.withIndex().associate { it.value to it.index }
        return all.map { s ->
            val p = s.parsed
            val at = p.stream
            val k = ArrayList<Double>(12)
            fun no(good: Boolean) { k += if (good) 0.0 else 1.0 }
            if (host != null) k += -host.match(p)
            no(!isHub(at))
            k += if (isReady(p)) (if (isExact(p)) 0.0 else 1.0) else 2.0
            no(isNamed(p))
            no(own.test(at.title ?: ""))
            no(isPack(p) == prefersPacks)
            no(!needsFetching(at))
            if (prefers1080) k += forChildren.indexOf(p.resolution).toDouble()
            if (strong) no(!isTorrentio(at))
            no(speaks(p, languages))
            k += (places[at.addonId] ?: 9999).toDouble()
            no(isInstant(at))
            s to k
        }.sortedWith { a, b ->
            for (i in a.second.indices) a.second[i].compareTo(b.second[i]).takeIf { it != 0 }?.let { return@sortedWith it }
            0
        }.map { it.first }
    }

    /**
     * Best first. `all`: the list as the settings leave it; `raw`: before they narrowed it, where what was played
     * last is looked for.
     */
    fun candidates(all: List<ScoredStream>, raw: List<ScoredStream> = all): List<ScoredStream> {
        fun fits(s: ScoredStream) = !s.stream.opensPage && !hasFailed(s.stream) && !isHub(s.stream) && !isOther(s.parsed)
        fun quick(s: ScoredStream) = isReady(s.parsed) || !s.stream.url.isNullOrEmpty()
        val order = sorted(all)
        val out = LinkedHashMap<String, ScoredStream>()
        fun push(s: ScoredStream?) {
            if (s == null || !fits(s) || !(quick(s) || torrents.allows(s.parsed))) return
            val at = s.stream
            out.getOrPut(at.url ?: at.infoHash ?: "${at.addonId}:${at.title ?: ""}") { s }
        }
        if (host == null) {
            val known = raw.filter(::fits)
            val ready = known.filter(::quick)
            val last = played?.remembered(known)?.takeIf(::quick)
            if (!locked) push(last)
            if (series != null) {
                push(if (locked) series.nearest(ready, series::isSource) else series.nearest(ready, series::isRelease))
                if (!locked) push(series.nearest(ready, series::isLikeIt))
                // Its quality counts for more than its group.
                if (series.resolution != null) {
                    val same = all.filter { it.parsed.resolution.text == series.resolution }
                    push((same.firstOrNull { series.addonId == null || series.isOffered(it.stream) } ?: same.firstOrNull())?.takeIf(::quick))
                }
            }
            if (locked) push(last)
        }
        if (!knownOnly || host != null) order.forEach(::push)
        if (out.isEmpty() && host != null) {
            val theirs = host.stream?.takeIf { torrents.enabled } ?: return listOfNotNull(order.firstOrNull(::fits))
            val p = StreamParser.parse(theirs)
            return listOf(ScoredStream(p, 0.0, emptyList(), StreamScoring.tier(p)))
        }
        val best = if (smaller) out.values.sortedWith(compareBy<ScoredStream> { spared(it.parsed) }.thenBy { if (spared(it.parsed) == 0) 0.0 else it.parsed.size ?: Double.MAX_VALUE }) else out.values
        return best.partition { shows(it.parsed) }.let { it.first + it.second }
    }

    /** How well a source spares mobile data: 0 for 720p and less, 1 where none was named, 2 for more. */
    private fun spared(p: ParsedStream): Int = when (p.resolution) { Resolution.p720, Resolution.p480 -> 0; Resolution.sd -> 1; else -> 2 }

    /** Nothing smaller needs to be waited for. */
    internal fun isSmall(p: ParsedStream): Boolean = !smaller || spared(p) == 0

    // What was played last

    /** What it is waited for: the video's own source, unless the season keeps to one. */
    val last: PlayedSource? get() = if (locked) series else played ?: series

    internal fun isLast(s: ScoredStream?): Boolean {
        val last = last ?: return false
        val p = s?.parsed ?: return false
        return isLastRelease(p) && (last.addonId == null || last.isOffered(p.stream))
    }

    /** The same, whichever addon has it. */
    private fun isLastRelease(p: ParsedStream): Boolean {
        val last = last ?: return false
        return if (locked) last.isSource(p) else last.isRelease(p) || (played != null && last.isFile(p))
    }

    /** It starts at once and is what was watched, so there is nothing to wait for. */
    internal fun isAsLast(s: ScoredStream?): Boolean = s != null && isReady(s.parsed) && shows(s.parsed) && isLastRelease(s.parsed)

    companion object {
        private val finders = Rx("mediafusion|comet", "i")
        private val torrentio = Rx("torrentio", "i")
        private val hub = Rx("watchhub", "i")
        private val own = Rx("""\(your media\)""", "i")
        private val instant = Rx("""\binstant\b""")
        private val fetches = Rx("""[⏳⌛⬇⏬🔽]|\bdownload(ing)?\b|\bqueued?\b|\bnot[\s_-]?cached\b""", "iu")
        private const val pack = 12 * 1024 * 1024 * 1024.0
        private val forChildren = listOf(Resolution.p1080, Resolution.p720, Resolution.p480, Resolution.k4, Resolution.sd)

        private fun words(s: AddonStream): String = "${s.name ?: ""} ${s.title ?: ""} ${s.description ?: ""}"

        internal fun isTorrentio(s: AddonStream): Boolean = torrentio.test(s.addonName)
        private fun isHub(s: AddonStream): Boolean = hub.test(s.addonId) || hub.test(s.addonName)

        /** It starts at once, from a service or by its own link. */
        internal fun isReady(p: ParsedStream): Boolean =
            SourceTable.isCachedAnywhere(p) || p.inLibrary.containsValue(true) || SourceTable.isReadyLink(p.stream)

        private fun needsFetching(s: AddonStream): Boolean = fetches.test(words(s))
        internal fun isInstant(s: AddonStream): Boolean = JS.lowercased(words(s)).let { '⚡' in it || instant.test(it) }

        internal fun speaks(p: ParsedStream, languages: List<String>): Boolean = languages.isEmpty() || StreamChoices.speaks(p.audioLanguages, languages)

        private val names = mapOf(
            "english" to "en", "portuguese" to "pt", "spanish" to "es", "french" to "fr", "german" to "de", "italian" to "it", "japanese" to "ja",
            "korean" to "ko", "chinese" to "zh", "russian" to "ru", "hindi" to "hi", "arabic" to "ar", "dutch" to "nl", "polish" to "pl",
            "turkish" to "tr", "swedish" to "sv", "norwegian" to "no", "danish" to "da", "finnish" to "fi", "czech" to "cs", "hungarian" to "hu",
            "romanian" to "ro", "hebrew" to "he", "thai" to "th", "vietnamese" to "vi", "ukrainian" to "uk",
        )

        internal fun code(name: String): String = JS.lowercased(JS.trim(name)).let { if (it == "jp") "ja" else names[it] ?: it.take(2) }

        /**
         * The languages a source is best in: the profile's own and its audio languages; Japanese for anime only, and
         * "Original" is the title's own language where that is known.
         */
        fun languages(settings: JsonObject?, anime: Boolean, original: String?): List<String> {
            fun list(field: String) = settings?.get(field).array.orEmpty().mapNotNull { it.string }
            val mine = (list("preferredLanguages") + list("preferredAudioLangs") + (if (anime) listOf("Japanese") else emptyList()))
                .filter { anime || code(it) != "ja" }.distinctBy(::code)
            if (originalLanguage !in mine) return mine
            val key = langKey(original)
            val own = if (key != "und") englishName(key) else if (anime) "Japanese" else null
            return mine.mapNotNull { if (it == originalLanguage) own else it }.distinctBy(::langKey)
        }
    }
}

// When it is time

/** How long the addons are waited for before the best of what came starts (use-auto-fire.ts). */
class AutoSettle {
    data class Now(
        /** Seconds since the search began, and since the first sources came. */
        val sinceStart: Double,
        val sinceFirst: Double?,
        /** The addons by id. */
        val asked: List<String>,
        val answered: List<String>,
        /** Carries on where the video was left: its source of then needn't wait for others. */
        val resumes: Boolean = false,
    )

    /** Whether to start now, else the moment (seconds from now) to ask again if no addon answers before. */
    data class Verdict(val go: Boolean, val again: Double? = null)

    /** Whether the source of last time can still come, from an addon that hasn't answered. */
    fun lacksLast(now: Now, choice: AutoChoice, order: List<ScoredStream>): Boolean {
        val addon = choice.last?.addonId ?: return false
        if (now.asked.none { PlayedSource.identity(it) == addon }) return false
        return now.answered.none { PlayedSource.identity(it) == addon } && !choice.isLast(order.firstOrNull())
    }

    /** Whether it is waited for: an addon may take a minute, so not without end where something else can start. */
    fun awaitsLast(now: Now, choice: AutoChoice, order: List<ScoredStream>): Boolean =
        lacksLast(now, choice, order) && !choice.isAsLast(order.firstOrNull()) && restForLast(now, choice, order) != 0.0

    /** The seconds left of that; null while nothing else can start that this phone shows. */
    private fun restForLast(now: Now, choice: AutoChoice, order: List<ScoredStream>): Double? {
        val first = now.sinceFirst ?: return null
        val top = order.firstOrNull()?.parsed ?: return null
        if (!choice.starts(top) || !choice.shows(top)) return null
        return ((if (choice.locked) lockedGrace else lastGrace) - first).coerceAtLeast(0.0)
    }

    /** Every addon has answered: how long what the services hold may still take. Null: it is needed. */
    fun restForServices(choice: AutoChoice, order: List<ScoredStream>): Double? {
        val top = order.firstOrNull() ?: return null
        val p = top.parsed
        if (!AutoChoice.isReady(p) || !choice.isNamed(p) || !qualifies(p, choice) || !choice.shows(p)) return null
        return if (choice.isLast(top)) 0.0 else servicesGrace
    }

    fun ready(now: Now, choice: AutoChoice, order: List<ScoredStream>): Verdict {
        if (now.answered.size >= now.asked.size) return Verdict(true)
        val top = order.firstOrNull() ?: return Verdict(false)
        if (now.sinceFirst == null || !choice.starts(top.parsed)) return Verdict(false)
        if (!choice.isSmall(top.parsed) && now.sinceStart < cap) return Verdict(false, cap - now.sinceStart)
        if (awaitsLast(now, choice, order)) return Verdict(false, restForLast(now, choice, order))
        val first = now.sinceFirst
        val p = top.parsed
        val isLast = choice.isLast(top)
        if (now.resumes && choice.played != null && isLast) return Verdict(true)
        val speaks = AutoChoice.speaks(p, choice.languages)
        // What this phone can't show is only started when nothing else is left to wait for.
        val safe = choice.isNamed(p) && qualifies(p, choice) && choice.shows(p)
        val least = if (choice.episode != null && order.none { AutoChoice.isReady(it.parsed) && qualifies(it.parsed, choice) }) forEpisode else least
        if ((choice.last == null || isLast) && safe && speaks && AutoChoice.isReady(p) && AutoChoice.isInstant(p.stream) &&
            (!choice.strong || !AutoChoice.isTorrentio(p.stream)) && first >= grace
        ) return Verdict(true)
        if (safe && speaks && first >= least) return Verdict(true)
        if (speaks && now.answered.size >= now.asked.size * share && first >= AutoSettle.least) return Verdict(true)
        if (now.sinceStart >= cap) return Verdict(true)
        return Verdict(false, listOf(grace - first, least - first, AutoSettle.least - first, cap - now.sinceStart).filter { it > 0 }.minOrNull())
    }

    /** The very episode, as its file says or its name reads. */
    private fun qualifies(p: ParsedStream, c: AutoChoice): Boolean {
        if (c.episode == null || c.isExact(p)) return true
        if (p.episode != null) return false
        val name = p.hintedFilename?.trim()?.ifEmpty { null } ?: (p.title ?: "").split("\n").map { it.trim() }.firstOrNull { it.isNotEmpty() } ?: ""
        return EpisodeFile.variantMatch(name, c.season, c.episode)
    }

    companion object {
        /** The whole search gives up after this, and the list is the viewer's. */
        const val most = 45.0
        const val least = 1.5
        private const val forEpisode = 4.0
        private const val cap = 10.0
        private const val grace = 0.35
        private const val share = 0.8
        /** How long the addon of last time is waited for while another source could start; longer where a season keeps to its source. */
        private const val lastGrace = 5.0
        private const val lockedGrace = 10.0
        /** How long what the services hold is waited for, likewise. */
        internal const val servicesGrace = 2.5
    }
}
