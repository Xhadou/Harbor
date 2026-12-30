package app.harbor.phone.pages.library

import app.harbor.phone.look.pictured
import app.harbor.phone.look.wideArt
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.rememberScrollState
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import app.harbor.core.base.Words
import app.harbor.core.base.trKey
import app.harbor.phone.base.SagaRef
import app.harbor.phone.look.Chip
import app.harbor.phone.look.Failed
import app.harbor.phone.look.Failure
import app.harbor.phone.look.Missing
import app.harbor.phone.look.waits
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.library.CollectionRows
import app.harbor.core.library.CollectionWords
import app.harbor.core.library.LibraryLine
import app.harbor.core.library.TitleCollection
import app.harbor.phone.base.CollectionDraft
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Page
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.NameTile
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.RoundButton
import app.harbor.phone.look.Says
import app.harbor.phone.look.ShelfHead
import app.harbor.phone.look.Theme
import app.harbor.phone.look.WaitingPage
import app.harbor.phone.look.Field
import app.harbor.phone.look.bigText
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.pages.search.Held
import app.harbor.phone.pages.search.open

fun pageName(p: CollectionRows.Page): String = when (p) {
    CollectionRows.Page.home -> tr("Home")
    CollectionRows.Page.movies -> tr("Movies")
    CollectionRows.Page.shows -> tr("Shows")
    CollectionRows.Page.anime -> tr("Anime")
}

/** How many of its titles are open, or that a PIN holds them all. */
fun collectionNote(whole: TitleCollection, held: Set<Held>): String {
    val open = whole.open(held)
    return if (open.items.isEmpty() && whole.items.isNotEmpty()) tr("Locked by this profile's PIN") else titleCount(open.items.size)
}

/** Takes a collection away, with the way to have it back. */
fun LibraryDesk.takeAway(c: TitleCollection) {
    val back = CollectionActions.delete(collections, collectionRows, c.id) ?: return
    collectionsChanged()
    Says.offer(tr("Deleted \"{name}\"", "name" to c.name), "trash") { back(); collectionsChanged() }
}

/** What can be done with a collection of one's own, on its card and on its page. [closes]: its own page closes with it. */
fun collectionMenu(desk: LibraryDesk, c: TitleCollection, edit: () -> Unit, closes: () -> Unit = {}): List<MenuItem> {
    val on = desk.collectionRows.pages(c.id)
    val known = desk.collections.all.map { it.id }
    val rows = CollectionRows.Page.entries.filter { offered(desk, it) }.map { p ->
        val full = p !in on && desk.collectionRows.isFull(p, c.id, known)
        MenuItem.Deed(if (full) "${pageName(p)} · ${CollectionWords.refused(app.harbor.core.library.MyCollections.Failure.pageFull)}" else pageName(p), enabled = !full, on = p in on) {
            runCatching { desk.collectionRows.set(c.id, p, p !in on, known) }
            desk.collectionsChanged()
        }
    }
    return listOf(
        MenuItem.Deed(tr("Edit"), "pencil", go = edit), MenuItem.Sub(tr("Show as a row on"), "rectangle.grid.1x2", rows), MenuItem.Line,
        MenuItem.Deed(tr("Delete collection"), "trash", danger = true) { closes(); desk.takeAway(c) },
    )
}

/** Pages the profile has; Home is always there. Movies, Shows and Anime go by what a PIN holds. */
fun offered(desk: LibraryDesk, p: CollectionRows.Page): Boolean = when (p) {
    CollectionRows.Page.home -> true
    CollectionRows.Page.movies -> Held.movies !in desk.held
    CollectionRows.Page.shows -> Held.shows !in desk.held
    CollectionRows.Page.anime -> Held.anime !in desk.held
}

/** The profile's own collections, then the film series TMDB knows. */
@Composable
fun CollectionsPage() {
    val desk = LocalLibraryDesk.current ?: return PageFrame(tr("Collections")) { item { WaitingPage() } }
    val way = LocalWay.current
    var text by rememberSaveable { mutableStateOf("") }
    val q = text.trim()
    val own = remember(desk, desk.collectionsVersion) { desk.collections.all }.filter { q.isEmpty() || it.name.contains(q, ignoreCase = true) }
    val across = if (bigText) 1 else 2
    val films = Held.movies !in desk.held
    var category by rememberSaveable { mutableStateOf<String?>(null) }
    val asked = if (q.length > 1) q else ""
    val next = remember(desk, asked, category) { Sagas { desk.series(asked, category.takeIf { asked.isEmpty() }, it) } }
    // What stood there stays until the next is known.
    var sagas by remember(desk) { mutableStateOf(next) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(next, films, desk.hasKey) {
        if (!films || !desk.hasKey) return@LaunchedEffect
        launch { delay(3_000); sagas = next }
        if (asked.isNotEmpty()) delay(300)
        next.more()
        sagas = next
    }

    PageFrame(tr("Collections"), end = { if (!desk.kid) RoundButton("plus", tr("New collection"), size = 48.dp) { way.editing = CollectionDraft() } }) {
        item("field") { Field(text, { text = it }, tr("Search collections"), Modifier.padding(horizontal = Theme.inset)) }
        if (q.isEmpty() || own.isNotEmpty()) {
            item("mine") { ShelfHead(tr("Your collections")) }
            if (own.isEmpty()) item("none") {
                Nothing("rectangle.stack", tr("Make your first collection"), text = tr("Films and shows that belong together, in your order."), action = tr("New collection")) { way.editing = CollectionDraft() }
            }
            val lines = own.chunked(across)
            items(lines.size, { "own " + lines[it].first().id }) { n ->
                Row(Modifier.fillMaxWidth().padding(horizontal = Theme.inset), Arrangement.spacedBy(Theme.gap)) {
                    repeat(across) { i -> Box(Modifier.weight(1f)) { lines[n].getOrNull(i)?.let { OwnTile(desk, it) } } }
                }
            }
        }
        val nothing = tr("Nothing found for \"{q}\"", "q" to q)
        if (!films) {
            if (own.isEmpty() && q.isNotEmpty()) item("nothing") { Nothing("magnifyingglass", nothing) }
            return@PageFrame
        }
        item("series") { ShelfHead(tr("Film series")) }
        if (!desk.hasKey) {
            item("key") {
                Nothing("key", tr("Film series need a TMDB key"), text = tr("It is free. Add one in Settings."), action = if (desk.canOpenSettings) tr("Open Settings") else null) { desk.openSettings("advanced") }
            }
            return@PageFrame
        }
        if (q.length < 2) item("categories") {
            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = Theme.inset), Arrangement.spacedBy(8.dp)) {
                Chip(tr("All"), category == null) { category = null }
                for (c in categories) Chip(Words.current.text(c), category == c) { category = c }
            }
        }
        val items = sagas.items
        when {
            items.isEmpty() && sagas.stuck -> item("failed") { Failed(Failure.Unreachable) { scope.launch { sagas.more() } } }
            items.isEmpty() && sagas.done -> item("none found") { Nothing("magnifyingglass", nothing) }
            else -> {
                val lines = items.chunked(across)
                items(lines.size, { "saga " + lines[it].first().id }) { n ->
                    Row(Modifier.fillMaxWidth().padding(horizontal = Theme.inset), Arrangement.spacedBy(Theme.gap)) {
                        repeat(across) { i ->
                            Box(Modifier.weight(1f)) {
                                lines[n].getOrNull(i)?.let { s ->
                                    val from = "sagas|${s.id}"
                                    NameTile(s.name, wideArt(s.pictured()), from, or = s.backdrop) { way.open(Page.Saga(s), from) }
                                }
                            }
                        }
                    }
                    if (n == lines.lastIndex) LaunchedEffect(items.size) { sagas.more() }
                }
                if (sagas.going) items(2, { "waiting$it" }) {
                    Row(Modifier.fillMaxWidth().padding(horizontal = Theme.inset).waits(), Arrangement.spacedBy(Theme.gap)) {
                        repeat(across) { Box(Modifier.weight(1f).aspectRatio(16f / 9f).background(Theme.surface, Theme.cardShape)) }
                    }
                }
                if (sagas.stuck) item("stuck") { Missing(tr("Couldn't load more.")) { scope.launch { sagas.more() } } }
            }
        }
    }
}

/** One of the profile's own, as a picture with its name on it. */
@Composable
fun OwnTile(desk: LibraryDesk, c: TitleCollection) {
    val way = LocalWay.current
    val from = "own|${c.id}"
    // Like its page: what a PIN holds is neither counted nor pictured.
    val open = c.open(desk.held)
    val first = open.items.firstOrNull()?.meta
    NameTile(
        c.name, c.coverImage ?: c.bgImage ?: wideArt(first), from, or = first?.poster, note = collectionNote(c, desk.held),
        more = { collectionMenu(desk, c, edit = { way.editing = CollectionDraft(c.id) }) },
    ) { way.open(Page.Collection(c.id), from) }
}

private val categories = listOf(
    trKey("Sagas"), trKey("Superheroes"), trKey("Action"), trKey("Adventure"), trKey("Sci-Fi"),
    trKey("Fantasy"), trKey("Animation"), trKey("Horror"), trKey("Comedy"), trKey("Crime"),
)

/** The film series, page after page. */
private class Sagas(private val ask: suspend (Int) -> List<SagaRef>) {
    var items by mutableStateOf<List<SagaRef>>(emptyList())
    var going by mutableStateOf(false)
    var stuck by mutableStateOf(false)
    var done by mutableStateOf(false)
    private var next = 0

    suspend fun more() {
        if (going || done) return
        going = true; stuck = false
        try {
            val new = ask(next).filter { f -> items.none { it.id == f.id } }
            items = items + new
            next++
            done = new.isEmpty()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            stuck = true
        } finally {
            going = false
        }
    }
}
