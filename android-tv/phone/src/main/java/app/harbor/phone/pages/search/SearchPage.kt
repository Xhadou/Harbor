package app.harbor.phone.pages.search

import app.harbor.phone.look.Text
import app.harbor.phone.look.semibold
import app.harbor.phone.look.bold
import app.harbor.phone.look.TitleMark
import app.harbor.phone.look.wideArt
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandHorizontally
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkHorizontally
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.unit.dp
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.platform.LocalFocusManager
import app.harbor.core.base.tr
import app.harbor.phone.look.LocalInFront
import app.harbor.phone.look.cssColor
import app.harbor.phone.look.pill
import app.harbor.phone.pages.LocalMe
import app.harbor.core.debrid.PastedLink
import app.harbor.core.library.SearchState
import app.harbor.phone.base.LocalCardDesk
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Page
import app.harbor.phone.base.PersonRef
import app.harbor.phone.base.Reach
import app.harbor.phone.base.SagaRef
import app.harbor.phone.look.Art
import app.harbor.phone.look.Chip
import app.harbor.phone.look.Failed
import app.harbor.phone.look.Failure
import app.harbor.phone.look.Field
import app.harbor.phone.look.LineLook
import app.harbor.phone.look.LineSize
import app.harbor.phone.look.LineWaiting
import app.harbor.phone.look.LineWords
import app.harbor.phone.look.ListHead
import app.harbor.phone.look.Motion
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.QuietLine
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.TitleRow
import app.harbor.phone.look.Type
import app.harbor.phone.look.WaitingPage
import app.harbor.phone.look.WideCard
import app.harbor.phone.look.WordButton
import app.harbor.phone.look.backdrop
import app.harbor.phone.look.here
import app.harbor.phone.look.holdMenu
import app.harbor.phone.look.press
import app.harbor.phone.look.sinks
import app.harbor.phone.look.titleMenu
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.pages.library.titleCount
import app.harbor.phone.pages.title.quietly
import app.harbor.tv.Meta
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Films, shows, people and collections by name; before anything is typed, where to begin. */
@Composable
fun SearchPage() {
    val desk = LocalSearchDesk.current ?: return PageFrame(tr("Search")) { item { WaitingPage() } }
    val state by desk.model.state.collectAsState()
    val way = LocalWay.current
    var text by rememberSaveable(desk.model) { mutableStateOf(desk.model.state.value.text) }
    var scope by rememberSaveable { mutableStateOf(SearchScope.all) }
    var sagas by remember { mutableStateOf<List<SagaRef>>(emptyList()) }
    /** Of the trending row, before anything is typed. */
    var resting by rememberSaveable { mutableStateOf(SearchScope.all) }
    var focused by remember { mutableStateOf(false) }
    val focus = remember { FocusRequester() }
    fun type(next: String) {
        text = next
        scope = scope.after(next)
        desk.links.typed(next)
        // A link is played, not looked for.
        desk.model.type(if (PastedLink.of(next) != null) "" else next)
    }
    val list = rememberLazyListState()
    LaunchedEffect(way.wantsKeys) {
        if (!way.wantsKeys) return@LaunchedEffect
        // The field is part of the list: scrolled out of it, it isn't there to be given the keys.
        list.scrollToItem(0)
        focus.requestFocus()
        way.wantsKeys = false
    }
    val q = text.trim()
    LaunchedEffect(q) {
        if (q.length < 2 || !desk.hasKey || desk.kid || !desk.collections || PastedLink.of(q) != null) { sagas = emptyList(); return@LaunchedEffect }
        delay(300)
        sagas = quietly { desk.sagas(q) }.orEmpty()
    }
    val scopes = SearchScope.offered(desk.movies, desk.shows, desk.kid, desk.hasKey)
    val remember = { if (desk.keepsSearches) desk.model.remember() }
    LaunchedEffect(scopes) { scope = scope.within(scopes); resting = resting.within(scopes) }
    val link = desk.links.link
    val start = if (q.isEmpty() && link == null) rememberStart(desk) else null
    LaunchedEffect(desk, desk.rules, Reach.on) { desk.lookTrending() }
    val top = SearchTrending.mix(desk.trending.first, desk.trending.second, resting.within(scopes), desk.held)
    // While it is written the field has the top of the page to itself.
    val writing = focused || text.isNotEmpty()
    val keys = LocalFocusManager.current
    fun leave() { type(""); keys.clearFocus() }
    BackHandler(writing && LocalInFront.current) { leave() }
    val prompt = if (desk.kid) tr("Search movies, shows…")
    else top.firstOrNull()?.let { tr("Search “{title}”", "title" to it.name) } ?: tr("Search movies, shows, people...")
    val me = LocalMe.current
    // What stands under the field changes, and the large name comes or goes over it: the list would stay where it was.
    // Not on coming back from a title, where it was left on purpose.
    var wrote by remember { mutableStateOf(writing) }
    // Said before the list is laid out again: it would hold on to what it showed first, and the name come in above it.
    if (writing != wrote) SideEffect { list.requestScrollToItem(0); wrote = writing }
    val scroller = rememberCoroutineScope()

    PageFrame(tr("Search"), spacing = 0.dp, state = list, bare = writing, glow = if (writing) null else me?.let { cssColor(it.profile.color) }) {
        item("field") {
            Row(Modifier.fillMaxWidth().padding(horizontal = Theme.inset).padding(bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                Field(text, ::type, prompt, Modifier.weight(1f).onFocusChanged { focused = it.hasFocus }, focus = focus, done = remember, shape = pill)
                // The field makes room for it as it comes in from the side.
                AnimatedVisibility(
                    writing, enter = fadeIn(Motion.open.here()) + expandHorizontally(Motion.open.here(), Alignment.Start), exit = fadeOut(Motion.quick.here()) + shrinkHorizontally(Motion.open.here(), Alignment.Start),
                ) { WordButton(tr("common.cancel"), Modifier.padding(start = 10.dp)) { leave() } }
            }
        }
        val offered = if (writing) scopes else SearchTrending.pills(scopes, desk.trending.first, desk.trending.second, desk.held)
        if (link == null && offered.isNotEmpty()) item("scopes") {
            val on = if (writing) scope else resting
            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(start = Theme.inset, end = Theme.inset - 8.dp)) {
                for (s in SearchScope.entries) AnimatedVisibility(
                    s in offered, enter = fadeIn(Motion.open.here()) + expandHorizontally(Motion.open.here(), Alignment.Start), exit = fadeOut(Motion.quick.here()) + shrinkHorizontally(Motion.open.here(), Alignment.Start),
                ) { Chip(s.title, s == (if (on in offered) on else SearchScope.all), Modifier.padding(end = 8.dp)) { if (writing) scope = s else resting = s } }
            }
        }
        when {
            link != null -> item("link") { LinkCard(desk.links) }
            start != null -> start(desk, state, start, top) {
                type(it)
                scroller.launch { list.scrollToItem(0) }
            }
            else -> found(desk, state, q, sagas, scope.within(scopes), scopes, { scope = it }, remember)
        }
    }
}

private fun LazyListScope.found(
    desk: SearchDesk, state: SearchState, q: String, sagas: List<SagaRef>, scope: SearchScope, scopes: List<SearchScope>,
    pick: (SearchScope) -> Unit, opens: () -> Unit,
) {
    val own = if (desk.collections) desk.mine.filter { it.name.contains(q, ignoreCase = true) } else emptyList()
    // Rows are of the words before, until the new ones arrive.
    val current = state.query.isNotEmpty()
    val list = SearchList.of(
        state.rows, state.people, state.person, if (desk.collections) sagas else emptyList(), own, scope, desk.held,
        if (current) desk.top(state.query) else null,
    )
    val intent = app.harbor.core.library.SearchIntent.of(q)
    if (intent != null && scope == SearchScope.all && desk.hasKey && !desk.kid && desk.held.leaves(listOf(intent.kind)).isNotEmpty()) item("intent") {
        val way = LocalWay.current
        val words = intent.words()
        GoLine("square.grid.2x2", words) {
            opens()
            val genre = intent.genre
            val page = if (genre != null) app.harbor.phone.base.ListPage.Genre(genre, words, intent.kind)
            else app.harbor.phone.base.ListPage.Filter(mapOf("primary_release_year" to intent.year.toString()), words, intent.kind)
            way.open(Page.Grid(page))
        }
    }
    val down = desk.tmdbDown(state.query)
    if (!list.isEmpty && !Reach.on) item("offline") { QuietLine("wifi.slash", tr("You're offline")) }
    else if (!list.isEmpty && down) item("partial") { QuietLine("exclamationmark.circle", tr("TMDB didn't answer, so this may not be everything.")) }
    list.best?.let { best ->
        item("best head") { ListHead(tr("Best match")) }
        item("best " + best.id) { Best(best, opens) }
    }
    for (p in list.parts) {
        if (scope == SearchScope.all) item("head " + p.id) {
            ListHead(p.name ?: p.scope?.title.orEmpty()) {
                val s = p.scope
                if (p.more && s != null && s in scopes) WordButton(tr("See all")) { pick(s) }
            }
        }
        items(p.items.size, { "${p.id} ${p.items[it].id}" }) { ItemRow(p.items[it], "search ${p.id}", opens) }
    }
    if (!list.isEmpty) return
    if (state.asking) items(7, { "waiting$it" }) { LineWaiting() }
    else item("empty") {
        val nothing = tr("Nothing found for \"{q}\"", "q" to q)
        when {
            !Reach.on -> Failed(Failure.Unreachable) { desk.model.retry() }
            down -> Nothing("wifi.exclamationmark", nothing, text = tr("TMDB didn't answer, so this may not be everything."), action = tr("Try again")) { desk.model.retry() }
            state.failed -> Failed(Failure.Unreachable) { desk.model.retry() }
            desk.kid && !desk.hasKey -> Nothing("key", tr("A TMDB key is needed"), text = tr("Without one, ages aren't known and nothing can be shown here. A parent can add it in Settings, on their own profile."))
            state.query.isEmpty() -> {}
            scope == SearchScope.all -> Nothing("magnifyingglass", nothing, text = tr("Check the spelling, or try fewer words."))
            else -> Nothing("magnifyingglass", nothing, text = scope.title, action = tr("Search everything")) { pick(SearchScope.all) }
        }
    }
}

/** A line that leads to a page: a symbol, words, and the way on. */
@Composable
fun GoLine(symbol: String, title: String, go: () -> Unit) = Row(
    Modifier.fillMaxWidth().press(to = 0.98f, go = go).heightIn(min = 48.dp).padding(horizontal = Theme.inset, vertical = 6.dp),
    Arrangement.spacedBy(14.dp), Alignment.CenterVertically,
) {
    Symbol(symbol, size = 22.dp, tint = Theme.inkMuted)
    Text(title, Modifier.weight(1f), style = Type.body)
    Symbol("chevron.forward", size = 18.dp, tint = Theme.inkSubtle)
}

/** The first of what was found, as wide as the page. */
@Composable
private fun Best(item: Found, opens: () -> Unit) {
    if (item !is Found.Title) return ItemRow(item, "best", opens)
    val t = item.title
    val cards = LocalCardDesk.current
    val way = LocalWay.current
    val from = "best|${t.id}"
    val press = remember { MutableInteractionSource() }
    val line = listOfNotNull(LineWords.of(t), if (cards.isWatched(t)) tr("Watched") else null).joinToString(" · ")
    androidx.compose.foundation.layout.BoxWithConstraints(Modifier.padding(horizontal = Theme.inset, vertical = 4.dp)) {
        WideCard(
            wideArt(t), maxWidth, from,
            Modifier.sinks(press).holdMenu(press, t.name, items = { titleMenu(t, cards) }) { opens(); way.open(t, from) }, or = t.backdrop,
            mark = { TitleMark(t, Modifier, t.logo, maxWidth * 0.6f, 84.dp, Type.title.bold, Alignment.Center) },
        ) { Text(line, style = Type.footnote.semibold) }
    }
}

/** One thing found, whatever it is. */
@Composable
private fun ItemRow(item: Found, row: String, opens: () -> Unit) {
    val way = LocalWay.current
    val cards = LocalCardDesk.current
    val from = "$row|${item.id}"
    fun go(page: Page) { opens(); way.open(page, from) }
    when (item) {
        is Found.Title -> {
            val t = item.title
            TitleRow(t, row, line = listOfNotNull(LineWords.of(t), if (cards.isWatched(t)) tr("Watched") else null).joinToString(" · "), opens = opens)
        }
        is Found.Person -> {
            val p = item.person
            PictureRow(p.name, p.knownFor, p.photo, null, from) { go(Page.Person(PersonRef(p.id.toLong(), p.name, p.photo, p.knownFor))) }
        }
        is Found.Saga -> {
            val s = item.saga
            PictureRow(s.name, s.count?.let { tr("{count} films", "count" to it) } ?: tr("Film series"), s.backdrop, null, from) { go(Page.Saga(s)) }
        }
        is Found.Own -> {
            val c = item.collection
            PictureRow(c.name, titleCount(c.items.size), c.coverImage ?: c.items.firstOrNull()?.poster, c.items.firstOrNull()?.poster, from) { go(Page.Collection(c.id)) }
        }
    }
}

@Composable
private fun PictureRow(name: String, line: String, art: String?, or: String?, from: String, go: () -> Unit) {
    LineLook(name, Modifier.press(to = 0.98f, go = go).padding(horizontal = Theme.inset, vertical = 6.dp), line) {
        val height = LineSize.picture * 1.5f
        Box(Modifier.size(LineSize.picture, height).clip(RoundedCornerShape(8.dp))) { Art(art, height, Modifier.size(LineSize.picture, height), or = or, without = name) }
    }
}
