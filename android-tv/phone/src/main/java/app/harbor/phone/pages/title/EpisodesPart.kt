package app.harbor.phone.pages.title

import android.os.Build
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.snapping.SnapPosition
import androidx.compose.foundation.gestures.snapping.rememberSnapFlingBehavior
import androidx.compose.foundation.interaction.MutableInteractionSource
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
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.titles.EpisodeItem
import app.harbor.core.titles.EpisodeText
import app.harbor.core.titles.EpisodesModel
import app.harbor.core.titles.EpisodesState
import app.harbor.core.titles.ReleaseDates
import app.harbor.core.titles.ReviewsModel
import app.harbor.core.titles.TitleModel
import app.harbor.core.titles.TitleState
import app.harbor.core.titles.TvdbOrder
import app.harbor.core.titles.episodeStill
import app.harbor.core.titles.place
import app.harbor.core.titles.releasedEpisodes
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Page
import app.harbor.phone.base.Way
import app.harbor.phone.look.Art
import app.harbor.phone.look.CardSize
import app.harbor.phone.look.Detents
import app.harbor.phone.look.Field
import app.harbor.phone.look.HarborSheet
import app.harbor.phone.look.LazyColumn
import app.harbor.phone.look.LazyRow
import app.harbor.phone.look.LocalRowsReach
import app.harbor.phone.look.reaches
import app.harbor.phone.look.LocalBarRoom
import app.harbor.phone.look.LocalPageWidth
import app.harbor.phone.look.MenuButton
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Motion
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.SheetTop
import app.harbor.phone.look.ShelfWaiting
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Text
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.Working
import app.harbor.phone.look.backdrop
import app.harbor.phone.look.bigText
import app.harbor.phone.look.bold
import app.harbor.phone.look.growsPage
import app.harbor.phone.look.here
import app.harbor.phone.look.holdMenu
import app.harbor.phone.look.press
import app.harbor.phone.look.semibold
import app.harbor.phone.look.sinks
import app.harbor.tv.Video
import app.harbor.tv.holdsPlaceIn
import app.harbor.tv.landingIn

/** How much of this episode was watched, where it was begun. */
internal fun part(state: TitleState, v: Video): Double? {
    val place = state.place?.takeIf { holdsPlaceIn(it, state.meta.id, v) } ?: return null
    val s = place.state ?: return null
    if (s.duration <= 0 || s.timeOffset <= 0 || v.key in state.watched) return null
    return (s.timeOffset.toDouble() / s.duration).coerceIn(0.0, 1.0)
}

/** A show's season as a row of cards, with the season, the search and the marks over it. */
@Composable
internal fun EpisodesPart(title: TitleModel, list: EpisodesModel, state: TitleState) {
    val desk = LocalTitles.current
    val way = LocalWay.current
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
    // [leave]: closes the sheet it stands in, before something opens that would lie under it.
    val deeds: (Video, () -> Unit) -> List<MenuItem> = { v, leave ->
        deeds(state, list, desk, way, v, leave) { model -> searching = false; reviews = model to "${EpisodeWords.number(v)} · ${v.label}" }
    }
    val groups = list.groups()
    val group = list.group()
    val name = groups.firstOrNull { it.key == group }?.name ?: tr("Episodes")
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(Modifier.fillMaxWidth().padding(start = Theme.inset, end = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            SeasonMenu(state, list, own, name)
            Spacer(Modifier.weight(1f))
            if (own.saving) Working()
            Box(Modifier.press(label = tr("Search episodes")) { searching = true }.size(48.dp), Alignment.Center) { Symbol("magnifyingglass", size = 22.dp, label = tr("Search episodes")) }
        }
        NextAiring(state)
        if (items.isEmpty()) Text(tr("No episodes found for this season."), Modifier.padding(horizontal = Theme.inset), Theme.inkMuted, style = Type.subheadline)
        val spec = Motion.quick.here<Float>()
        AnimatedContent(group to items, contentKey = { it.first }, transitionSpec = { fadeIn(spec) togetherWith fadeOut(spec) }, label = "season") { (g, shown) ->
            Strip(state, g, shown, open, { deeds(it) {} }) { if (!desk.kid) list.need(it) }
        }
    }

    val close = { searching = false; list.search("") }
    HarborSheet(searching, close, Detents.Large) {
        SheetTop(close) { SeasonMenu(state, list, own, name) }
        Field(own.query, list::search, tr("Search episodes"), Modifier.padding(horizontal = Theme.inset))
        val finds = own.query.isNotBlank()
        // A name may be one only its season's own list has.
        LaunchedEffect(finds) { if (finds && !desk.kid) state.seasons.forEach(list::need) }
        val found = list.items()
        if (found.isEmpty()) Nothing("magnifyingglass", if (finds) tr("No episodes match \"{q}\"", "q" to own.query) else tr("No episodes found for this season."))
        val at = rememberLazyListState(found.indexOfFirst { it.video.id == state.opening?.episode?.id }.minus(2).coerceAtLeast(0))
        LazyColumn(Modifier.fillMaxWidth().weight(1f), at, contentPadding = PaddingValues(top = 8.dp, bottom = LocalBarRoom.current + 24.dp)) {
            items(found, { it.video.id }) { e -> EpisodeRow(facts(state, e, next(found, state) == e.video.id, desk), { deeds(e.video, close) }) { close(); open(e.video) } }
        }
    }
    ReviewsSheet(reviews, { reviews = null })
}

/** An episode in a list: its still, its name and what matters of it now. */
@Composable
private fun EpisodeRow(facts: EpisodeFacts, items: () -> List<MenuItem>, go: () -> Unit) {
    val source = remember { MutableInteractionSource() }
    val words = @Composable { m: Modifier ->
        Column(m, Arrangement.spacedBy(3.dp)) {
            Text(facts.name, style = Type.subheadline.semibold, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(facts.line, color = Theme.inkMuted, style = Type.footnote, maxLines = 2)
        }
    }
    val room = Modifier.fillMaxWidth().sinks(source, 0.98f).holdMenu(source, tr("Play Episode"), items = items, go = go).padding(horizontal = Theme.inset, vertical = 7.dp)
    if (bigText) Column(room, Arrangement.spacedBy(8.dp)) { Still(facts, 128.dp); words(Modifier) }
    else Row(room, Arrangement.spacedBy(14.dp), Alignment.CenterVertically) { Still(facts, 128.dp); words(Modifier.weight(1f)) }
}

/** The card an episode's page grows out of. */
private fun grows(v: Video) = "episode|${v.id}"

/** One that isn't out has nothing to play: its own page says when it comes. */
private fun press(way: Way, desk: TitleDesk, state: TitleState, v: Video) {
    val ahead = (ReleaseDates.days(v.released, desk.today()) ?: 0) > 0
    if (ahead && !desk.kid) way.open(Page.Episode(state.meta, v, state.meta), grows(v)) else way.play(state, desk, v)
}

private fun deeds(state: TitleState, list: EpisodesModel, desk: TitleDesk, way: Way, v: Video, leave: () -> Unit, show: (ReviewsModel) -> Unit): List<MenuItem> = buildList {
    add(MenuItem.Deed(tr("Sources"), "list.bullet") { leave(); way.play(state, desk, v, list = true) })
    if (desk.kid) return@buildList
    add(MenuItem.Deed(tr("Episode details"), "info.circle") { leave(); way.open(Page.Episode(state.meta, v, state.meta), grows(v)) })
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
    if (list.hides) {
        val hidden = v.key in list.state.value.hidden
        add(MenuItem.Deed(if (hidden) tr("Show episode") else tr("Hide episode"), if (hidden) "eye" else "eye.slash") { list.hide(v, !hidden) })
    }
}

private fun name(k: TvdbOrder.Kind) = when (k) {
    TvdbOrder.Kind.aired -> tr("Aired Order")
    TvdbOrder.Kind.dvd -> tr("DVD Order")
    TvdbOrder.Kind.absolute -> tr("Absolute Order")
    TvdbOrder.Kind.tvdbabsolute -> tr("TVDB Absolute Order")
    TvdbOrder.Kind.alternate -> tr("Alternate Order")
    TvdbOrder.Kind.regional -> tr("Regional Order")
}

/** The seasons, other orders of the same episodes, and what is done with a whole season. */
internal fun seasonItems(state: TitleState, list: EpisodesModel, own: EpisodesState, desk: TitleDesk): List<MenuItem> = buildList {
    val group = list.group()
    list.groups().forEach { g ->
        val more = TitleLine.joined(g.tag, g.pill, g.note)
        add(MenuItem.Deed(if (more.isEmpty()) g.name else "${g.name}\n$more", on = g.key == group) { list.pick(g.key) })
    }
    if (desk.kid) return@buildList
    val rest = buildList {
        if (own.arcs.isNotEmpty()) add(MenuItem.Deed(tr("Arcs"), on = own.byArc) { list.byArc(!own.byArc) })
        if (own.kinds.isNotEmpty() && !own.byArc) add(MenuItem.Sub(tr("Episode order"), items = buildList {
            own.kinds.forEach { k -> add(MenuItem.Deed(name(k), on = k == own.kind) { list.choose(k) }) }
            if (list.hasBook) add(MenuItem.Deed("TMDB", on = own.kind == null) { list.choose(null) })
        }))
        val out = releasedEpisodes(state.meta.videos, System.currentTimeMillis()).filter { it.season == state.season }
        if (out.isNotEmpty() && !own.isReordered) {
            val seen = out.all { "${it.season}:${it.episode}" in state.watched }
            add(MenuItem.Deed(if (seen) tr("Mark season as unwatched") else tr("Mark season as watched"), if (seen) "eye.slash" else "eye") { list.markSeason(!seen) })
        }
        if (own.hidden.isNotEmpty()) add(MenuItem.Deed(if (own.showsHidden) tr("Hide hidden episodes") else tr("Show hidden episodes"), if (own.showsHidden) "eye.slash" else "eye") { list.showHidden(!own.showsHidden) })
    }
    if (rest.isNotEmpty()) { add(MenuItem.Line); addAll(rest) }
}

@Composable
private fun SeasonMenu(state: TitleState, list: EpisodesModel, own: EpisodesState, name: String) {
    val desk = LocalTitles.current
    MenuButton({ seasonItems(state, list, own, desk) }, name, Modifier.heightIn(min = 48.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(name, style = Type.title3.bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Symbol("chevron.up.chevron.down", size = 16.dp, tint = Theme.inkMuted)
        }
    }
}

private fun next(items: List<EpisodeItem>, state: TitleState) = items.firstOrNull { it.video.key !in state.watched }?.video?.id

@Composable
private fun Strip(state: TitleState, group: Any, items: List<EpisodeItem>, open: (Video) -> Unit, deeds: (Video) -> List<MenuItem>, need: (Video) -> Unit) {
    val desk = LocalTitles.current
    val width = CardSize.wide(LocalPageWidth.current)
    val at = remember(group, state.arrived) {
        landingIn(items.map { it.video }, state.opening?.episode, state.watched, System.currentTimeMillis()).coerceAtLeast(0)
    }
    val scroll = remember(group, state.arrived) { androidx.compose.foundation.lazy.LazyListState(at) }
    val next = next(items, state)
    val reach = LocalRowsReach.current
    LazyRow(
        Modifier.reaches(reach), scroll, PaddingValues(horizontal = Theme.inset + reach), horizontalArrangement = Arrangement.spacedBy(Theme.gap),
        flingBehavior = rememberSnapFlingBehavior(scroll, SnapPosition.Start),
    ) {
        items(items, { it.video.id }) { e ->
            val facts = facts(state, e, e.video.id == next, desk)
            // Another order has episodes of several seasons beside each other.
            LaunchedEffect(e.video.place?.season) { need(e.video) }
            Column(Modifier.width(width), Arrangement.spacedBy(8.dp)) {
                val source = remember { MutableInteractionSource() }
                Still(facts, width, Modifier.sinks(source).semantics { contentDescription = facts.name; stateDescription = facts.line }
                    .holdMenu(source, tr("Play Episode"), items = { deeds(e.video) }) { open(e.video) }.growsPage(grows(e.video), Theme.card))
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
        still = episodeStill(v.thumbnail ?: e.note?.still, desk.flag("hdEpisodeImages")) ?: state.meta.backdrop,
        name = if (mask.title) tr("Episode {n}", "n" to e.number) else EpisodeWords.named(v, e.number),
        line = TitleLine.joined(if (e.filler) tr("Filler") else null, said, score),
        story = if (mask.words || !desk.flag("showEpisodeDescription")) null else (e.note?.overview ?: v.overview)?.takeIf { it.isNotBlank() },
        part = share, veiled = mask.still,
    )
}

@Composable
private fun Still(f: EpisodeFacts, width: Dp, modifier: Modifier = Modifier) {
    // Without a blur the picture that would give it away isn't loaded at all.
    val url = if (f.veiled && Build.VERSION.SDK_INT < 31) null else f.still
    Box(modifier.size(width, width * 9f / 16f).clip(RoundedCornerShape(if (width < 200.dp) 10.dp else Theme.card)).background(Theme.elevated)) {
        if (url != null) Art(url, width, Modifier.fillMaxSize().then(if (f.veiled) Modifier.blur(22.dp) else Modifier))
        else Symbol("play.rectangle", Modifier.align(Alignment.Center), 26.dp, Theme.inkSubtle)
        f.part?.let { p ->
            Box(Modifier.align(Alignment.BottomCenter).padding(10.dp).fillMaxWidth().height(4.dp).background(Color.White.copy(alpha = 0.35f), RoundedCornerShape(2.dp))) {
                Box(Modifier.fillMaxWidth(p.toFloat().coerceAtLeast(0.02f)).height(4.dp).background(Color.White, RoundedCornerShape(2.dp)))
            }
        }
    }
}
