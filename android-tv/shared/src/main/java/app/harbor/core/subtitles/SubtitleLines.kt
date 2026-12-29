package app.harbor.core.subtitles

import app.harbor.core.base.tr
import app.harbor.tv.langKey

/** A track of the film, or one the player loaded from a file, as it says of itself. */
data class SubtitleTrack(
    val number: Int,
    val lang: String? = null,
    val title: String? = null,
    val codec: String? = null,
    val external: Boolean = false,
    val isDefault: Boolean = false,
    val forced: Boolean = false,
    val hearingImpaired: Boolean = false,
    val selected: Boolean = false,
    val externalFilename: String? = null,
)

/** One line of the list: a track of the film, or a subtitle found online that isn't fetched yet. */
data class SubtitleLine(
    val id: String,
    val title: String,
    val lang: String,
    val detail: String,
    val tags: List<String>,
    val percent: Int?,
    val external: Boolean,
    val hearingImpaired: Boolean,
    val forced: Boolean,
    val track: SubtitleTrack? = null,
    val found: OnlineSubtitle? = null,
    /** It is surely made for this very release. */
    val sure: Boolean = false,
    /** An add-on would translate it on request; `lang` is then its offer. */
    val offer: Boolean = false,
) {
    companion object {
        internal fun key(lang: String?): String = langKey(lang)

        fun offerName(l: String): String = l.split(' ').filter { it.isNotEmpty() }.joinToString(" ") { it.replaceFirstChar(Char::uppercase) }

        /** A subtitle that surely fits, where the one showing surely doesn't fit as well. */
        fun better(all: List<SubtitleLine>): SubtitleLine? {
            val now = all.firstOrNull { it.track?.selected == true } ?: return null
            val p = now.percent ?: return null
            if (!now.external) return null
            return all.firstOrNull { it.sure && it.lang == now.lang && it.id != now.id && (it.percent ?: 0) >= p + 15 && !it.forced && it.hearingImpaired == now.hearingImpaired }
        }

        /**
         * The film's own first, then what was found online. `spoken` names a language; `files` is the finder's, so a
         * fetched one shows as the track it became.
         */
        fun all(tracks: List<SubtitleTrack>, found: List<RankedSubtitle>, files: Map<String, String>, spoken: (String) -> String): List<SubtitleLine> {
            val byFile = tracks.filter { it.externalFilename != null }.distinctBy { it.externalFilename }.associateBy { it.externalFilename!! }
            val used = HashSet<Int>()
            val online = found.map { r ->
                val s = r.subtitle
                val offer = SubLang.isOffer(s.lang)
                val hi = s.hearingImpaired == true
                val forced = s.forced == true || s.foreignOnly == true
                val track = files[s.url]?.let(byFile::get)
                if (track != null) used.add(track.number)
                val name = spoken(SubLang.offered(s.lang) ?: s.lang)
                SubtitleLine(
                    id = "f" + s.url, title = s.releaseName ?: name, lang = if (offer) s.lang else key(s.lang),
                    detail = listOfNotNull(name.takeIf { s.releaseName != null }, s.from, s.format?.uppercase()).joinToString(" · "),
                    tags = tags(hi, forced) + if (s.machineTranslated == true) listOf("MT") else emptyList(), percent = r.percent, external = true,
                    hearingImpaired = hi, forced = forced, track = track, found = s, sure = r.sure, offer = offer,
                )
            }
            val own = tracks.filter { it.number !in used }.map { t ->
                val lang = key(t.lang)
                val title = t.title?.takeIf { it.isNotEmpty() } ?: spoken(lang)
                SubtitleLine(
                    id = "t${t.number}", title = title, lang = lang,
                    detail = listOfNotNull(spoken(lang).takeIf { it != title }, if (t.external) tr("External") else tr("Embedded"), t.codec?.let(::codec)).joinToString(" · "),
                    tags = tags(t.hearingImpaired, t.forced) + if (t.isDefault) listOf(tr("Default")) else emptyList(), percent = null, external = t.external,
                    hearingImpaired = t.hearingImpaired, forced = t.forced, track = t,
                )
            }
            return own + online
        }

        private fun tags(hi: Boolean, forced: Boolean): List<String> = (if (forced) listOf(tr("Forced")) else emptyList()) + if (hi) listOf("HI") else emptyList()

        private val CODECS = mapOf("subrip" to "SRT", "hdmv_pgs_subtitle" to "PGS", "dvd_subtitle" to "VobSub", "mov_text" to "TX3G", "webvtt" to "WebVTT")

        private fun codec(c: String): String = CODECS[c] ?: c.uppercase()
    }
}
