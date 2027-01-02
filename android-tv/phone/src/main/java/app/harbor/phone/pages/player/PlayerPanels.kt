package app.harbor.phone.pages.player

import androidx.annotation.OptIn
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.FormatListBulleted
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.util.UnstableApi
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.streams.ParsedStream
import app.harbor.phone.look.LazyColumn
import app.harbor.phone.look.LazyRow
import app.harbor.phone.look.Text
import app.harbor.phone.pages.sources.SourceLines
import app.harbor.phone.player.FilmModel
import app.harbor.phone.player.FilmSource
import app.harbor.phone.player.Panel
import app.harbor.phone.player.clockText
import app.harbor.phone.player.delayText
import app.harbor.phone.player.speedText
import app.harbor.tv.AddonSubtitle
import app.harbor.tv.SleepTimer
import app.harbor.tv.TrackPicker
import app.harbor.tv.channelsName
import app.harbor.tv.codecName
import app.harbor.tv.langKey
import coil.compose.AsyncImage
import java.util.Locale
import kotlinx.coroutines.delay

/** The list that opens at the film's end side, one at a time. */
@Composable
internal fun BoxScope.Panels(film: FilmModel, slots: PlayerSlots, edges: Edges) {
    val slide = move<IntOffset>(FILM); val quick = move<Float>(QUICK)
    val shown = remember { mutableStateOf<Panel?>(null) }.apply { film.panel?.let { value = it } }.value
    AnimatedVisibility(
        film.panel != null && !film.inWindow && !film.closed, Modifier.align(Alignment.CenterEnd).padding(end = (edges.side - 4.dp).coerceAtLeast(14.dp), top = if (edges.upright) edges.top else 14.dp, bottom = edges.bottom),
        fadeIn(quick) + slideInHorizontally(slide) { it }, fadeOut(quick) + slideOutHorizontally(slide) { it },
    ) {
        Box(Modifier.width(380.dp).fillMaxHeight().clip(RoundedCornerShape(30.dp)).background(Color(0.09f, 0.09f, 0.1f, 0.9f)).wall(film::touch)) {
            AnimatedContent(shown, transitionSpec = { fadeIn(quick) togetherWith fadeOut(quick) }, label = "panel") { p ->
                when (p) {
                    Panel.Subtitles -> {
                        val desk = film.desk
                        if (slots.subtitles != null) slots.subtitles.invoke(film)
                        else if (desk != null) SubtitlePanel(desk, film.subtitles, film.host.kid, film::closePanels)
                        else Listing(film, tr("Subtitles")) { Subtitles(film) }
                    }
                    Panel.Audio -> Listing(film, tr("Audio")) { Audio(film) }
                    Panel.Episodes -> Episodes(film)
                    Panel.Sources -> if (slots.sources != null) Column { Head(film, tr("Switch stream"), if (film.host.kid) null else Panel.More); slots.sources.invoke(film) } else Sources(film)
                    Panel.More -> Listing(film, tr("More")) { More(film) }
                    Panel.Speed -> Listing(film, tr("Playback speed"), Panel.More) { film.settings.speeds.forEach { s -> Line(if (s == 1f) tr("Normal") else speedText(s), on = film.speed == s) { film.pickSpeed(s) } } }
                    Panel.Sleep -> Listing(film, tr("Sleep timer"), Panel.More) { Sleep(film) }
                    Panel.Chapters -> Listing(film, tr("Chapters"), Panel.More) {
                        film.chapters.forEachIndexed { i, c ->
                            val now = film.position >= c.startMs && film.position < (film.chapters.getOrNull(i + 1)?.startMs ?: Long.MAX_VALUE)
                            Line(c.title.ifBlank { tr("Chapter {n}", "n" to i + 1) }, clockText(c.startMs), on = now) { film.settle(c.startMs) }
                        }
                    }
                    null -> {}
                }
            }
        }
    }
}

@Composable
private fun Head(film: FilmModel, title: String, back: Panel? = null) = Row(Modifier.fillMaxWidth().padding(start = if (back == null) 22.dp else 6.dp, end = 6.dp, top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
    if (back != null) Tool(Icons.AutoMirrored.Rounded.ArrowBack, tr("Back"), drawn = 22.dp) { film.open(back) }
    Text(title, Modifier.weight(1f), style = words(20, FontWeight.Bold), maxLines = 1, overflow = TextOverflow.Ellipsis)
    Tool(Icons.Rounded.Close, tr("Close"), drawn = 22.dp) { film.closePanels() }
}

@Composable
private fun Listing(film: FilmModel, title: String, back: Panel? = null, content: @Composable ColumnScope.() -> Unit) = Column(Modifier.fillMaxSize()) {
    Head(film, title, back)
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(start = 10.dp, end = 10.dp, bottom = 16.dp), content = content)
}

/** One thing to choose; the one in use has a tick before it. */
@Composable
private fun Line(text: String, detail: String? = null, on: Boolean = false, icon: ImageVector? = null, more: Boolean = false, enabled: Boolean = true, go: () -> Unit) = Row(
    Modifier.fillMaxWidth().alpha(if (enabled) 1f else 0.45f).pressed(enabled = enabled, to = 0.98f, go = go).semantics { selected = on }.heightIn(min = 48.dp).padding(horizontal = 12.dp, vertical = 7.dp),
    Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
) {
    Box(Modifier.size(20.dp), Alignment.Center) { if (on) Icon(Icons.Rounded.Check, null, Modifier.size(20.dp), Color.White) else if (icon != null) Icon(icon, null, Modifier.size(20.dp), Color.White) }
    Column(Modifier.weight(1f)) {
        Text(text, style = words(16, if (on) FontWeight.SemiBold else FontWeight.Normal), maxLines = 3, overflow = TextOverflow.Ellipsis)
        if (!detail.isNullOrBlank()) Text(detail, style = words(13), color = Muted, maxLines = 3, overflow = TextOverflow.Ellipsis)
    }
    if (more) Icon(Icons.Rounded.ChevronRight, null, Modifier.size(20.dp), Muted)
}

@Composable
private fun Heading(text: String) = Text(text, Modifier.padding(start = 12.dp, top = 16.dp, bottom = 4.dp), style = words(13, FontWeight.SemiBold), color = Muted)

@Composable
private fun Note(text: String) = Text(text, Modifier.padding(horizontal = 12.dp, vertical = 14.dp), style = words(15), color = Muted)

/** Moved in tenths of a second against the picture. */
@Composable
private fun ShiftLine(ms: Long, set: (Long) -> Unit) {
    Heading(tr("Sync Offset"))
    Row(Modifier.fillMaxWidth().padding(horizontal = 6.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) {
        Tool(Icons.Rounded.Remove, "−0.1 s") { set(ms - 100) }
        Text(delayText(ms), style = words(17, FontWeight.SemiBold).copy(fontFeatureSettings = "tnum"))
        Tool(Icons.Rounded.Add, "+0.1 s") { set(ms + 100) }
    }
    if (ms != 0L) Line(tr("Reset to 0")) { set(0) }
}

private fun language(code: String?): String? {
    val c = code?.takeIf { it.isNotBlank() && it != "und" } ?: return null
    val ours = Locale.forLanguageTag(Words.shown.value.language)
    val said = Locale.forLanguageTag(langKey(c)).getDisplayLanguage(ours)
    return (if (said.isBlank()) c else said).replaceFirstChar { it.titlecase(ours) }
}

private fun nameOf(f: Format, n: Int): String {
    val lang = language(f.language)
    val label = f.label?.takeIf { it.isNotBlank() && !it.equals(lang, true) }
    return listOfNotNull(lang, label).joinToString(" · ").ifEmpty { tr("Track {n}", "n" to n) }
}

@OptIn(UnstableApi::class)
@Composable
private fun Subtitles(film: FilmModel) {
    val picker = film.picker ?: return Note(tr("Connecting"))
    Line(tr("Off"), on = picker.textOff) { picker.off() }
    var n = 0
    for (g in picker.tracks.groups) if (g.type == C.TRACK_TYPE_TEXT) for (i in 0 until g.length) {
        val f = g.getTrackFormat(i)
        if (picker.isAdded(f.id)) continue
        n++
        if (!g.isTrackSupported(i)) continue
        val forced = if (f.selectionFlags and C.SELECTION_FLAG_FORCED != 0) tr("Forced") else null
        Line(nameOf(f, n), forced, on = g.isTrackSelected(i)) { picker.pick(g, i) }
    }
    val found = film.addonSubtitles
    if (found == null) Row(Modifier.padding(12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Turning(20.dp); Text(tr("Looking for subtitles…"), style = words(15), color = Muted) }
    else {
        val wanted = remember(picker) { picker.plan.text.toSet() }
        val byLanguage = remember(found) { found.groupBy { langKey(it.lang) } }
        val (first, others) = byLanguage.entries.partition { it.key in wanted }
        first.forEach { (lang, all) -> OfLanguage(film, picker, lang, all) }
        if (others.isNotEmpty()) {
            var open by remember { mutableStateOf(first.isEmpty()) }
            if (!open) Line(tr("All languages"), others.size.toString(), icon = Icons.Rounded.Public, more = true) { open = true }
            else others.sortedBy { language(it.key) ?: "~" }.forEach { (lang, all) -> OfLanguage(film, picker, lang, all) }
        }
        if (n == 0 && found.isEmpty()) Note(tr("No subtitles"))
    }
    if (!picker.textOff) ShiftLine(film.subtitleShift, film::shiftSubtitles)
}

@OptIn(UnstableApi::class)
@Composable
private fun OfLanguage(film: FilmModel, picker: TrackPicker, lang: String, all: List<AddonSubtitle>) {
    var most by remember { mutableIntStateOf(6) }
    val name = language(lang) ?: lang
    Heading(name)
    all.take(most).forEachIndexed { i, s ->
        val on = picker.trackOf(s)?.let { (g, at) -> g.isTrackSelected(at) } == true
        Line("$name ${i + 1}", s.addon, on = on) { film.use(s) }
    }
    if (all.size > most) Line(tr("Load more")) { most += 6 }
}

@OptIn(UnstableApi::class)
@Composable
private fun Audio(film: FilmModel) {
    val picker = film.picker ?: return Note(tr("Connecting"))
    var n = 0
    for (g in picker.tracks.groups) if (g.type == C.TRACK_TYPE_AUDIO) for (i in 0 until g.length) {
        val f = g.getTrackFormat(i)
        n++
        val what = listOfNotNull(codecName(f.sampleMimeType), channelsName(f.channelCount)).joinToString(" · ")
        Line(nameOf(f, n), what, on = g.isTrackSelected(i), enabled = g.isTrackSupported(i)) { picker.pick(g, i) }
    }
    if (n == 1) Note(tr("This file has one audio track."))
    ShiftLine(film.soundShift, film::shiftSound)
}

@Composable
private fun More(film: FilmModel) {
    if (film.request.hasOthers) Line(tr("Switch stream"), film.request.source.detail.ifBlank { film.request.source.addon }, icon = Icons.Rounded.SwapHoriz, more = true) { film.open(Panel.Sources) }
    Line(tr("Playback speed"), if (film.speed == 1f) tr("Normal") else speedText(film.speed), icon = Icons.Rounded.Speed, more = true) { film.open(Panel.Speed) }
    Line(tr("Sleep timer"), sleepSays(film), icon = Icons.Rounded.Bedtime, more = true) { film.open(Panel.Sleep) }
    if (film.chapters.size > 1) Line(tr("Chapters"), film.chapters.lastOrNull { it.startMs <= film.position }?.title, icon = Icons.AutoMirrored.Rounded.FormatListBulleted, more = true) { film.open(Panel.Chapters) }
}

@Composable
private fun sleepSays(film: FilmModel): String = when (val m = film.sleep.mode) {
    is SleepTimer.Minutes -> {
        var left by remember { mutableLongStateOf(m.endsAt - System.currentTimeMillis()) }
        LaunchedEffect(m) { while (true) { left = m.endsAt - System.currentTimeMillis(); delay(1_000) } }
        tr("Pausing in {time}", "time" to clockText(left))
    }
    is SleepTimer.Episodes -> if (m.left > 1) tr("Pausing after {n} more", "n" to m.left - 1) else tr("Pausing when this one ends")
    else -> tr("Off")
}

@Composable
private fun Sleep(film: FilmModel) {
    val mode = film.sleep.mode
    if (mode != SleepTimer.Off) Note(sleepSays(film))
    Line(tr("Off"), on = mode == SleepTimer.Off) { film.sleep.mode = SleepTimer.Off }
    film.settings.sleepMinutes.forEach { m ->
        Line(minutesSaid(m), on = (mode as? SleepTimer.Minutes)?.minutes == m) { film.sleep.mode = SleepTimer.Minutes(m, System.currentTimeMillis() + m * 60_000L) }
    }
    val left = (mode as? SleepTimer.Episodes)?.left
    Line(if (film.request.isMovie) tr("End of film") else tr("End of episode"), on = left == 1) { film.sleep.mode = SleepTimer.Episodes(1) }
    if (film.next != null) Line(tr("End of next episode"), on = left == 2) { film.sleep.mode = SleepTimer.Episodes(2) }
}

private fun minutesSaid(m: Int) = when { m == 60 -> tr("1 hour"); m % 60 == 0 -> tr("{n} hours", "n" to m / 60); else -> tr("{n} min", "n" to m) }

@Composable
private fun Episodes(film: FilmModel) = Column(Modifier.fillMaxSize()) {
    Head(film, tr("Episodes"))
    val all = film.request.episodes
    val seasons = remember(film.request.title) { all.map { it.season }.distinct() }
    var season by remember(film.request.videoId) { mutableIntStateOf(film.request.episode?.season ?: seasons.firstOrNull() ?: 1) }
    if (seasons.size > 1) LazyRow(
        Modifier.fillMaxWidth().padding(bottom = 6.dp), rememberLazyListState(seasons.indexOf(season).coerceAtLeast(0)),
        PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        items(seasons.size) { i ->
            val s = seasons[i]
            Box(Modifier.pressed { season = s }.heightIn(min = 48.dp), Alignment.Center) {
                Text(tr("Season {n}", "n" to s), Modifier.clip(Pill).background(if (s == season) Color.White else Color.White.copy(alpha = 0.12f)).padding(horizontal = 14.dp, vertical = 8.dp), style = words(14, FontWeight.SemiBold), color = if (s == season) Color.Black else Color.White)
            }
        }
    }
    val list = all.filter { it.season == season }
    val seen = remember(film.request.videoId) { film.host.watched(film.request) }
    val place = remember(season) { LazyListState(list.indexOfFirst { it.id == film.request.videoId }.coerceAtLeast(0)) }
    LazyColumn(Modifier.fillMaxSize(), place, PaddingValues(start = 12.dp, end = 12.dp, bottom = 16.dp)) {
        itemsIndexed(list, key = { _, v -> v.id }) { _, v ->
            val now = v.id == film.request.videoId
            Row(Modifier.fillMaxWidth().pressed(to = 0.98f) { film.play(v) }.semantics { selected = now }.padding(8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Box(Modifier.size(122.dp, 69.dp).clip(RoundedCornerShape(10.dp)).background(Color(0.16f, 0.16f, 0.16f)), Alignment.Center) {
                    AsyncImage(v.thumbnail ?: film.request.title.background, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                    if (film.starting == v.id) { Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.5f))); Turning() }
                }
                Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                    Text(v.label, style = words(15, FontWeight.SemiBold), maxLines = 2, overflow = TextOverflow.Ellipsis)
                    val mark = if (now) tr("Now Playing") else if (v.key in seen) tr("Watched") else null
                    Text(listOfNotNull(tr("Episode {n}", "n" to v.episode), mark).joinToString(" · "), style = words(13), color = Muted)
                }
            }
        }
    }
}

/** The other sources, best first; the page's own list takes this place where it is given ([PlayerSlots.sources]). */
@Composable
private fun Sources(film: FilmModel) {
    val list by produceState<List<FilmSource>?>(null, film.request.videoId) { film.host.sources(film.request).collect { value = it }; if (value == null) value = emptyList() }
    Listing(film, tr("Switch stream"), if (film.host.kid) null else Panel.More) {
        val all = list
        when {
            all == null -> Row(Modifier.padding(12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Turning(20.dp); Text(tr("Searching sources…"), style = words(15), color = Muted) }
            all.isEmpty() -> Note(tr("No sources found"))
            else -> all.forEach { s ->
                val on = s.key == film.request.source.key
                val source = s.raw as? ParsedStream
                if (source == null) Line(s.title.ifBlank { s.addon ?: s.key }, s.detail, on = on) { film.swap(s) }
                else SourceLines(
                    source, Modifier.fillMaxWidth().pressed(to = 0.98f) { if (!on) film.swap(s) }.semantics(mergeDescendants = true) { selected = on }
                        .background(Color.White.copy(alpha = if (on) 0.13f else 0f), RoundedCornerShape(14.dp)).padding(horizontal = 12.dp, vertical = 11.dp),
                    note = if (on) tr("Now Playing") else null,
                )
            }
        }
    }
}
