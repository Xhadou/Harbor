package app.harbor.core.picker

import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.AudioCodec
import app.harbor.core.streams.Codec
import app.harbor.core.streams.HDRFormat
import app.harbor.core.streams.Hay
import app.harbor.core.streams.JS
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.Resolution
import app.harbor.core.streams.Rx
import app.harbor.core.streams.ScoredStream
import app.harbor.core.streams.Source
import app.harbor.core.streams.SourceDescription
import app.harbor.core.streams.SourceSort
import app.harbor.core.streams.SourceSortable
import app.harbor.core.streams.StreamCached
import app.harbor.core.streams.Tier
import app.harbor.core.streams.at
import app.harbor.core.streams.string
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

// The Table: a source list to sort and filter (play-picker/modern/modern-rules.ts). The List: one addon's sources
// or all, menus for what tells them apart, and an order of its own (stremio-layout.tsx, stream-facets.ts).

data class TableSort(val key: Key, val dir: Direction) {
    /** Swift's `name` is `title` here: every Kotlin enum already has a name of its own. */
    enum class Key(val text: String) { title("name"), resolution("resolution"), seeders("seeders"), size("size") }
    enum class Direction { asc, desc }

    val stored: JsonObject get() = JsonObject(mapOf("key" to JsonPrimitive(key.text), "dir" to JsonPrimitive(dir.name)))

    companion object {
        /** The stored sort is not checked when settings are loaded, so it is checked here. */
        fun of(stored: JsonElement?): TableSort? {
            val key = Key.entries.firstOrNull { it.text == stored.at("key").string } ?: return null
            return TableSort(key, Direction.entries.firstOrNull { it.name == stored.at("dir").string } ?: return null)
        }

        /** Which way a heading sorts first. */
        fun first(key: Key): Direction = if (key == Key.title) Direction.asc else Direction.desc

        /** A heading goes its usual way, then the other one, then back to the page's own order (null). */
        fun next(now: TableSort?, key: Key): TableSort? {
            val first = first(key)
            if (now?.key != key) return TableSort(key, first)
            return if (now.dir == first) TableSort(key, if (first == Direction.asc) Direction.desc else Direction.asc) else null
        }
    }
}

enum class DubSub {
    dub, sub, dual;

    companion object {
        private val japanese = listOf("japanese", "jpn", "jp", "ja")
        private val english = listOf("english", "eng", "en")

        fun of(languages: List<String>, isAnime: Boolean): DubSub? {
            if (!isAnime) return null
            val langs = languages.map(JS::lowercased)
            fun has(set: List<String>) = langs.any { l -> set.any { it in l } }
            return if (has(english)) (if (has(japanese)) dual else dub) else if (has(japanese)) sub else null
        }
    }
}

/** One source with everything a list asks of it, read once: sorting and filtering go over these. */
class TableSource internal constructor(
    val id: String,
    val source: ScoredStream,
    /** Null where nothing says it: the parser answers "SD" when it read no resolution at all. */
    val resolution: Resolution?,
    override val seeders: Double?,
    override val size: Double?,
    val hasAtmos: Boolean,
    val opensPage: Boolean,
    /** What the Table calls cached, whoever says so. */
    val startsAtOnce: Boolean,
    val addonKey: String,
    /** Never the addon's address, which can hold a key: empty where it has no name. */
    val addonName: String,
    val dubSub: DubSub?,
    /** Whether this phone can show it. It only marks the row, which keeps its place. */
    val playable: Playable,
    internal val values: Map<SourceTable.Dim, List<String>>,
) : SourceSortable {
    // Most of the reading, and only the Table shows them: read when somebody asks.
    val line: SourceLine? by lazy(LazyThreadSafetyMode.PUBLICATION) { SourceNames.line(source.stream) }
    val title: SourceTitle by lazy(LazyThreadSafetyMode.PUBLICATION) { SourceNames.title(source.parsed) }
    val words: List<String> by lazy(LazyThreadSafetyMode.PUBLICATION) {
        if (line?.kind == SourceLine.Kind.file) emptyList() else SourceNames.words(source.parsed, all = !opensPage)
    }

    internal fun with(values: Map<SourceTable.Dim, List<String>>) = TableSource(
        id, source, resolution, seeders, size, hasAtmos, opensPage, startsAtOnce, addonKey, addonName, dubSub, playable, values,
    )

    override fun equals(other: Any?): Boolean =
        this === other || other is TableSource && id == other.id && source == other.source && addonName == other.addonName && dubSub == other.dubSub

    override fun hashCode(): Int = id.hashCode()
}

object SourceTable {
    enum class Dim { release, dub, resolution, hdr, source, addon, codec, audio, availability }

    data class Option(val value: String, val count: Int)
    data class Group(val key: Dim, val options: List<Option>)
    data class Groups(val main: List<Group>, val more: List<Group>)

    // Facts

    /** DTS-HD is a sound, an HD-CAM or HDTV can be any resolution, and 1.4k is a count. */
    private val aboveSD = SourceNames.mark(
        """(?:480|720|1080|1440|2160|4320)[pi]|(?<!\d[.,])[48]k|[fqu]hd|(?<!(?:dts|true)[ .-])hd(?![ .-](?:ma|hra|audio|cam|ts|tc|tv|rip))""",
    )
    private val calledSD = SourceNames.mark("""sd|(?!480|720)\d{3}[pi]""")

    /** What a label can say, in the values Harbor has; it has none for the last. */
    private val labelled: List<Pair<Rx, Resolution?>> = listOf(
        SourceNames.mark("""2160[pi]|(?<!\d[.,])4k|u(?:ltra[ -]?)?hd""") to Resolution.k4,
        SourceNames.mark("""1080[pi]|f(?:ull[ -]?)?hd""") to Resolution.p1080,
        SourceNames.mark("""720[pi]""") to Resolution.p720,
        SourceNames.mark("""480[pi]""") to Resolution.p480,
        calledSD to Resolution.sd,
        SourceNames.mark("""(?<!\d[.,])[28]k|qhd|unknown""") to null,
    )
    private val numbered = SourceNames.mark("""\d{3,4}[pi]""")
    private val atmos = SourceNames.mark("atmos")

    private fun texts(s: AddonStream): Hay =
        Hay(listOf(s.name, s.title, s.description, s.behaviorHints?.filename, s.behaviorHints?.fileName).joinToString("\n") { it ?: "" })

    /**
     * Where the parser read no resolution, the one the addon's label says, outside of its own name and
     * if no text says another number. Without one "SD" is no answer with nothing else read either, nor
     * where the addon names a higher one.
     */
    fun resolution(p: ParsedStream): Resolution? {
        val s = p.stream
        if (s.opensPage) return null
        if (p.resolution != Resolution.sd) return p.resolution
        val text = texts(s)
        val label = if (SourceNames.fileInLabel(s) != null) "" else s.name ?: ""
        val labels = listOf(label, label.split(s.addonName.ifEmpty { "\n" }).joinToString("\n")).map(::Hay)
        val said = labelled.filter { (rx, _) -> labels.all(rx::test) }
        if (said.size == 1 && numbered.allMatches(text).all { said[0].first.test(it[0]!!) }) return said[0].second
        val nothingRead = p.source == Source.other && p.codec == Codec.other && p.hdrFormat == null && p.audio.codec == AudioCodec.other
        return if (nothingRead || (aboveSD.test(text) && !calledSD.test(text))) null else Resolution.sd
    }

    /** Harbor's parser keeps one codec of a sound, and Atmos comes on top of these two. */
    fun hasAtmos(p: ParsedStream): Boolean {
        val c = p.audio.codec
        return c == AudioCodec.atmos ||
            ((c == AudioCodec.ddPlus || c == AudioCodec.trueHD) && !atmos.test(p.stream.addonName) && atmos.test(texts(p.stream)))
    }

    /**
     * Whether a debrid's library has it, a check or the addon calls it cached, or it is a link its
     * addon does not call uncached. A web page is never cached, whatever signs it has.
     */
    fun startsAtOnce(p: ParsedStream): Boolean =
        !p.stream.opensPage && (isCachedAnywhere(p) || p.inLibrary.containsValue(true) || isReadyLink(p.stream))

    fun isCachedAnywhere(p: ParsedStream): Boolean = p.cached.containsValue(true) || StreamCached.hasCachedMarker(p.stream)

    internal fun isReadyLink(s: AddonStream): Boolean = !s.url.isNullOrEmpty() && s.infoHash.isNullOrEmpty() && !StreamCached.hasUncachedMarker(s)

    // The filters' values

    private val resolutions = Resolution.entries.map { it.text }
    private val codecs = listOf("HEVC", "AV1", "AVC")

    internal val order: Map<Dim, List<String>> = mapOf(
        Dim.release to listOf("single", "batch"), Dim.dub to listOf("sub", "dub", "dual"), Dim.resolution to resolutions,
        Dim.hdr to listOf("Dolby Vision", "HDR10+", "HDR10", "HLG", "SDR"),
        Dim.source to listOf("Remux", "BluRay", "WEB-DL", "WEBRip", "HDTV", "CAM"), Dim.codec to codecs,
        Dim.audio to listOf("Atmos", "TrueHD", "DTS-HD", "DTS", "DD+"), Dim.availability to listOf("Cached", "Debrid", "P2P"),
    )

    internal fun hdrNames(f: HDRFormat?): List<String> = when (f) {
        null -> listOf("SDR")
        HDRFormat.dv -> listOf("Dolby Vision")
        HDRFormat.dvHDR10 -> listOf("Dolby Vision", "HDR10")
        else -> listOf(f.text)
    }

    internal fun sourceGroup(s: Source): String? = when (s) {
        Source.remux -> "Remux"
        Source.bluRay, Source.bdRip -> "BluRay"
        Source.webDL -> "WEB-DL"
        Source.webRip, Source.hdRip -> "WEBRip"
        Source.hdtv, Source.dvdRip -> "HDTV"
        Source.cam, Source.ts, Source.hdts, Source.tc, Source.scr -> "CAM"
        Source.other -> null
    }

    private fun audioGroup(c: AudioCodec): String? = when (c) {
        AudioCodec.atmos, AudioCodec.trueHD, AudioCodec.dts, AudioCodec.ddPlus -> c.text
        AudioCodec.dtsHDMA -> "DTS-HD"
        else -> null
    }

    /**
     * The addons by the instance asked, each under a name of its own: two of one name say which
     * service they are set up with.
     */
    internal fun addonNames(list: List<ScoredStream>): Map<String, String> {
        val first = LinkedHashMap<String, AddonStream>()
        for (s in list) first.getOrPut(s.instanceKey) { s.stream }
        val times = first.values.groupingBy { it.addonName }.eachCount()
        return first.mapValues { (_, s) -> if (times.getValue(s.addonName) > 1) "${s.addonName} · ${configHint(s.addonUrl)}" else s.addonName }
    }

    private val configured = listOf(
        "torbox=" to "TorBox", "realdebrid=" to "RealDebrid", "alldebrid=" to "AllDebrid", "premiumize=" to "Premiumize",
        "debridlink=" to "DebridLink", "easydebrid=" to "EasyDebrid", "offcloud=" to "Offcloud",
    )

    private fun configHint(url: String?): String = JS.lowercased(url ?: "").let { u -> configured.firstOrNull { it.first in u }?.second ?: "P2P" }

    /**
     * Reads every source once. Ids tell equal sources apart by their place among their equals.
     * `here`: what this phone can show.
     */
    fun read(list: List<ScoredStream>, isEpisode: Boolean, isAnime: Boolean, marksDub: Boolean = true, here: PlayableHere? = null): List<TableSource> {
        val names = addonNames(list)
        val ids = RowIds()
        return list.map { s ->
            val p = s.parsed
            val page = p.stream.opensPage
            val key = s.instanceKey
            val dub = if (marksDub && !page) DubSub.of(p.audioLanguages, isAnime) else null
            val resolution = resolution(p)
            val atmos = hasAtmos(p)
            val ready = startsAtOnce(p)
            val v = HashMap<Dim, List<String>>()
            v[Dim.addon] = listOf(key)
            if (!page) {
                if (isEpisode) v[Dim.release] = listOf(if (p.seasonPack) "batch" else "single")
                dub?.let { v[Dim.dub] = listOf(it.name) }
                resolution?.let { v[Dim.resolution] = listOf(it.text) }
                v[Dim.hdr] = hdrNames(p.hdrFormat)
                sourceGroup(p.source)?.let { v[Dim.source] = listOf(it) }
                if (p.codec.text in codecs) v[Dim.codec] = listOf(p.codec.text)
                audioGroup(p.audio.codec)?.let { v[Dim.audio] = if (it != "Atmos" && atmos) listOf(it, "Atmos") else listOf(it) }
                v[Dim.availability] = listOf(if (ready) "Cached" else if (StreamCached.isP2p(p.stream, p.cached)) "P2P" else "Debrid")
            }
            TableSource(
                id = ids.next(s.rowKey), source = s,
                resolution = resolution, seeders = p.seeders?.takeIf { !page && it >= 0 }, size = p.size?.takeIf { !page && it > 0 },
                hasAtmos = atmos, opensPage = page, startsAtOnce = ready, addonKey = key, addonName = names[key] ?: "", dubSub = dub,
                playable = here?.check(p) ?: Playable.yes, values = v,
            )
        }
    }

    // Condensed

    data class Step(val tier: Tier, val source: TableSource)

    /** The best source of every quality there is, best quality first: what starts at once before the rest. */
    fun steps(all: List<TableSource>): List<Step> {
        val plays = all.filter { !it.opensPage }
        return Tier.entries.mapNotNull { t ->
            val here = plays.filter { it.source.tier == t }
            (here.firstOrNull { it.startsAtOnce } ?: here.firstOrNull())?.let { Step(t, it) }
        }
    }

    data class AddonCount(val key: String, val name: String, val count: Int)

    /** Who the sources come from, in the order they first turn up. */
    fun addons(all: List<TableSource>): List<AddonCount> =
        all.groupBy { it.addonKey }.map { (key, own) -> AddonCount(key, own.first().addonName, own.size) }

    // Sorting

    /** Sources without the sorted value stay at the end in both directions. */
    fun sort(list: List<TableSource>, sort: TableSort?): List<TableSource> {
        if (sort == null) return list
        fun <T> by(value: (TableSource) -> T?, order: Comparator<T>): List<TableSource> {
            val (with, without) = list.map { it to value(it) }.partition { it.second != null }
            val way = if (sort.dir == TableSort.Direction.asc) order else Comparator { a, b -> order.compare(b, a) }
            return (with.sortedWith { a, b -> way.compare(a.second!!, b.second!!) } + without).map { it.first }
        }
        return when (sort.key) {
            TableSort.Key.title -> by({ it.title.text.ifEmpty { null } }, NameOrder)
            TableSort.Key.resolution -> by({ it.resolution?.let { r -> -r.ordinal } }, naturalOrder())
            TableSort.Key.seeders -> by({ it.seeders }, naturalOrder())
            TableSort.Key.size -> by({ it.size }, naturalOrder())
        }
    }

    // Filtering

    private fun matches(s: TableSource, key: Dim, filters: Map<Dim, String>): Boolean = filters[key]?.let { s.values[key]?.contains(it) == true } ?: true

    /** `noneCached`: "Cached only" is on and nothing in the list is cached, so none of it is shown. */
    fun filter(list: List<TableSource>, filters: Map<Dim, String>, noneCached: Boolean = false): List<TableSource> =
        if (noneCached) emptyList() else list.filter { s -> filters.keys.all { matches(s, it, filters) } }

    private val alwaysBehindMore = setOf(Dim.codec, Dim.audio, Dim.availability)

    /**
     * A choice is counted with the other groups as they are. A group whose filter is on stays, with the
     * chosen value, so that a filter can always be let go.
     */
    fun groups(list: List<TableSource>, filters: Map<Dim, String>, noneCached: Boolean = false): Groups {
        val tally = Dim.entries.associateWith { LinkedHashMap<String, Int>() }
        val names = HashMap<String, String>()
        for (s in list) {
            val misses = filters.keys.filter { !matches(s, it, filters) }
            for ((key, counts) in tally) {
                val counted = if (!noneCached && misses.all { it == key }) 1 else 0
                for (v in s.values[key].orEmpty()) counts[v] = (counts[v] ?: 0) + counted
            }
            names[s.addonKey] = s.addonName
        }
        val (more, main) = tally.mapNotNull { (key, counts) ->
            val values = (counts.keys + listOfNotNull(filters[key])).toList()
            if (values.size < 2 && filters[key] == null) null else Group(key, ordered(key, values, names).map { Option(it, counts[it] ?: 0) })
        }.partition { it.key in alwaysBehindMore }
        val tooMany = if (main.size > 5) main.filter { it.key == Dim.source } else emptyList()
        return Groups(main - tooMany.toSet(), tooMany + more)
    }

    private fun ordered(key: Dim, values: List<String>, names: Map<String, String>): List<String> {
        if (key == Dim.addon) {
            val (known, gone) = values.partition { it in names }
            return known.sortedWith { a, b -> NameOrder.compare(names.getValue(a), names.getValue(b)).takeIf { it != 0 } ?: NameOrder.compare(a, b) } + gone
        }
        val order = order.getValue(key)
        return values.sortedBy { order.indexOf(it).takeIf { at -> at >= 0 } ?: order.size }
    }

    // The List

    /** One menu over the List: what can be chosen now, each with its count, and how many there are without a choice. */
    data class Menu(val key: Dim, val options: List<Option>, val total: Int)

    private val menuKeys = listOf(Dim.resolution, Dim.source, Dim.codec, Dim.hdr, Dim.audio, Dim.availability)

    /** Read with the List's own, coarser values: four resolutions, HDR or not, one sound each. */
    fun readList(list: List<ScoredStream>, isEpisode: Boolean, isAnime: Boolean, marksDub: Boolean = true, here: PlayableHere? = null): List<TableSource> =
        read(list, isEpisode, isAnime, marksDub, here).map { row ->
            val p = row.source.parsed
            val v = HashMap<Dim, List<String>>()
            v[Dim.addon] = row.values.getValue(Dim.addon)
            v[Dim.resolution] = listOf(if (p.resolution <= Resolution.p720) p.resolution.text else "SD")
            sourceGroup(p.source)?.let { v[Dim.source] = listOf(it) }
            if (p.codec.text in codecs) v[Dim.codec] = listOf(p.codec.text)
            v[Dim.hdr] = listOf(if (p.hdrFormat == null) "SDR" else "HDR")
            audioGroup(p.audio.codec)?.let { v[Dim.audio] = listOf(it) }
            v[Dim.availability] = listOf(if (StreamCached.isP2p(p.stream, p.cached)) "P2P" else if (p.cached.containsValue(true)) "Cached" else "Debrid")
            row.with(v)
        }

    /**
     * The menus over `list` (one addon's, or all), counted with the others' choices as they are. A menu with
     * one thing to choose is none, unless it is what narrows the list.
     */
    fun menus(list: List<TableSource>, filters: Map<Dim, String>): List<Menu> = menuKeys.mapNotNull { key ->
        val rest = filter(list, filters - key)
        val counts = rest.flatMap { it.values[key].orEmpty() }.groupingBy { it }.eachCount()
        val options = (if (key == Dim.hdr) listOf("HDR", "SDR") else order.getValue(key)).mapNotNull { v -> counts[v]?.let { Option(v, it) } }
        if (options.size >= 2 || key in filters) Menu(key, options, rest.size) else null
    }

    /** The choices that still name something in the list: one that names nothing any more is let go. */
    fun holding(filters: Map<Dim, String>, list: List<TableSource>): Map<Dim, String> {
        var kept = filters
        while (true) {
            val gone = menus(list, kept).firstOrNull { m -> kept[m.key]?.let { on -> m.options.none { it.value == on } } == true } ?: return kept
            kept = kept - gone.key
        }
    }

    private val mustFetch = Rx("""[⏳⌛⬇⏬🔽]|\bdownload(ing)?\b|\bqueued?\b|\bnot[\s_-]?cached\b""", "iu")
    private val instant = Rx("""\binstant\b""")

    /**
     * The List's order. `ranked`: as the page ranks it already, by the addons' order;
     * else by addon (`rank`: their addresses in order), with what has to be fetched first after the rest.
     */
    fun listed(
        list: List<TableSource>, filters: Map<Dim, String>, by: SourceSort, addon: String? = null, ranked: Boolean, rank: Map<String, Int>,
    ): List<TableSource> {
        val here = filter(if (addon == null) list else list.filter { it.addonKey == addon }, filters)
        if (by != SourceSort.default) return SourceDescription.sort(here, by)
        if (addon != null || ranked) return here
        return here.map { s ->
            val p = s.source.stream
            val words = "${p.name ?: ""} ${p.title ?: ""} ${p.description ?: ""}"
            val shop = p.addonId.contains("watchhub", ignoreCase = true) || p.addonName.contains("watchhub", ignoreCase = true)
            val ready = instant.test(JS.lowercased(words)) || '⚡' in words
            s to intArrayOf(if (shop) 1 else 0, if (mustFetch.test(words)) 1 else 0, rank[p.addonUrl ?: ""] ?: 9999, if (ready) 0 else 1)
        }.sortedWith(compareBy({ it.second[0] }, { it.second[1] }, { it.second[2] }, { it.second[3] })).map { it.first }
    }

    /** The addons to choose from, in the order they are installed. */
    fun addons(all: List<TableSource>, rank: Map<String, Int>): List<AddonCount> = addons(all).sortedBy { rank[it.key] ?: Int.MAX_VALUE }
}

/** Ids for rows: equal sources are told apart by their place among their equals. */
internal class RowIds {
    private val seen = HashMap<String, Int>()

    fun next(key: String): String {
        val nth = seen[key] ?: 0
        seen[key] = nth + 1
        return if (nth == 0) key else "$key|$nth"
    }
}

/** The addon as installed: the same one can be there twice, set up differently. */
val ScoredStream.instanceKey: String get() = stream.addonUrl ?: stream.addonId

/**
 * What stays the same of a source while the list around it changes. One torrent can be offered
 * behind several links.
 */
val ScoredStream.rowKey: String
    get() {
        val s = stream
        val what = if (!s.infoHash.isNullOrEmpty()) "h:${s.infoHash}:${s.fileIdx?.let(JS::string) ?: ""}" else "u:${s.url ?: s.title ?: s.name ?: ""}"
        return "$instanceKey|${s.addonId}:$what|${s.url ?: s.externalUrl ?: s.ytId ?: ""}"
    }
