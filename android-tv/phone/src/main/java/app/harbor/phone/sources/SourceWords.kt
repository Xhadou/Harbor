package app.harbor.phone.sources

import app.harbor.core.base.tr
import app.harbor.core.debrid.DebridWords
import app.harbor.core.picker.AddonAnswer
import app.harbor.core.picker.PickDebrid
import app.harbor.core.picker.PickTrouble
import app.harbor.core.picker.SourceTable
import app.harbor.core.picker.TableSource
import app.harbor.core.picker.opensPage
import app.harbor.core.picker.playsFromPeers
import app.harbor.core.picker.sourceKey
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.Resolution
import app.harbor.core.streams.ScoredStream
import app.harbor.core.streams.SourceDescription
import app.harbor.core.streams.SourceSort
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
