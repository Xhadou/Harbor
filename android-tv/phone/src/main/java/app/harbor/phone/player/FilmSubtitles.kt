package app.harbor.phone.player

import android.content.Context
import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.Tracks
import androidx.media3.common.util.UnstableApi
import app.harbor.core.subtitles.SubtitleLook
import app.harbor.core.subtitles.SubtitleStore
import app.harbor.core.subtitles.SubtitleTrack
import app.harbor.phone.pages.player.SubtitlePlayer
import app.harbor.tv.AddonSubtitle
import kotlinx.serialization.json.JsonElement
import java.io.File

/** The film's subtitles as the desk picks among them and the panel shows them. */
@OptIn(UnstableApi::class)
class FilmSubtitles(private val film: FilmModel) : SubtitlePlayer {
    private class Entry(val track: SubtitleTrack, val group: Tracks.Group, val at: Int)

    /** Those added are counted apart: the film's own keep their numbers when one comes in between. */
    private fun all(): List<Entry> {
        val picker = film.picker ?: return emptyList()
        val shown = picker.text
        var own = 0; var added = ADDED
        val out = mutableListOf<Entry>()
        for (g in picker.tracks.groups) if (g.type == C.TRACK_TYPE_TEXT) for (i in 0 until g.length) {
            val f = g.getTrackFormat(i)
            val from = picker.addedAs(f.id)
            val n = if (from == null) ++own else ++added
            if (!g.isTrackSupported(i)) continue
            out += Entry(
                SubtitleTrack(
                    number = n, lang = f.language, title = f.label, codec = codec(f), external = from != null,
                    isDefault = from == null && f.selectionFlags and C.SELECTION_FLAG_DEFAULT != 0, forced = f.selectionFlags and C.SELECTION_FLAG_FORCED != 0,
                    hearingImpaired = f.roleFlags and (C.ROLE_FLAG_DESCRIBES_MUSIC_AND_SOUND or C.ROLE_FLAG_CAPTION) != 0,
                    selected = shown?.first == g && shown.second == i, externalFilename = from?.let { Uri.parse(it.url).takeIf { u -> u.scheme == "file" }?.path ?: it.url },
                ), g, i,
            )
        }
        return out
    }

    override val tracks: List<SubtitleTrack> get() = all().map { it.track }
    override val duration: Double? get() = film.duration.takeIf { it > 0 }?.let { it / 1_000.0 }

    override fun choose(number: Int?) {
        if (number == null) return film.quietly { off() }
        all().firstOrNull { it.track.number == number }?.let { e -> film.quietly { pick(e.group, e.at) } }
    }

    override fun add(file: String, title: String, lang: String) = film.put(AddonSubtitle(file, Uri.fromFile(File(file)).toString(), lang, title))
    override fun remember(lang: String) = film.host.rememberTracks(film.request) { it.copy(text = lang) }
    override fun say(words: String) = film.say(words)

    override val delay: Double get() = film.subtitleShift / 1_000.0
    override fun shift(to: Double) = film.shiftSubtitles(Math.round(to * 1_000))
    override val look: SubtitleLook get() = film.settings.look
    override fun change(settings: Map<String, JsonElement?>) = film.change(settings)
    override fun aside(on: Boolean) = film.aside(on)

    private companion object {
        const val ADDED = 1_000

        /** Media3 hands on what it has read of one as its own kind, with what it was in [Format.codecs]. */
        fun codec(f: Format): String? = when (val mime = f.codecs?.takeIf { f.sampleMimeType == MimeTypes.APPLICATION_MEDIA3_CUES } ?: f.sampleMimeType) {
            MimeTypes.APPLICATION_SUBRIP -> "subrip"
            MimeTypes.TEXT_SSA -> "ass"
            MimeTypes.TEXT_VTT, MimeTypes.APPLICATION_MP4VTT -> "webvtt"
            MimeTypes.APPLICATION_PGS -> "hdmv_pgs_subtitle"
            MimeTypes.APPLICATION_VOBSUB -> "dvd_subtitle"
            MimeTypes.APPLICATION_TX3G -> "mov_text"
            else -> mime?.substringAfterLast('/')?.removePrefix("x-")
        }
    }
}

/** The subtitles one profile chose, on this phone. */
class KeptSubtitles(context: Context, private val profile: String) : SubtitleStore {
    private val prefs = context.getSharedPreferences("subtitles", Context.MODE_PRIVATE)
    override fun string(key: String): String? = prefs.getString("$key.$profile", null)
    override fun set(value: String, key: String) = prefs.edit().putString("$key.$profile", value).apply()
}
