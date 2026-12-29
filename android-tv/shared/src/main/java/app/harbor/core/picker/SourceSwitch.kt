package app.harbor.core.picker

import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.JS
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.Resolution
import app.harbor.core.streams.ScoredStream
import app.harbor.core.streams.Source
import app.harbor.core.streams.SourceDescription
import app.harbor.core.streams.SourceSort

/**
 * The sources of what plays, to change to another one (player/stream-switcher.tsx, filters-menu.tsx), and an
 * episode's by addon (episode-panel/streams-view.tsx).
 */
data class SourceSwitch(
    val quality: Quality? = null,
    val format: String? = null,
    val addon: String? = null,
    val cachedOnly: Boolean = false,
    val languagesOnly: Boolean = false,
    val showsFlagged: Boolean = false,
) {
    enum class Quality(val text: String) {
        k4("4K UHD"), p1080("1080p"), p720("720p"), p480("480p"), sd("SD"), telecine("Telecine"), telesync("Telesync"), cam("CAM");

        companion object {
            /** How it was filmed says more than how many lines it has. */
            fun of(p: ParsedStream): Quality = when (p.source) {
                Source.cam -> cam
                Source.ts, Source.hdts -> telesync
                Source.tc -> telecine
                else -> when (p.resolution) {
                    Resolution.k4 -> k4
                    Resolution.p1080 -> p1080
                    Resolution.p720 -> p720
                    Resolution.p480 -> p480
                    Resolution.sd -> sd
                }
            }
        }
    }

    /** How many do something. `mode`: the profile's `streamMode`. */
    fun active(mode: String?): Int =
        listOf(mode == "addons" || mode == "p2p", quality != null, format != null, addon != null, cachedOnly, languagesOnly, showsFlagged).count { it }

    data class Row(
        val id: String,
        val source: ScoredStream,
        /** Why it was left out, where it was. */
        val reason: String? = null,
        val isPlaying: Boolean = false,
        val playable: Playable = Playable.yes,
    )

    data class QualityCount(val quality: Quality, val count: Int)

    data class Listing(
        val rows: List<Row> = emptyList(),
        val total: Int = 0,
        val qualities: List<QualityCount> = emptyList(),
        val formats: List<SourceTable.Option> = emptyList(),
        val addons: List<SourceTable.AddonCount> = emptyList(),
        /** What each of the switches hides, or would. */
        val uncached: Int = 0,
        val otherLanguages: Int = 0,
        val flagged: Int = 0,
        /** The choices it was made with: one that names nothing any more is let go, so these are the ones to keep. */
        val choices: SourceSwitch = SourceSwitch(),
    )

    /**
     * `playing`: the source on now, by its key; it stands first whatever is chosen. `languages`: the profile's.
     * `services`: it has a debrid service, without which nothing is said to be cached.
     */
    fun list(
        found: FoundSources, playing: String?, host: RoomSource? = null, languages: List<String>, services: Boolean, sort: SourceSort, here: PlayableHere? = null,
    ): Listing {
        val reasons = found.flagged.asReversed().associate { it.source.rowKey to it.reason }
        val all = found.playable + (if (showsFlagged) found.flagged.map { it.source } else emptyList())
        val tally = all.groupingBy { Quality.of(it.parsed) }.eachCount()
        val formats = all.mapNotNull { SourceTable.sourceGroup(it.parsed.source) }.groupingBy { it }.eachCount()
        val addons = addons(all)
        val now = if (all.isEmpty()) this else copy(
            quality = quality?.takeIf { it in tally }, format = format?.takeIf { it in formats }, addon = addon?.takeIf { a -> addons.any { it.key == a } },
        )
        val instant = all.filter { it.parsed.isInstant }
        var list = (if (cachedOnly && services && instant.isNotEmpty()) instant else all).filter { s ->
            (if (now.addon != null) s.instanceKey == now.addon else !isShop(s.stream)) && (now.quality == null || Quality.of(s.parsed) == now.quality) &&
                (now.format == null || SourceTable.sourceGroup(s.parsed.source) == now.format)
        }
        if (now.addon == null && host != null) list = host.nearest(list)
        list = SourceDescription.sort(list, sort)
        val spoken = if (languages.isEmpty()) list else list.filter { speaks(it.parsed, languages) }
        val others = list.size - spoken.size
        if (languagesOnly) list = spoken
        val on = playing?.let { key -> all.firstOrNull { it.stream.sourceKey == key } }
        if (on != null) list = listOf(on) + list.filter { it.stream.sourceKey != playing }
        val ids = RowIds()
        return Listing(
            rows = list.map { s -> Row(ids.next(s.rowKey), s, reasons[s.rowKey], isPlaying = s == on, playable = here?.check(s.parsed) ?: Playable.yes) },
            total = all.size,
            qualities = Quality.entries.mapNotNull { q -> tally[q]?.let { QualityCount(q, it) } },
            formats = SourceTable.order.getValue(SourceTable.Dim.source).mapNotNull { f -> formats[f]?.let { SourceTable.Option(f, it) } },
            addons = addons, uncached = if (services) all.size - instant.size else 0, otherLanguages = others, flagged = found.flagged.size, choices = now,
        )
    }

    data class Group(val id: String, val name: String, val rows: List<Row>, val instant: Int)

    companion object {
        /** Most first; two of one name say which service they are set up with. */
        private fun addons(list: List<ScoredStream>): List<SourceTable.AddonCount> {
            val names = SourceTable.addonNames(list)
            return list.groupingBy { it.instanceKey }.eachCount().map { SourceTable.AddonCount(it.key, names[it.key] ?: "", it.value) }.sortedByDescending { it.count }
        }

        /** Where a film can be bought: only seen when it is asked for. */
        private fun isShop(s: AddonStream): Boolean = "watchhub" in JS.lowercased("${s.addonId} ${s.addonName}")

        /** What names no language may have any. */
        fun speaks(p: ParsedStream, languages: List<String>): Boolean = StreamChoices.speaks(p.audioLanguages, languages)

        /** An episode's sources under the addons that gave them: whoever has most that start at once first, then most. */
        fun groups(list: List<ScoredStream>, here: PlayableHere? = null): List<Group> {
            val ids = RowIds()
            return list.map { Row(ids.next(it.rowKey), it, playable = here?.check(it.parsed) ?: Playable.yes) }.groupBy { it.source.stream.addonId }
                .map { (id, rows) -> Group(id, rows[0].source.stream.addonName.ifEmpty { id }, rows, rows.count { it.source.parsed.isInstant }) }
                .sortedWith(compareByDescending<Group> { it.instant }.thenByDescending { it.rows.size })
        }
    }
}

/** A sound's language as a flag, where it has a country (flag.tsx), and as two letters. */
object LanguageMark {
    private val countries = mapOf(
        "English" to "GB", "Italian" to "IT", "Russian" to "RU", "Hindi" to "IN", "Spanish" to "ES", "Spanish (Latin America)" to "ES",
        "Korean" to "KR", "Japanese" to "JP", "Chinese" to "CN", "Chinese (Simplified)" to "CN", "Portuguese" to "PT", "Portuguese (Brazil)" to "BR",
        "German" to "DE", "French" to "FR", "Turkish" to "TR", "Arabic" to "SA", "Czech" to "CZ", "Danish" to "DK", "Finnish" to "FI",
        "Hebrew" to "IL", "Hungarian" to "HU", "Dutch" to "NL", "Norwegian" to "NO", "Polish" to "PL", "Romanian" to "RO", "Swedish" to "SE",
        "Thai" to "TH", "Ukrainian" to "UA", "Vietnamese" to "VN", "Indonesian" to "ID", "Greek" to "GR", "Tamil" to "IN", "Telugu" to "IN",
        "Malayalam" to "IN", "Kannada" to "IN", "Bengali" to "BD", "Marathi" to "IN", "Gujarati" to "IN", "Punjabi" to "IN", "Urdu" to "PK",
        "Odia" to "IN", "Assamese" to "IN", "Nepali" to "NP", "Sinhala" to "LK", "Malay" to "MY", "Filipino" to "PH", "Burmese" to "MM",
        "Khmer" to "KH", "Lao" to "LA", "Persian" to "IR", "Pashto" to "AF", "Azerbaijani" to "AZ", "Georgian" to "GE", "Armenian" to "AM",
        "Kazakh" to "KZ", "Uzbek" to "UZ", "Bulgarian" to "BG", "Serbian" to "RS", "Croatian" to "HR", "Bosnian" to "BA", "Slovak" to "SK",
        "Slovenian" to "SI", "Lithuanian" to "LT", "Latvian" to "LV", "Estonian" to "EE", "Icelandic" to "IS", "Irish" to "IE", "Maltese" to "MT",
        "Albanian" to "AL", "Macedonian" to "MK", "Belarusian" to "BY", "Swahili" to "TZ", "Amharic" to "ET", "Afrikaans" to "ZA", "Hausa" to "NG",
        "Yoruba" to "NG", "Igbo" to "NG", "Zulu" to "ZA",
    )

    fun flag(language: String): String? = countries[language]?.map { Character.toString(0x1F1E6 + (it - 'A')) }?.joinToString("")

    /** "EN, DE" for the switch that keeps only those. */
    fun short(languages: List<String>): String = languages.map { JS.uppercased(AutoChoice.code(it)) }.distinct().joinToString(", ")
}
