package app.harbor.tv

import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer

private const val OFF = "off"

/**
 * The addon's subtitle in use, and the video it was for, while the app runs: another source of
 * the same video starts with it. Languages are remembered per show instead ([TrackMemory]).
 */
class TrackPrefs {
    var textSub: AddonSubtitle? = null
    var textVideo: String? = null
}

/**
 * What the viewer asked for, held against ExoPlayer's tracks. Adding an addon's subtitle
 * prepares the video again, which builds new track groups and drops the choices made on the
 * old ones; each time the tracks change, the wanted audio and subtitle are put back.
 *
 * [plan] is where playback starts (the show's last choice, then the profile's languages);
 * [remember] keeps a choice made in the panel for the show.
 */
@androidx.annotation.OptIn(UnstableApi::class)
class TrackPicker(
    private val player: ExoPlayer,
    private val prefs: TrackPrefs,
    private val videoId: String,
    val plan: TrackPlan,
    private val addonsFirst: Boolean,
    private val remember: ((ShowTracks) -> ShowTracks) -> Unit,
    /** Words that keep a track from being picked by itself (`trackBlockWords`), in small letters. */
    private val blocked: List<String> = emptyList(),
    /** With the sound in one of the subtitle languages: a forced track, or none (`forcedSubsWhenNativeAudio`). */
    private val forcedWithNativeAudio: Boolean = false,
) {
    /** The film is heard in a language subtitles are wanted in, and only forced ones are to show. */
    var native = false
        private set
    var tracks by mutableStateOf(player.currentTracks)
        private set
    private val added = mutableListOf<AddonSubtitle>()
    /** A track's format id, or [OFF] for no subtitles. Null: as ExoPlayer chose. */
    private var wantText: String? = null
    private var wantAudio: String? = null

    fun onTracks(t: Tracks) { tracks = t; reconcile() }

    /** The subtitle to be shown, also while the player is still changing to it. */
    val text: Pair<Tracks.Group, Int>?
        get() = when (val w = wantText) {
            null -> tracks.groups.filter { it.type == C.TRACK_TYPE_TEXT }.firstNotNullOfOrNull { g -> (0 until g.length).firstOrNull(g::isTrackSelected)?.let { g to it } }
            OFF -> null
            else -> find(C.TRACK_TYPE_TEXT, w)
        }

    val textOff: Boolean get() = tracks.groups.none { it.type == C.TRACK_TYPE_TEXT && it.isSelected }

    fun pick(g: Tracks.Group, i: Int) {
        val lang = langKey(g.getTrackFormat(i).language)
        if (g.type == C.TRACK_TYPE_AUDIO) remember { it.copy(audio = lang) }
        else { remember { it.copy(text = lang) }; prefs.textSub = null }
        take(g, i)
    }

    fun off() {
        remember { it.copy(text = OFF_KEY) }
        prefs.textSub = null
        textNone()
    }

    fun pick(s: AddonSubtitle) {
        remember { it.copy(text = langKey(s.lang)) }
        prefs.textSub = s; prefs.textVideo = videoId
        take(s)
    }

    private fun take(g: Tracks.Group, i: Int) {
        if (g.type == C.TRACK_TYPE_AUDIO) wantAudio = g.getTrackFormat(i).id else wantText = g.getTrackFormat(i).id
        select(g, i)
    }

    private fun take(s: AddonSubtitle) {
        wantText = idOf(s)
        if (added.none { it.url == s.url }) { added += s; rebuild() } else reconcile()
    }

    private fun textNone() {
        wantText = OFF
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .clearOverridesOfType(C.TRACK_TYPE_TEXT).setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true).build()
    }

    private var audioCarried = false
    private var textCarried = false

    /**
     * Puts the [plan] on this player, once each: audio in the first language the file has;
     * subtitles in the first language found, from the file. The addons' subtitles are only
     * looked at for the language chosen for the show: the Mac only takes one by itself once it
     * has checked its timing, which the TV can't, and adding one prepares the video again.
     * No language found: no subtitles, as on the Mac.
     */
    fun carry(addonSubs: List<AddonSubtitle>?) {
        if (tracks.groups.isEmpty()) return
        if (!audioCarried) {
            audioCarried = true
            val sound = plan.audio.firstNotNullOfOrNull { lang -> firstOf(C.TRACK_TYPE_AUDIO) { langKey(it.language) == lang } }
            sound?.let { (g, i) -> take(g, i) }
            val heard = sound?.let { (g, i) -> g.getTrackFormat(i) } ?: tracks.groups.filter { it.type == C.TRACK_TYPE_AUDIO }
                .firstNotNullOfOrNull { g -> (0 until g.length).firstOrNull(g::isTrackSelected)?.let(g::getTrackFormat) }
            native = forcedWithNativeAudio && heard != null && langKey(heard.language) in plan.text
        }
        if (textCarried) return
        if (plan.textOff) { textCarried = true; textNone(); return }
        if (native) {
            textCarried = true
            val forced = plan.text.firstNotNullOfOrNull { lang -> firstOf(C.TRACK_TYPE_TEXT) { langKey(it.language) == lang && it.selectionFlags and C.SELECTION_FLAG_FORCED != 0 } }
            if (forced != null) take(forced.first, forced.second) else textNone()
            return
        }
        plan.text.forEachIndexed { n, lang ->
            firstOf(C.TRACK_TYPE_TEXT) { langKey(it.language) == lang && it.selectionFlags and C.SELECTION_FLAG_FORCED == 0 }
                ?.let { (g, i) -> textCarried = true; take(g, i); return }
            if (n == 0 && addonsFirst) {
                if (addonSubs == null) return
                addonSubs.firstOrNull { langKey(it.lang) == lang }?.let { textCarried = true; take(it); return }
            }
        }
        textCarried = true
        textNone()
    }

    /** The first of the tracks that may be picked: without the blocked ones, or of all of them when every one is. */
    private fun firstOf(type: Int, match: (androidx.media3.common.Format) -> Boolean): Pair<Tracks.Group, Int>? {
        val all = tracks.groups.filter { it.type == type }.flatMap { g -> (0 until g.length).filter(g::isTrackSupported).map { g to it } }
        return allowed(all, blocked) { (g, i) -> g.getTrackFormat(i).label }.firstOrNull { (g, i) -> match(g.getTrackFormat(i)) }
    }

    /** The track an addon's subtitle became, once the player has loaded it. */
    fun trackOf(s: AddonSubtitle): Pair<Tracks.Group, Int>? = find(C.TRACK_TYPE_TEXT, idOf(s))

    /** Whether a text track is one of the addon subtitles put in, not one inside the file. */
    fun isAdded(id: String?): Boolean = addedAs(id) != null

    /** The subtitle from outside that a text track was put in as. */
    fun addedAs(id: String?): AddonSubtitle? = id?.let { added.firstOrNull { s -> id.endsWith(idOf(s)) } }

    /**
     * Another source of the same video, with an addon's subtitle in use: it goes into the first
     * prepare (see [config]) rather than preparing the video a second time once it plays.
     */
    fun seed(s: AddonSubtitle) { added += s; wantText = idOf(s); textCarried = true }

    private fun rebuild() {
        val item = player.currentMediaItem ?: return
        player.setMediaItem(item.buildUpon().setSubtitleConfigurations(added.map(::config)).build(), player.currentPosition)
        player.prepare()
    }

    companion object {
        /** The subtitle an addon's file is put into the video as. */
        fun config(s: AddonSubtitle): MediaItem.SubtitleConfiguration =
            MediaItem.SubtitleConfiguration.Builder(Uri.parse(s.url))
                .setId(idOf(s))
                .setMimeType(mimeOf(s.url))
                .setLanguage(langKey(s.lang))
                .setLabel(s.addon)
                .build()

        private fun idOf(s: AddonSubtitle) = "addon:${s.url.hashCode()}"
    }

    private fun reconcile() {
        when (val w = wantText) {
            null -> {}
            OFF -> {}
            else -> find(C.TRACK_TYPE_TEXT, w)?.let { (g, i) -> if (!g.isTrackSelected(i)) select(g, i) }
        }
        wantAudio?.let { w -> find(C.TRACK_TYPE_AUDIO, w)?.let { (g, i) -> if (!g.isTrackSelected(i)) select(g, i) } }
    }

    private fun select(g: Tracks.Group, i: Int) {
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .setTrackTypeDisabled(g.type, false)
            .setOverrideForType(TrackSelectionOverride(g.mediaTrackGroup, i))
            .build()
    }

    private fun find(type: Int, id: String): Pair<Tracks.Group, Int>? {
        for (g in tracks.groups) {
            if (g.type != type) continue
            for (i in 0 until g.length) {
                val fid = g.getTrackFormat(i).id ?: continue
                if (fid == id || fid.endsWith(id)) return g to i
            }
        }
        return null
    }

}

/** [tracks] without those whose name holds one of the [blocked] words, or all of them when every one does (TrackRules.swift). */
fun <T> allowed(tracks: List<T>, blocked: List<String>, name: (T) -> String?): List<T> =
    tracks.filter { t -> val n = name(t)?.lowercase().orEmpty(); blocked.none { it in n } }.ifEmpty { tracks }

/** Most addons serve SubRip without a file name to go by, OpenSubtitles' among them. */
private fun mimeOf(url: String): String {
    val path = url.substringBefore('?').lowercase()
    return when {
        path.endsWith(".vtt") -> MimeTypes.TEXT_VTT
        path.endsWith(".ass") || path.endsWith(".ssa") -> MimeTypes.TEXT_SSA
        path.endsWith(".ttml") || path.endsWith(".dfxp") -> MimeTypes.APPLICATION_TTML
        else -> MimeTypes.APPLICATION_SUBRIP
    }
}

fun codecName(mime: String?): String? = when (mime) {
    MimeTypes.AUDIO_AAC -> "AAC"
    MimeTypes.AUDIO_AC3 -> "Dolby Digital"
    MimeTypes.AUDIO_E_AC3, MimeTypes.AUDIO_E_AC3_JOC -> "Dolby Digital Plus"
    MimeTypes.AUDIO_AC4 -> "AC-4"
    MimeTypes.AUDIO_DTS, MimeTypes.AUDIO_DTS_HD, MimeTypes.AUDIO_DTS_EXPRESS -> "DTS"
    MimeTypes.AUDIO_TRUEHD -> "TrueHD"
    MimeTypes.AUDIO_OPUS -> "Opus"
    MimeTypes.AUDIO_VORBIS -> "Vorbis"
    MimeTypes.AUDIO_FLAC -> "FLAC"
    MimeTypes.AUDIO_MPEG -> "MP3"
    else -> null
}

fun channelsName(n: Int): String? = when {
    n <= 0 -> null
    n == 1 -> "Mono"
    n == 2 -> "Stereo"
    n == 6 -> "5.1"
    n == 8 -> "7.1"
    else -> "$n channels"
}
