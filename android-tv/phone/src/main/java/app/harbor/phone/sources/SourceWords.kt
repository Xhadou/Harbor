package app.harbor.phone.sources

import app.harbor.core.base.tr
import app.harbor.core.debrid.DebridWords
import app.harbor.core.debrid.TorrentSource
import app.harbor.core.picker.AddonAnswer
import app.harbor.core.picker.PickDebrid
import app.harbor.core.picker.PickTrouble
import app.harbor.core.picker.SourceTable
import app.harbor.core.picker.TableSource
import app.harbor.core.picker.opensPage
import app.harbor.core.picker.playsFromPeers
import app.harbor.core.picker.sourceKey
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.Resolution
import app.harbor.core.streams.ScoredStream
import app.harbor.core.streams.SourceDescription
import app.harbor.core.streams.SourceSort
import app.harbor.core.streams.StreamCached
import app.harbor.phone.base.SourcesRequest
import app.harbor.phone.player.FilmSource
import app.harbor.tv.Meta
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/** A source in the three things that tell one from another: its quality, its picture and sound, its size and where it is from. */
data class SourceWords(val quality: String, val picture: String, val origin: String) {
    companion object {
        /** `services`: those the profile has a key for. */
        fun of(s: TableSource, services: List<PickDebrid>) = of(s.source.parsed, s.size, s.addonName, services)

        fun of(p: ParsedStream, bytes: Double?, addon: String, services: List<PickDebrid>): SourceWords {
            val facts = SourceDescription.facts(p)
            val size = SourceDescription.formatSize(bytes)
            val known = p.resolution != Resolution.sd || facts.quality != "Unknown quality"
            // "4K Remux" is a 4K, and a remux.
            val release = if (known) facts.quality.drop(p.resolution.text.length).trim() else ""
            val holds = services.filter { p.inLibrary[it.slug] == true || p.cached[it.slug] == true }.map { it.name }
            val page = p.stream.opensPage
            val place = if (page) tr("External") else if (holds.isEmpty()) addon else holds.joinToString(" + ")
            return SourceWords(
                quality = if (known) p.resolution.text else tr("Unknown quality"),
                picture = joined(facts.facts.filter { it != size }),
                origin = joined(listOf(size, release, place, if (p.playsFromPeers && !page) tr("Not cached yet") else null)),
            )
        }

        internal fun joined(parts: List<String?>): String = parts.filterNot { it.isNullOrEmpty() }.joinToString(" · ")
    }
}

/** How soon a source plays, which is what tells two of the same quality apart (SourceNotes.swift). */
data class SourceStart(
    val kind: Kind,
    /** "Instant", "Not cached yet", "P2P". */
    val words: String,
    /** "Cached on TorBox": who has it. */
    val held: String?,
    val seeders: String?,
) {
    /** A debrid service has it, it is a link that plays, it has been asked for, it must come first, or from others, or it is a page. */
    enum class Kind(val symbol: String) { Held("bolt"), Link("bolt"), Queued("clock"), Waits("arrow.down.circle"), Peers("person.2"), Page("arrow.up.forward") }

    val atOnce: Boolean get() = kind == Kind.Held || kind == Kind.Link
    val symbol: String get() = kind.symbol

    companion object {
        /** [services]: those the profile has a key for. */
        fun of(s: ParsedStream, services: List<Pair<DebridSlug, String>>, queuedOn: String? = null): SourceStart {
            fun names(has: Map<DebridSlug, Boolean>) = services.filter { has[it.first] == true }.joinToString(" + ") { it.second }
            val library = names(s.inLibrary)
            val cached = names(s.cached)
            val page = s.stream.opensPage
            val held = if (library.isNotEmpty()) tr("In your {providers} library", "providers" to library) else if (cached.isNotEmpty()) tr("Cached on {providers}", "providers" to cached) else null
            val (kind, words) = when {
                page -> Kind.Page to tr("External")
                held != null -> Kind.Held to tr("Instant")
                queuedOn != null -> Kind.Queued to tr("Queued on {provider}", "provider" to queuedOn)
                StreamCached.isCached(s, emptyList()) -> Kind.Link to tr("Instant")
                TorrentSource.of(s.stream) != null && services.isEmpty() -> Kind.Peers to "P2P"
                else -> Kind.Waits to tr("Not cached yet")
            }
            // An addon's own link says how many share it as well, where it comes from a torrent.
            return SourceStart(kind, words, held, if (page) null else s.seeders?.let { tr("{n} seeders", "n" to it.toInt()) })
        }
    }
}

/** Every dot of a file's name but the one of "5.1". */
private val breaks = Regex("""\.(?!\d(?!\d))|(?<!\d)\.|(?<=\d\d)\.""")

/** The file it is, or what its addon calls it; broken after its dots and not inside its words, and its ending stays with it. */
val ParsedStream.fileLines: String? get() {
    val name = listOf(stream.behaviorHints?.filename, stream.title?.lineSequence()?.firstOrNull { it.isNotEmpty() }, stream.description?.lineSequence()?.firstOrNull { it.isNotEmpty() })
        .firstNotNullOfOrNull { it?.trim()?.ifEmpty { null } } ?: return null
    val end = name.lastIndexOf('.')
    return if (end < 0) name else breaks.replace(name.take(end), ".\u200B") + name.drop(end)
}

/** A source as the player holds it, with the words its own list has for it. */
internal fun filmSource(s: ParsedStream, services: List<PickDebrid>): FilmSource {
    val w = SourceWords.of(s, s.size, s.addonName, services)
    return FilmSource(
        key = s.stream.sourceKey ?: "${s.addonUrl ?: s.addonId}|${s.ordinal}", title = SourceWords.joined(listOf(w.quality, w.picture)), detail = w.origin,
        addon = s.addonName, bingeGroup = s.behaviorHints?.bingeGroup, raw = s,
    )
}

object SourceOrder {
    class Listed(val rows: List<TableSource>, /** The id of the row on top, where it stands there as the best. */ val best: String?)

    /** The best match on top, the rest as it was; only where nobody asked for another order. */
    fun bestFirst(rows: List<TableSource>, best: ScoredStream?, sort: SourceSort): Listed {
        val i = if (sort != SourceSort.default || best == null) -1 else rows.indexOfFirst { it.source == best }
        if (i < 0) return Listed(rows, null)
        return Listed(listOf(rows[i]) + rows.filterIndexed { at, _ -> at != i }, rows[i].id)
    }
}

/** The words of the filters and of what went wrong (modern-filters.tsx, picker-utils.ts). */
object PickerWords {
    fun group(d: SourceTable.Dim): String = when (d) {
        SourceTable.Dim.release -> tr("Release")
        SourceTable.Dim.dub -> tr("Audio")
        SourceTable.Dim.resolution -> tr("Resolution")
        SourceTable.Dim.hdr -> tr("HDR")
        SourceTable.Dim.source -> tr("Source")
        SourceTable.Dim.addon -> tr("Addon")
        SourceTable.Dim.codec -> tr("Video codec")
        SourceTable.Dim.audio -> tr("Audio codec")
        SourceTable.Dim.availability -> tr("Availability")
    }

    fun choice(d: SourceTable.Dim, v: String): String = if (d == SourceTable.Dim.addon) tr("Source") else when (v) {
        "single" -> tr("Single episode")
        "batch" -> tr("Batch")
        "sub" -> tr("Subbed")
        "dub" -> tr("Dubbed")
        "dual" -> tr("Dual")
        "Remux" -> tr("Remux")
        "BluRay" -> "Blu-ray"
        "Cached" -> tr("Cached")
        "Debrid" -> tr("Debrid")
        else -> v
    }

    fun sort(s: SourceSort): String = when (s) {
        SourceSort.default -> tr("Default order")
        SourceSort.sizeDesc -> tr("Largest first")
        SourceSort.sizeAsc -> tr("Smallest first")
        SourceSort.seedersDesc -> tr("Most seeders")
    }

    fun failure(f: AddonAnswer.Failure): String = when (f) {
        AddonAnswer.Failure.timedOut -> tr("timed out")
        AddonAnswer.Failure.refused -> tr("returned an error")
        AddonAnswer.Failure.unreachable -> tr("couldn't be reached")
    }

    /** "Torrentio: timed out", a line for each. */
    fun said(all: List<AddonAnswer>): String = all.joinToString("\n") { f -> "${f.name.ifEmpty { tr("Addon") }}: ${f.failure?.let(::failure).orEmpty()}" }

    /** Why a source can't be opened, from its code. */
    fun trouble(code: String): String = tr(PickTrouble.key(code, DebridWords::key))
}

/** "S2 E8 · Its name". */
val SourcesRequest.episodeLine: String? get() = episode?.let { tr("S{s} E{e}", "s" to it.season, "e" to it.episode) + " · ${it.label}" }

/** With what the title's details add. */
fun SourcesRequest.filled(meta: Meta?): SourcesRequest {
    if (meta == null) return this
    val t = title
    return copy(
        episode = episode ?: meta.videos.firstOrNull { it.id == videoId },
        title = t.copy(
            genres = t.genres.ifEmpty { meta.genres }, background = t.background ?: meta.background, logo = t.logo ?: meta.logo, releaseInfo = t.releaseInfo ?: meta.releaseInfo,
        ),
    )
}

/** What hosts see unless the source names another; some answer browsers and players differently. */
internal const val USER_AGENT = "VLC/3.0.20 LibVLC/3.0.20"

/** What the source's server wants to be told. A line break would add a header of its own. */
internal fun headersOf(s: AddonStream): Map<String, String> {
    val hints = s.behaviorHints
    val from = hints?.proxyHeaders?.get("request") as? kotlinx.serialization.json.JsonObject ?: hints?.headers
    val own = from.orEmpty().mapNotNull { (k, v) -> (v as? JsonPrimitive)?.contentOrNull?.let { k to it } }.toMap()
        .filter { (k, v) -> k.isNotBlank() && k.all { it in '!'..'~' } && v.all { it == '\t' || it in ' '..'~' } }
    return if (own.keys.any { it.equals("User-Agent", ignoreCase = true) }) own else own + ("User-Agent" to USER_AGENT)
}
