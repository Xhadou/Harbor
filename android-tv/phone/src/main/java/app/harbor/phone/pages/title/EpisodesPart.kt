package app.harbor.phone.pages.title

import app.harbor.phone.look.bold
import app.harbor.phone.look.semibold
import android.os.Build
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.titles.EpisodeItem
import app.harbor.core.titles.EpisodeText
import app.harbor.core.titles.EpisodesModel
import app.harbor.core.titles.ReleaseDates
import app.harbor.core.titles.ReviewsModel
import app.harbor.core.titles.TitleModel
import app.harbor.core.titles.TitleState
import app.harbor.core.titles.releasedEpisodes
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Page
import app.harbor.phone.base.Way
import app.harbor.phone.look.Art
import app.harbor.phone.look.CardSize
import app.harbor.phone.look.Detents
import app.harbor.phone.look.HarborSheet
import app.harbor.phone.look.LocalPageWidth
import app.harbor.phone.look.MenuButton
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.SheetHead
import app.harbor.phone.look.ShelfWaiting
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.Working
import app.harbor.phone.look.backdrop
import app.harbor.phone.look.press
import app.harbor.tv.Video
import app.harbor.tv.landingIn

/** How much of this episode was watched, where it was begun. */
internal fun part(state: TitleState, v: Video): Double? {
    val s = state.place?.state ?: return null
    if (s.video_id != v.id || s.duration <= 0 || v.key in state.watched) return null
    return (s.timeOffset.toDouble() / s.duration).coerceIn(0.0, 1.0)
}

private fun seasonName(season: Int, names: Map<Int, String>) =
    names[season] ?: if (season == 0) tr("Specials") else tr("Season {n}", "n" to season)

/** A show's season as a row of cards, with the season, the search and the marks over it. */
@Composable
internal fun EpisodesPart(title: TitleModel, state: TitleState) {
    val desk = LocalTitles.current
    val way = LocalWay.current
    val scope = rememberCoroutineScope()
    val list = remember(title) { desk.episodes(scope, title) } ?: return
    val own = list.state.collectAsState().value
    var searching by remember { mutableStateOf(false) }
    var reviews by remember { mutableStateOf<Pair<ReviewsModel, String>?>(null) }
    LaunchedEffect(list, state.season, state.arrived) { if (!desk.kid && state.arrived) list.need(state.season) }

    if (state.seasons.isEmpty()) {
        if (state.arrived) Nothing("rectangle.stack", tr("No episodes found."), action = tr("Try again")) { title.start() }
        else ShelfWaiting(null, width = CardSize.wide(LocalPageWidth.current), height = CardSize.wide(LocalPageWidth.current) * 9f / 16f)
        return
    }
    val items = list.items()
    val open: (Video) -> Unit = { v -> press(way, desk, state, v) }
    val deeds: (Video) -> List<MenuItem> = { v ->
        deeds(state, list, desk, way, v) { model -> searching = false; reviews = model to "${EpisodeWords.number(v)} · ${v.label}" }
    }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(Modifier.fillMaxWidth().padding(start = Theme.inset, end = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            SeasonMenu(state, title, list, own.names)
            Spacer(Modifier.weight(1f))
            if (own.saving) Working()
            Box(Modifier.press(label = tr("Search episodes")) { searching = true }.size(48.dp), Alignment.Center) { Symbol("magnifyingglass", size = 22.dp, label = tr("Search episodes")) }
        }
        NextAiring(state)
        if (own.unsaved) Text(tr("Couldn't save the change. Try again."), Modifier.padding(horizontal = Theme.inset), Theme.danger, style = Type.footnote)
        if (items.isEmpty()) Text(tr("No episodes found for this season."), Modifier.padding(horizontal = Theme.inset), Theme.inkMuted, style = Type.subheadline)
        Strip(state, items, open, deeds)
    }

    HarborSheet(searching, { searching = false; list.search("") }, Detents.Large) {
        SheetHead(seasonName(state.season, own.names), { searching = false; list.search("") })
        Field(own.query, tr("Search episodes"), list::search)
        val found = list.items()
        if (found.isEmpty()) Nothing("magnifyingglass", if (own.query.isBlank()) tr("No episodes found for this season.") else tr("No episodes match \"{q}\"", "q" to own.query))
        LazyColumn(Modifier.fillMaxSize()) {
            items(found, { it.video.id }) { e ->
                val facts = facts(state, e, next(found, state) == e.video.id, desk)
                Row(
                    Modifier.fillMaxWidth().press { searching = false; list.search(""); open(e.video) }.padding(horizontal = Theme.inset, vertical = 7.dp),
                    Arrangement.spacedBy(14.dp), Alignment.CenterVertically,
                ) {
                    Still(facts, 128.dp)
                    Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
                        Text(facts.name, style = Type.subheadline.semibold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        Text(facts.line, color = Theme.inkMuted, style = Type.footnote, maxLines = 2)
                    }
                    More { deeds(e.video) }
                }
            }
        }
    }
    ReviewsSheet(reviews, { reviews = null })
}

/** One that isn't out has nothing to play: its own page says when it comes. */
private fun press(way: Way, desk: TitleDesk, state: TitleState, v: Video) {
    val ahead = (ReleaseDates.days(v.released, desk.today()) ?: 0) > 0
    if (ahead && !desk.kid) way.open(Page.Episode(state.meta, v, state.meta), null) else way.play(state, desk, v)
}

private fun deeds(state: TitleState, list: EpisodesModel, desk: TitleDesk, way: Way, v: Video, show: (ReviewsModel) -> Unit): List<MenuItem> = buildList {
    add(MenuItem.Deed(tr("Sources"), "list.bullet") { way.play(state, desk, v, list = true) })
    if (desk.kid) return@buildList
    add(MenuItem.Deed(tr("Episode details"), "info.circle") { way.open(Page.Episode(state.meta, v, state.meta), null) })
    val imdb = state.meta.imdb_id ?: state.meta.id
    if (imdb.startsWith("tt")) add(MenuItem.Deed(tr("Episode reviews"), "text.bubble") {
        desk.reviews(list.pageScope, state.meta, v)?.let(show)
    })
    addAll(desk.downloads(state.meta, v))
    add(MenuItem.Line)
    if (v.key in state.watched) add(MenuItem.Deed(tr("Mark episode as unwatched"), "eye.slash") { list.mark(v, false) })
    else {
        add(MenuItem.Deed(tr("Mark episode as watched"), "eye") { list.mark(v, true) })
        val before = releasedEpisodes(state.meta.videos, System.currentTimeMillis()).count { it.season < v.season || it.season == v.season && it.episode <= v.episode }
        if (v.season > 0 && before > 1) add(MenuItem.Deed(tr("Mark {count} episodes up to here", "count" to before), "checklist") { list.markUpTo(v) })
        // One only begun starts from the beginning again.
        if (part(state, v) != null) add(MenuItem.Deed(tr("Mark episode as unwatched"), "eye.slash") { list.mark(v, false) })
    }
}

@Composable
private fun SeasonMenu(state: TitleState, title: TitleModel, list: EpisodesModel, names: Map<Int, String>) {
    val desk = LocalTitles.current
    val items = {
        buildList {
            state.seasons.forEach { n -> add(MenuItem.Deed(seasonName(n, names), on = n == state.season) { title.pick(n) }) }
            val out = releasedEpisodes(state.meta.videos, System.currentTimeMillis()).filter { it.season == state.season }
            if (!desk.kid && out.isNotEmpty()) {
                val seen = out.all { "${it.season}:${it.episode}" in state.watched }
                add(MenuItem.Line)
                add(MenuItem.Deed(if (seen) tr("Mark season as unwatched") else tr("Mark season as watched"), if (seen) "eye.slash" else "eye") { list.markSeason(!seen) })
            }
        }
    }
    MenuButton(items, seasonName(state.season, names), Modifier.heightIn(min = 48.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(seasonName(state.season, names), style = Type.title3.bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Symbol("chevron.up.chevron.down", size = 16.dp, tint = Theme.inkMuted)
        }
    }
}

private fun next(items: List<EpisodeItem>, state: TitleState) = items.firstOrNull { it.video.key !in state.watched }?.video?.id

@Composable
private fun Strip(state: TitleState, items: List<EpisodeItem>, open: (Video) -> Unit, deeds: (Video) -> List<MenuItem>) {
    val desk = LocalTitles.current
    val width = CardSize.wide(LocalPageWidth.current)
    val at = remember(state.season, state.arrived) {
        landingIn(items.map { it.video }, state.opening?.episode, state.watched, System.currentTimeMillis()).coerceAtLeast(0)
    }
    val scroll = remember(state.season, state.arrived) { androidx.compose.foundation.lazy.LazyListState(at) }
    val next = next(items, state)
    LazyRow(state = scroll, contentPadding = PaddingValues(horizontal = Theme.inset), horizontalArrangement = Arrangement.spacedBy(Theme.gap)) {
        items(items, { it.video.id }) { e ->
            val facts = facts(state, e, e.video.id == next, desk)
            Column(Modifier.width(width), Arrangement.spacedBy(8.dp)) {
                Box(Modifier.press { open(e.video) }) { Still(facts, width) }
                Row {
                    Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
                        Text(facts.name, style = Type.subheadline.semibold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(facts.line, color = Theme.inkMuted, style = Type.footnote, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    More { deeds(e.video) }
                }
                Text(facts.story.orEmpty(), color = Theme.inkMuted, style = Type.footnote, minLines = 3, maxLines = 3, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

@Composable
private fun More(items: () -> List<MenuItem>) = MenuButton(items, tr("More actions"), Modifier.size(48.dp)) { Symbol("ellipsis", size = 20.dp, tint = Theme.inkMuted) }

internal data class EpisodeFacts(val still: String?, val name: String, val line: String, val story: String?, val part: Double?, val veiled: Boolean)

private fun facts(state: TitleState, e: EpisodeItem, next: Boolean, desk: TitleDesk): EpisodeFacts {
    val v = e.video
    val seen = v.key in state.watched
    val mask = Spoiler.of(seen, next, desk::flag)
    val share = part(state, v)
    val score = e.score?.takeIf { desk.flag("showEpisodeRating") }?.let { "★ " + String.format(java.util.Locale.US, "%.1f", it) }
    val said = EpisodeWords.line(seen, EpisodeText.left(e.runtime, share), EpisodeWords.ahead(v.released, desk.today()), e.runtime?.let { tr("{n} min", "n" to it) }, EpisodeText.date(v.released))
    return EpisodeFacts(
        still = v.thumbnail ?: e.note?.still ?: state.meta.backdrop,
        name = if (mask.title) tr("Episode {n}", "n" to v.episode) else EpisodeWords.named(v),
        line = TitleLine.joined(if (e.filler) tr("Filler") else null, said, score),
        story = if (mask.words || !desk.flag("showEpisodeDescription")) null else (e.note?.overview ?: v.overview)?.takeIf { it.isNotBlank() },
        part = share, veiled = mask.still,
    )
}

@Composable
private fun Still(f: EpisodeFacts, width: Dp) {
    // Without a blur the picture that would give it away isn't loaded at all.
    val url = if (f.veiled && Build.VERSION.SDK_INT < 31) null else f.still
    Box(Modifier.size(width, width * 9f / 16f).clip(RoundedCornerShape(if (width < 200.dp) 10.dp else Theme.card)).background(Theme.elevated)) {
        if (url != null) Art(url, width, Modifier.fillMaxSize().then(if (f.veiled) Modifier.blur(22.dp) else Modifier))
        else Symbol("play.rectangle", Modifier.align(Alignment.Center), 26.dp, Theme.inkSubtle)
        f.part?.let { p ->
            Box(Modifier.align(Alignment.BottomCenter).padding(10.dp).fillMaxWidth().height(4.dp).background(Color.White.copy(alpha = 0.35f), RoundedCornerShape(2.dp))) {
                Box(Modifier.fillMaxWidth(p.toFloat().coerceAtLeast(0.02f)).height(4.dp).background(Color.White, RoundedCornerShape(2.dp)))
            }
        }
    }
}

/** A line to type into, on a sheet. */
@Composable
internal fun Field(value: String, hint: String, change: (String) -> Unit, modifier: Modifier = Modifier) {
    BasicTextField(
        value, change, modifier.fillMaxWidth().padding(horizontal = Theme.inset, vertical = 8.dp).background(Theme.surface, RoundedCornerShape(12.dp)).heightIn(min = 48.dp).padding(horizontal = 14.dp, vertical = 13.dp),
        textStyle = Type.body.copy(color = Theme.ink), cursorBrush = SolidColor(Theme.ink), singleLine = true,
        decorationBox = { inner -> Box { if (value.isEmpty()) Text(hint, color = Theme.inkMuted, style = Type.body); inner() } },
    )
}
