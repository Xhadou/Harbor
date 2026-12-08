package app.harbor.tv

import android.net.Uri
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.horizontalScroll
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import java.util.Locale

/*
 * Subtitles, audio and the source, chosen while the film plays: the Mac's player menus
 * (subtitle-menu.tsx, audio-menu.tsx, stream-switcher.tsx) gathered into one panel that slides
 * in from the right, as the title page's sources do. Subtitles keep the Mac's shape: the
 * languages down the side, that language's subtitles beside them.
 */

internal enum class PanelTab(val label: String) { Subtitles("Subtitles"), Timing("Timing"), Audio("Audio"), Source("Source"), Options("Options") }

/** One row of the Options tab: OK steps it to its next value, and the panel stays open. */
internal class OptionLine(val key: String, val title: String, val value: String, val detail: String, val enabled: Boolean = true, val onNext: () -> Unit)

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
internal class TrackPicker(
    private val player: ExoPlayer,
    private val prefs: TrackPrefs,
    private val videoId: String,
    val plan: TrackPlan,
    private val addonsFirst: Boolean,
    private val remember: ((ShowTracks) -> ShowTracks) -> Unit,
) {
    var tracks by mutableStateOf(player.currentTracks)
        private set
    private val added = mutableListOf<AddonSubtitle>()
    /** A track's format id, or [OFF] for no subtitles. Null: as ExoPlayer chose. */
    private var wantText: String? = null
    private var wantAudio: String? = null

    fun onTracks(t: Tracks) { tracks = t; reconcile() }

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
            plan.audio.firstNotNullOfOrNull { lang -> firstOf(C.TRACK_TYPE_AUDIO) { langKey(it.language) == lang } }?.let { (g, i) -> take(g, i) }
        }
        if (textCarried) return
        if (plan.textOff) { textCarried = true; textNone(); return }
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

    private fun firstOf(type: Int, match: (androidx.media3.common.Format) -> Boolean): Pair<Tracks.Group, Int>? {
        for (g in tracks.groups) {
            if (g.type != type) continue
            for (i in 0 until g.length) if (g.isTrackSupported(i) && match(g.getTrackFormat(i))) return g to i
        }
        return null
    }

    /** The track an addon's subtitle became, once the player has loaded it. */
    fun trackOf(s: AddonSubtitle): Pair<Tracks.Group, Int>? = find(C.TRACK_TYPE_TEXT, idOf(s))

    /** Whether a text track is one of the addon subtitles put in, not one inside the file. */
    fun isAdded(id: String?): Boolean = id != null && added.any { id.endsWith(idOf(it)) }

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

/** ISO 639-2 bibliographic codes that Java only knows by their terminology twins. */
private val Bibliographic = mapOf(
    "fre" to "fra", "ger" to "deu", "chi" to "zho", "dut" to "nld", "gre" to "ell", "per" to "fas", "rum" to "ron",
    "cze" to "ces", "slo" to "slk", "alb" to "sqi", "arm" to "hye", "baq" to "eus", "bur" to "mya", "geo" to "kat",
    "ice" to "isl", "mac" to "mkd", "mao" to "mri", "may" to "msa", "wel" to "cym", "tib" to "bod",
)

private val ThreeToTwo: Map<String, String> by lazy {
    Locale.getISOLanguages().mapNotNull { l -> runCatching { Locale(l).isO3Language to l }.getOrNull() }.toMap()
}

/** One key per language, whatever the source wrote: "eng", "en", "en-US" and "English" agree. */
internal fun langKey(code: String?): String {
    val c = code?.trim()?.lowercase()?.replace('_', '-').orEmpty()
    if (c.isEmpty() || c == "und" || c == "unknown") return "und"
    if (c == "pob" || c == "pt-br" || c == "ptbr" || c.contains("brazil")) return "pt-BR"
    if (c == "zht" || c == "zh-tw" || c == "zh-hant" || c == "chinese (traditional)") return "zh-TW"
    val base = c.substringBefore('-')
    if (base.length == 2) return base
    if (base.length == 3) return ThreeToTwo[Bibliographic[base] ?: base] ?: base
    // A name ("English"): find the language it names.
    return Locale.getISOLanguages().firstOrNull { Locale(it).getDisplayLanguage(Locale.ENGLISH).equals(c, true) } ?: c
}

internal fun langName(key: String): String = when (key) {
    "und" -> "Unknown language"
    "pt-BR" -> "Portuguese (Brazil)"
    "zh-TW" -> "Chinese (Traditional)"
    else -> Locale.forLanguageTag(key).getDisplayLanguage(Locale.getDefault())
        .takeIf { it.isNotBlank() && !it.equals(key, true) }?.replaceFirstChar { it.uppercase() } ?: key.uppercase()
}

/** The languages that come first: the TV's own, then English. */
internal fun preferredLangs(): List<String> = listOf(langKey(Locale.getDefault().language), "en").distinct()

private fun codecName(mime: String?): String? = when (mime) {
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

private fun channelsName(n: Int): String? = when {
    n <= 0 -> null
    n == 1 -> "Mono"
    n == 2 -> "Stereo"
    n == 6 -> "5.1"
    n == 8 -> "7.1"
    else -> "$n channels"
}

/** One line of a list: what it is, a dimmer line under it, a tick when it is the one in use. */
private class Choice(
    val key: String,
    val title: String,
    val detail: String = "",
    val selected: Boolean = false,
    val enabled: Boolean = true,
    /** A small figure at the end: how many subtitles a language has. */
    val count: Int? = null,
    /** The language holds the subtitle in use. */
    val holds: Boolean = false,
    val onPick: () -> Unit,
)

/** How much of the screen's width the panel takes; subtitles keep to the rest while it is open. */
internal const val PANEL_WIDTH = 0.53f

/** How long after the player opens the panel is built, off screen: the video is under way by then. */
private const val PANEL_BUILD_MS = 4_000L

/**
 * Whether the panel is open. While it is closed its lists follow the rows in use, so it opens on
 * them as a new panel would, with nothing to build on the press. Read in effects only.
 */
private val LocalPanelOpen = androidx.compose.runtime.staticCompositionLocalOf<androidx.compose.runtime.State<Boolean>> { androidx.compose.runtime.mutableStateOf(false) }

/** Long enough for the panel to have slid away before what it shows changes under it. */
private const val PANEL_SETTLE_MS = 600L

/**
 * The panel. Focus stays in it while it is open; Back (the player's) closes it, and focus goes
 * back to the button that opened it. A choice takes effect and closes the panel, as on the Mac.
 */
@OptIn(ExperimentalTvMaterial3Api::class, ExperimentalComposeUiApi::class)
@androidx.annotation.OptIn(UnstableApi::class)
@Composable
internal fun PlayerPanel(
    visible: Boolean,
    picker: TrackPicker,
    addonSubs: List<AddonSubtitle>?,
    delay: SubtitleDelay,
    streams: List<Stream>?,
    playing: Screen.Play,
    onSource: (Stream) -> Unit,
    onClose: () -> Unit,
    options: List<OptionLine> = emptyList(),
) {
    val fx = LocalFx.current
    val open = rememberUpdatedState(visible)
    var tab by remember { mutableStateOf(PanelTab.Subtitles) }
    val tabFocus = remember { PanelTab.entries.associateWith { FocusRequester() } }
    val home = remember { FocusRequester() }
    // Built a while after the video starts and then kept, closed or open: building it on the
    // press cost the Lite TV 150–400 ms frames as the slide began. Opening is now only the slide.
    var built by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { delay(PANEL_BUILD_MS); built = true }
    LaunchedEffect(visible) {
        if (!visible) return@LaunchedEffect
        built = true
        // The list's rows are laid out a frame or two after: try until one takes focus.
        repeat(20) { if (runCatching { home.requestFocus() }.isSuccess) return@LaunchedEffect; delay(16) }
        runCatching { tabFocus.getValue(tab).requestFocus() }
    }
    val shown by animateFloatAsState(
        if (visible) 1f else 0f, tween(if (visible) fx.fadeInMs + 120 else fx.fadeOutMs + 120), label = "panel",
    )
    if (!built) return
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.CenterEnd) {
        androidx.compose.runtime.CompositionLocalProvider(LocalPanelOpen provides open) {
            // A sheet resting off the picture's edge, as the title page's sources do, not a wall.
            Column(
                Modifier.fillMaxHeight().fillMaxWidth(PANEL_WIDTH).padding(top = 18.dp, end = 18.dp, bottom = 18.dp)
                    .graphicsLayer { translationX = (1f - shown) * (size.width + 18.dp.toPx()) }
                    // Closed, it is kept but not drawn.
                    .drawWithContent { if (shown > 0f) drawContent() }
                    .focusShadow { shown }
                    // Opaque: the chrome's words would read through anything less.
                    .background(Color(0xFF15171A), RoundedCornerShape(24.dp))
                    // Held only while open: on its way out, focus goes back to the button that opened it;
                    // closed, nothing moves into it. Before the group, so it is the group's own.
                    .focusProperties {
                        enter = { if (open.value) FocusRequester.Default else FocusRequester.Cancel }
                        exit = { if (open.value) FocusRequester.Cancel else FocusRequester.Default }
                    }
                    .focusGroup()
                    .padding(start = 20.dp, end = 20.dp, top = 16.dp, bottom = 14.dp),
            ) {
                // All five fit; with larger type they scroll to the one in focus. The room inside
                // is for the focused tab's lift and shadow, which the scroll would cut.
                Row(
                    Modifier.fadeEdges(start = 8.dp, end = 8.dp).horizontalScroll(androidx.compose.foundation.rememberScrollState()).padding(horizontal = 8.dp, vertical = 12.dp),
                    horizontalArrangement = Arrangement.spacedBy(2.dp),
                ) {
                    PanelTab.entries.forEach { t ->
                        // A tab is chosen by moving onto it, as TV tabs are: no press needed.
                        TabChip(t.label, selected = t == tab, Modifier.focusRequester(tabFocus.getValue(t))) { tab = t }
                    }
                }
                Spacer(Modifier.height(6.dp))
                FadeThrough(tab, Modifier.fillMaxSize()) { t ->
                    when (t) {
                        PanelTab.Subtitles -> SubtitlesBody(picker, addonSubs, home, tabFocus.getValue(t), onClose)
                        PanelTab.Timing -> TimingBody(delay, picker.textOff, home, tabFocus.getValue(t))
                        PanelTab.Audio -> ChoiceList(audioChoices(picker, onClose), home, tabFocus.getValue(t), Modifier.fillMaxSize())
                        PanelTab.Options -> ChoiceList(
                            options.map { o -> Choice(o.key, "${o.title}  ·  ${o.value}", o.detail, enabled = o.enabled) { o.onNext() } },
                            home, tabFocus.getValue(t), Modifier.fillMaxSize(),
                        )
                        PanelTab.Source -> when {
                            streams == null -> Text("Finding sources…", style = H.body, modifier = Modifier.padding(start = 10.dp, top = 8.dp))
                            streams.isEmpty() -> Text("No other sources for this.", style = H.body, modifier = Modifier.padding(start = 10.dp, top = 8.dp))
                            else -> ChoiceList(
                                streams.mapIndexed { i, s ->
                                    Choice(
                                        "$i", s.name, if (s.playable) s.detail else "${s.detail} · torrent, not supported yet",
                                        selected = s.url == playing.url, enabled = s.playable,
                                    ) { onSource(s); onClose() }
                                },
                                home, tabFocus.getValue(t), Modifier.fillMaxSize(),
                            )
                        }
                    }
                }
            }
        }
    }
}

/**
 * Subtitles earlier or later than the picture, a quarter second a press. The panel stays open,
 * so the lines can be watched moving into place; the offset holds for this playback.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun TimingBody(delay: SubtitleDelay, textOff: Boolean, home: FocusRequester, tab: FocusRequester) {
    val step = "%.2f s".format(Locale.ROOT, SubtitleDelay.STEP_MS / 1000.0)
    Column(Modifier.fillMaxSize()) {
        Text(
            if (delay.ms == 0L) "In sync" else "%+.2f s".format(Locale.ROOT, delay.ms / 1000.0),
            style = H.label.copy(fontSize = 30.sp_(), fontWeight = FontWeight.Medium),
            modifier = Modifier.padding(start = 10.dp, top = 8.dp),
        )
        Spacer(Modifier.height(4.dp))
        Text(
            when {
                textOff -> "Subtitles are off. This applies once they're on."
                delay.ms > 0 -> "Subtitles come later than the picture."
                delay.ms < 0 -> "Subtitles come earlier than the picture."
                else -> "Subtitles as the file times them."
            },
            style = H.body, modifier = Modifier.padding(start = 10.dp),
        )
        Spacer(Modifier.height(10.dp))
        ChoiceList(
            listOf(
                Choice("later", "Later", "Subtitles $step later") { delay.nudge(SubtitleDelay.STEP_MS) },
                Choice("earlier", "Earlier", "Subtitles $step earlier") { delay.nudge(-SubtitleDelay.STEP_MS) },
                Choice("sync", "Back in sync", "As the file times them") { delay.set(0) },
            ),
            home, tab, Modifier.fillMaxSize(),
        )
    }
}

@androidx.annotation.OptIn(UnstableApi::class)
private fun audioChoices(picker: TrackPicker, onClose: () -> Unit): List<Choice> {
    val out = mutableListOf<Choice>()
    picker.tracks.groups.filter { it.type == C.TRACK_TYPE_AUDIO }.forEach { g ->
        for (i in 0 until g.length) {
            val f = g.getTrackFormat(i)
            val lang = langKey(f.language)
            val name = if (lang != "und") langName(lang) else f.label ?: "Track ${out.size + 1}"
            val detail = listOfNotNull(
                f.label?.takeIf { lang != "und" && !it.equals(name, true) },
                codecName(f.sampleMimeType),
                channelsName(f.channelCount),
                "can't play on this TV".takeIf { !g.isTrackSupported(i) },
            ).joinToString(" · ")
            out += Choice("${out.size}", name, detail, selected = g.isTrackSelected(i), enabled = g.isTrackSupported(i)) { picker.pick(g, i); onClose() }
        }
    }
    if (out.isEmpty()) out += Choice("none", "One audio track", "This source has no other.", enabled = false) {}
    return out
}

/**
 * Off and the languages down the side, the chosen language's subtitles beside them: those
 * inside the file first, then the addons'. Moving onto a language shows its subtitles; OK on
 * it moves across to them.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@androidx.annotation.OptIn(UnstableApi::class)
@Composable
private fun SubtitlesBody(picker: TrackPicker, addonSubs: List<AddonSubtitle>?, home: FocusRequester, tab: FocusRequester, onClose: () -> Unit) {
    class Sub(val lang: String, val choice: Choice)
    val subs = mutableListOf<Sub>()
    picker.tracks.groups.filter { it.type == C.TRACK_TYPE_TEXT }.forEach { g ->
        for (i in 0 until g.length) {
            val f = g.getTrackFormat(i)
            if (picker.isAdded(f.id)) continue
            val forced = f.selectionFlags and C.SELECTION_FLAG_FORCED != 0
            val sdh = f.roleFlags and C.ROLE_FLAG_DESCRIBES_MUSIC_AND_SOUND != 0
            val detail = listOfNotNull("In the file", "Forced".takeIf { forced }, "SDH".takeIf { sdh }).joinToString(" · ")
            subs += Sub(langKey(f.language), Choice("t$i${f.id}", f.label ?: "Subtitle", detail, selected = g.isTrackSelected(i), enabled = g.isTrackSupported(i)) { picker.pick(g, i); onClose() })
        }
    }
    addonSubs.orEmpty().forEachIndexed { n, s ->
        val inUse = picker.trackOf(s)?.let { (g, i) -> g.isTrackSelected(i) } == true
        val lang = langKey(s.lang)
        val nth = addonSubs.orEmpty().take(n + 1).count { langKey(it.lang) == lang }
        subs += Sub(lang, Choice("a${s.url}", "Subtitle $nth", s.addon, selected = inUse) { picker.pick(s); onClose() })
    }
    val prefs = (picker.plan.text + preferredLangs()).distinct()
    val langs = subs.map { it.lang }.distinct()
        .sortedWith(compareBy<String> { prefs.indexOf(it).let { i -> if (i < 0) prefs.size else i } }.thenBy { langName(it) })
    val inUseLang = subs.firstOrNull { it.choice.selected }?.lang
    val first = inUseLang ?: if (picker.textOff) OFF else langs.firstOrNull() ?: OFF
    var shown by remember { mutableStateOf(first) }
    val open = LocalPanelOpen.current
    val firstNow = rememberUpdatedState(first)
    LaunchedEffect(Unit) {
        androidx.compose.runtime.snapshotFlow { open.value to firstNow.value }.collectLatest { (o, f) ->
            if (!o) { delay(PANEL_SETTLE_MS); shown = f }
        }
    }
    val across = remember { FocusRequester() }
    val langChoices = listOf(Choice(OFF, "Off", selected = picker.textOff) { picker.off(); onClose() }) +
        langs.map { l ->
            val mine = subs.filter { it.lang == l }
            Choice(l, langName(l), count = mine.size, holds = mine.any { it.choice.selected }) { runCatching { across.requestFocus() } }
        }
    // Across and back by hand: the nearest row on the other side is seldom the one meant (the
    // language shown, the subtitle in use), and landing on another language would show it instead.
    Row(Modifier.fillMaxSize()) {
        ChoiceList(
            langChoices, home, tab,
            Modifier.width(214.dp).fillMaxHeight().then(if (shown != OFF) Modifier.onKeyRight(across) else Modifier),
            homeKey = shown, onFocus = { shown = it.key },
        )
        Spacer(Modifier.width(6.dp))
        FadeThrough(shown, Modifier.weight(1f).fillMaxHeight().onKeyLeft(home)) { l ->
            when {
                l == OFF && langs.isEmpty() && addonSubs == null -> Text("Looking for subtitles…", style = H.body, modifier = Modifier.padding(start = 10.dp, top = 18.dp))
                l == OFF && langs.isEmpty() -> Text("No subtitles for this, from the file or your addons.", style = H.body, modifier = Modifier.padding(start = 10.dp, top = 18.dp))
                l == OFF -> Text("Subtitles are off.", style = H.body, modifier = Modifier.padding(start = 10.dp, top = 18.dp))
                else -> ChoiceList(subs.filter { it.lang == l }.map { it.choice }, across, tab, Modifier.fillMaxSize())
            }
        }
    }
}

/** A column of choices. [home] goes to the row in use (or [homeKey]'s, or the first); Up from the first row goes to [up]. */
@Composable
private fun ChoiceList(choices: List<Choice>, home: FocusRequester, up: FocusRequester, modifier: Modifier, homeKey: String? = null, onFocus: (Choice) -> Unit = {}) {
    val at = choices.indexOfFirst { it.key == homeKey }.takeIf { it >= 0 }
        ?: choices.indexOfFirst { it.selected }.takeIf { it >= 0 } ?: 0
    val state = rememberLazyListState((at - 1).coerceAtLeast(0))
    val open = LocalPanelOpen.current
    val top = rememberUpdatedState((at - 1).coerceAtLeast(0))
    LaunchedEffect(Unit) {
        androidx.compose.runtime.snapshotFlow { open.value to top.value }.collectLatest { (o, t) ->
            if (!o) { delay(PANEL_SETTLE_MS); if (state.firstVisibleItemIndex != t) state.scrollToItem(t) }
        }
    }
    CompositionLocalScroll {
        LazyColumn(
            state = state,
            verticalArrangement = Arrangement.spacedBy(4.dp),
            // Room for the focused row's lift and shadow, which the list would cut at its edges.
            contentPadding = PaddingValues(start = 8.dp, end = 8.dp, top = 8.dp, bottom = 26.dp),
            // Only the rows take focus, never the list itself.
            modifier = modifier.focusProperties { canFocus = false },
        ) {
            items(choices.size, key = { choices[it].key }) { i ->
                val c = choices[i]
                // The tick's column only where the list has a choice to mark: options have none.
                val marks = choices.any { it.selected || it.holds }
                val mods = Modifier
                    .then(if (i == at) Modifier.focusRequester(home) else Modifier)
                    // Up from the top goes to the tab in use, not to whichever tab is nearest.
                    .then(if (i == 0) Modifier.focusProperties { this.up = up } else Modifier)
                ChoiceRow(c, marks, mods) { onFocus(c) }
            }
        }
    }
}

/** Right (or Left) goes straight to [to]'s row. */
private fun Modifier.onKeyRight(to: FocusRequester) = onKey(Key.DirectionRight, to)
private fun Modifier.onKeyLeft(to: FocusRequester) = onKey(Key.DirectionLeft, to)
private fun Modifier.onKey(key: Key, to: FocusRequester) = onPreviewKeyEvent { e ->
    if (e.key != key) return@onPreviewKeyEvent false
    // The release of the press is swallowed with it.
    e.type != KeyEventType.KeyDown || runCatching { to.requestFocus() }.isSuccess
}

@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
internal fun CompositionLocalScroll(content: @Composable () -> Unit) =
    androidx.compose.runtime.CompositionLocalProvider(androidx.compose.foundation.gestures.LocalBringIntoViewSpec provides PageScroll, content = content)

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun ChoiceRow(c: Choice, marks: Boolean, modifier: Modifier, onFocus: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val fill by androidx.compose.animation.animateColorAsState(if (focused) H.light else Color.Transparent, tween(fx.liftMs), label = "choiceFill")
    val ink = if (focused) H.onLight else H.text
    Row(
        modifier.fillMaxWidth()
            .graphicsLayer { alpha = if (c.enabled) 1f else 0.45f; compositingStrategy = CompositingStrategy.ModulateAlpha }
            .controlLift(focused, by = 0.25f)
            .background(fill, RoundedCornerShape(12.dp))
            .onFocusChanged { focused = it.isFocused; if (it.isFocused) onFocus() }
            .clickable(enabled = c.enabled, interactionSource = null, indication = null, onClick = c.onPick)
            .padding(start = if (marks) 12.dp else 16.dp, end = 14.dp, top = 10.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (marks) {
            Box(Modifier.size(22.dp), contentAlignment = Alignment.Center) {
                if (c.selected) Image(Icons.Filled.Check, "In use", Modifier.size(20.dp), colorFilter = ColorFilter.tint(if (focused) H.onLight else H.light))
                else if (c.holds) Box(Modifier.size(7.dp).background(if (focused) H.onLight else H.light, CircleShape))
            }
            Spacer(Modifier.width(10.dp))
        }
        Column(Modifier.weight(1f)) {
            Text(c.title, style = H.label.copy(color = ink, fontSize = 17.sp_(), fontWeight = if (c.selected) FontWeight.SemiBold else FontWeight.Medium), maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (c.detail.isNotBlank()) Text(c.detail, style = H.body.copy(color = if (focused) H.onLight.copy(alpha = 0.7f) else H.dim, fontSize = 14.sp_()), maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
        c.count?.let { Text("$it", style = H.label.copy(color = if (focused) H.onLight.copy(alpha = 0.7f) else H.dim, fontSize = 14.sp_())) }
    }
}

/** A tab, as a page's filter: chosen by moving onto it, as TV tabs are. */
@Composable
private fun TabChip(label: String, selected: Boolean, modifier: Modifier, onFocus: () -> Unit) =
    FilterChip(label, chosen = selected, modifier = modifier.onFocusChanged { if (it.isFocused) onFocus() }, pad = 15.dp, onClick = onFocus)
