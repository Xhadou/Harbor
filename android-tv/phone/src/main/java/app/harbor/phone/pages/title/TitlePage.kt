package app.harbor.phone.pages.title

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.style.LineBreak
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.titles.AnimeDetails
import app.harbor.core.titles.EpisodesModel
import app.harbor.core.titles.ReleaseDates
import app.harbor.core.titles.TitleModel
import app.harbor.core.titles.TitleScore
import app.harbor.core.titles.TitleState
import app.harbor.phone.base.AsksAgain
import app.harbor.phone.base.LocalCardDesk
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Page
import app.harbor.phone.base.SagaRef
import app.harbor.phone.base.Way
import app.harbor.phone.base.rememberReminderMenu
import app.harbor.phone.look.ActLabel
import app.harbor.phone.look.Banner
import app.harbor.phone.look.CardSize
import app.harbor.phone.look.HeldButton
import app.harbor.phone.look.LocalPageMoves
import app.harbor.phone.look.LocalPageWidth
import app.harbor.phone.look.MenuButton
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.PosterCard
import app.harbor.phone.look.Shelf
import app.harbor.phone.look.ShelfWaiting
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Text
import app.harbor.phone.look.Theme
import app.harbor.phone.look.TitleMark
import app.harbor.phone.look.Type
import app.harbor.phone.look.arrives
import app.harbor.phone.look.backdrop
import app.harbor.phone.look.bold
import app.harbor.phone.look.logoArt
import app.harbor.phone.look.medium
import app.harbor.phone.look.press
import app.harbor.phone.look.semibold
import app.harbor.phone.pages.BarAct
import app.harbor.phone.pages.BarGroup
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.pages.library.LocalLibraryDesk
import app.harbor.phone.pages.trailers.PlaysTrailer
import app.harbor.phone.pages.trailers.TrailerSign
import app.harbor.phone.pages.trailers.TrailerSpot
import app.harbor.tv.Meta
import java.util.UUID
import kotlinx.coroutines.delay

@Composable
fun TitlePage(title: Meta, resume: String?) {
    val desk = LocalTitles.current
    val remind = LocalLibraryDesk.current?.let { rememberReminderMenu(it.reminders) }
    val way = LocalWay.current
    val cards = LocalCardDesk.current
    val scope = rememberCoroutineScope()
    val model = remember(title.id, desk) { desk.title(scope, title, resume) }
    val state = model?.state?.collectAsState()?.value ?: TitleState(title)
    // Read again as the sources or the film are left: something may have been watched.
    val covered = way.sources != null || way.film != null
    LaunchedEffect(model, covered) {
        if (model == null || covered) return@LaunchedEffect
        if (model.state.value.loaded) model.refresh() else model.load()
    }

    AsksAgain(state.failed) { model?.start() }

    val episodes = remember(model) { model?.takeIf { title.type != "movie" }?.let { desk.episodes(scope, it) } }
    LaunchedEffect(episodes) { if (!desk.kid) episodes?.open() }
    val failedMark = episodes?.state?.collectAsState()?.value?.unsaved == true
    LaunchedEffect(failedMark) { if (failedMark) unsaved() }
    LooksAhead(state, desk, covered)

    val shown = state.meta
    val failed = state.failed && !state.arrived
    val width = LocalPageWidth.current
    val anime = rememberAnime(state)
    val art = shown.backdrop ?: title.backdrop
    val tall = if (failed) 320.dp else if (art == null && state.arrived) 440.dp else min(600.dp, width * 1.32f)
    PageFrame(
        shown.name, art = true, until = tall - 210.dp,
        end = {
            if (!desk.kid && !failed && model != null) BarGroup {
                BarAct("square.and.arrow.up", tr("Share")) { cards.share(shown) }
                MenuButton({ moreItems(state, model, episodes, desk, cards, way, scope, remind) }, tr("More"), Modifier.size(50.dp, 48.dp)) { Symbol("ellipsis", size = 23.dp) }
            }
        },
    ) {
        if (state.refused) {
            item("refused") {
                // Its age couldn't be asked: worth another try.
                if (state.failed) Nothing("wifi.exclamationmark", tr("Couldn't load this title."), Modifier.padding(top = 120.dp), action = tr("Try again")) { model?.start() }
                else Nothing("eye.slash", tr("Couldn't load this title."), Modifier.padding(top = 120.dp))
            }
            return@PageFrame
        }
        item("top") {
            Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
                Hero(state, art, tall, failed, model)
                if (!failed) Buttons(state, model, episodes)
            }
        }
        if (failed) {
            item("failed") { Nothing("wifi.exclamationmark", tr("Couldn't load this title."), Modifier.padding(top = 20.dp), action = tr("Try again")) { model?.start() } }
            return@PageFrame
        }
        for ((id, part) in titleParts(state, model, episodes, anime, desk, way)) item(id) { part() }
    }
}

/** Everything under a title's buttons, in its order. */
internal fun titleParts(state: TitleState, model: TitleModel?, episodes: EpisodesModel?, anime: AnimeDetails?, desk: TitleDesk, way: Way): List<Pair<String, @Composable () -> Unit>> = buildList {
    val shown = state.meta
    fun part(id: String, what: @Composable () -> Unit) { add(id to what) }
    if (shown.description.orEmpty().isNotBlank() || !state.arrived && !state.isMovie || desk.scores(state).isNotEmpty()) part("story") { Story(state) }
    if (model != null && episodes != null && !state.isMovie) part("episodes") { EpisodesPart(model, episodes, state) }
    if (state.extras?.cast.orEmpty().isNotEmpty()) part("cast") { CastPart(state) }
    anime?.characters.orEmpty().let { all -> if (all.isNotEmpty()) part("characters") { AnimeCharacters(all) } }
    state.series?.let { series ->
        part("series") {
            Shelf(
                series.name, series.parts, { it.id },
                more = if (desk.kid) null else ({ way.open(Page.Saga(SagaRef(series.id, series.name, series.backdrop, series.parts.size))) }),
            ) { _, m -> PosterCard(m, "series ${shown.id}", width = CardSize.poster(LocalPageWidth.current)) }
        }
    }
    val related = state.extras?.related.orEmpty()
    if (related.isNotEmpty()) part("related") {
        Shelf(if (desk.kid) tr("More to explore") else tr("More like this"), related, { it.id }) { _, m -> PosterCard(m, "like ${shown.id}", width = CardSize.poster(LocalPageWidth.current)) }
    }
    anime?.related.orEmpty().distinctBy { it.meta.id }.let { all -> if (all.isNotEmpty()) part("relatedAnime") { AnimeRelated(all, shown.id) } }
    part("details") { DetailsPart(state) }
}

/** Whoever stands on the page a moment is likely to press Play: what that needs is had ahead of it. */
@Composable
internal fun LooksAhead(state: TitleState, desk: TitleDesk, covered: Boolean) {
    val next = state.opening?.episode
    LaunchedEffect(desk, state.loaded, next?.id, covered) {
        if (!state.loaded || state.refused || covered || !state.isMovie && next == null) return@LaunchedEffect
        delay(700)
        desk.lookAhead(request(state, desk, next))
    }
}

@Composable
private fun Hero(state: TitleState, art: String?, tall: androidx.compose.ui.unit.Dp, failed: Boolean, model: TitleModel?) {
    val desk = LocalTitles.current
    val way = LocalWay.current
    val m = state.meta
    val place = remember { UUID.randomUUID().toString() }
    val spot = TrailerSpot(place, m.id)
    // Its trailer takes the picture's place while the picture is still seen.
    val moves = LocalPageMoves.current
    val seen by with(LocalDensity.current) { remember(tall) { derivedStateOf { moves.down() < tall.toPx() * 0.7f } } }
    PlaysTrailer(m.takeIf { state.arrived }, spot, 1_500, seen && !failed && LocalWay.current.editing == null)
    Banner(art, tall, before = LocalCardDesk.current.wide(m), trailer = spot) {
        TrailerSign(spot, Modifier.align(Alignment.TopEnd).offset(y = (-48).dp).padding(end = 10.dp))
        Column(
            Modifier.align(Alignment.BottomCenter).padding(horizontal = Theme.inset).widthIn(max = 520.dp),
            Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally,
        ) {
            val long = m.logoArt == null && m.name.length > 40
            TitleMark(m, width = if (long) 290.dp else 270.dp, height = 100.dp, font = if (long) Type.title2.bold else Type.largeTitle.bold)
            Text(facts(state), color = Color.White.copy(alpha = 0.72f), style = Type.subheadline.medium.copy(lineBreak = LineBreak.Heading), textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (!failed) PlayButton(state, model)
        }
    }
}

/** Play, or Resume, of the film or the episode that is next; held, the sources. */
@Composable
internal fun PlayButton(state: TitleState, model: TitleModel?) {
    val desk = LocalTitles.current
    val way = LocalWay.current
    val m = state.meta
                val today = desk.today()
                val upcoming = state.isMovie && ReleaseDates.isUpcomingYear(m.releaseInfo, today) ||
                    !state.isMovie && m.videos.isNotEmpty() && m.videos.all { v -> (ReleaseDates.days(v.released, today) ?: 0) > 0 }
                val opening = state.opening
                val act = MainAct.of(state.isMovie, opening?.episode, begun = desk.resumeMs(state, opening?.episode?.id ?: m.id) != null, upcoming = upcoming)
                // Which episode it is isn't known before the details are there.
                val waits = model != null && !state.arrived && !state.isMovie
                HeldButton(act.words, act.symbol, { listOf(MenuItem.Deed(tr("Sources"), "list.bullet") { way.play(state, desk, opening?.episode, list = true) }) }, busy = waits) { way.play(state, desk, opening?.episode, list = act.asks) }
}

internal fun facts(state: TitleState): String {
    val m = state.meta
    val seasons = state.seasons.count { it > 0 }
    val length = if (state.isMovie) m.runtime?.let(TitleLine::minutes) else if (seasons > 1) tr("{n} seasons", "n" to seasons) else null
    return TitleLine.words(
        if (state.isMovie) tr("Movie") else tr("TV show"), m.genres.map { Words.current.text(it) }, m.releaseInfo, length, state.extras?.rating,
        if (state.isMovie && state.filmWatched) tr("Watched") else null,
        // A line never begins with the dot.
    ).replace(" · ", "\u00A0· ")
}

/** Watchlist, Sources, Trailer and Download side by side. */
@Composable
internal fun Buttons(state: TitleState, model: TitleModel?, episodes: EpisodesModel?, trailer: Boolean = true) {
    val desk = LocalTitles.current
    val way = LocalWay.current
    val cards = LocalCardDesk.current
    val m = state.meta
    Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp)) {
        if (!desk.kid) {
            val saved = cards.isSaved(m)
            ActLabel(if (saved) "checkmark" else "plus", tr("Watchlist"), Modifier.weight(1f).clearAndSetSemantics { contentDescription = if (saved) tr("Remove from watchlist") else tr("Add to watchlist") }) { cards.save(m, !saved) }
        }
        ActLabel("list.bullet", tr("Sources"), Modifier.weight(1f), enabled = state.arrived || state.isMovie) { way.play(state, desk, state.opening?.episode, list = true) }
        val trailers = cards.trailers(m)
        if (trailer && trailers?.isEmpty() != true) ActLabel("play.rectangle", tr("Trailer"), Modifier.weight(1f), busy = trailers == null && model != null) { cards.playTrailer(m) }
        desk.saving?.let { DownloadButton(it, state, episodes, Modifier.weight(1f)) }
    }
}

@Composable
private fun Story(state: TitleState) {
    val desk = LocalTitles.current
    val words = state.meta.description.orEmpty()
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        if (words.isNotBlank()) StoryPart(words) else if (!state.arrived && !state.isMovie) ShelfWaiting(null, height = 56.dp)
        val scores = desk.scores(state)
        if (scores.isNotEmpty()) ScoreLine(scores, Modifier.arrives())
    }
}

@Composable
internal fun StoryPart(words: String) {
    var whole by rememberSaveable(words) { mutableStateOf(false) }
    var cut by remember(words) { mutableStateOf(false) }
    Column(
        Modifier.fillMaxWidth().press(enabled = cut || whole, to = 0.99f) { whole = !whole }.padding(horizontal = Theme.inset).animateContentSize(),
        Arrangement.spacedBy(6.dp),
    ) {
        // A description in another hand than the page's keeps its own order, at the page's edge.
        val edge = if (LocalLayoutDirection.current == LayoutDirection.Rtl) TextAlign.Right else TextAlign.Left
        Text(words, color = Theme.ink.copy(alpha = 0.86f), style = Type.body.copy(textDirection = TextDirection.Content, textAlign = edge), maxLines = if (whole) Int.MAX_VALUE else 3, overflow = TextOverflow.Ellipsis, onTextLayout = { if (!whole) cut = it.hasVisualOverflow })
        if (cut || whole) Text(if (whole) tr("Show less") else tr("Show more"), color = Theme.inkMuted, style = Type.subheadline.semibold)
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ScoreLine(scores: List<TitleScore>, modifier: Modifier) {
    FlowRow(modifier.fillMaxWidth().padding(horizontal = Theme.inset), Arrangement.spacedBy(18.dp), Arrangement.spacedBy(6.dp)) {
        scores.forEachIndexed { i, s ->
            val name = shown(s.source)
            Row(Modifier.clearAndSetSemantics { contentDescription = "$name ${s.text}" }, Arrangement.spacedBy(5.dp), Alignment.CenterVertically) {
                if (i == 0) Symbol("star.fill", size = 14.dp)
                Text(s.text, style = Type.subheadline.semibold, maxLines = 1)
                Text(name, color = Theme.inkMuted, style = Type.subheadline, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

internal fun shown(s: TitleScore.Source): String = when (s) {
    TitleScore.Source.mal -> "MyAnimeList"
    TitleScore.Source.imdb -> "IMDb"
    TitleScore.Source.tmdb -> "TMDB"
    TitleScore.Source.rt -> "Rotten Tomatoes"
    TitleScore.Source.audience -> tr("Rotten Tomatoes Audience")
    TitleScore.Source.letterboxd -> "Letterboxd"
    TitleScore.Source.metacritic -> "Metacritic"
    TitleScore.Source.trakt -> "Trakt"
    TitleScore.Source.simkl -> "Simkl"
    TitleScore.Source.mdblist -> "MDBList"
}
