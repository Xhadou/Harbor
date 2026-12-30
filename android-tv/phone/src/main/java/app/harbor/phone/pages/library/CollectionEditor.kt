package app.harbor.phone.pages.library

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyItemScope
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import app.harbor.core.base.tr
import app.harbor.core.library.CollectionDraft as Draft
import app.harbor.core.library.CollectionRows
import app.harbor.core.library.CollectionWords
import app.harbor.core.library.MyCollections
import app.harbor.core.library.TitleCollection
import app.harbor.phone.base.CollectionDraft
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Page
import app.harbor.phone.base.Reach
import app.harbor.phone.look.Art
import app.harbor.phone.look.Failed
import app.harbor.phone.look.Failure
import app.harbor.phone.look.Field
import app.harbor.phone.look.HoldsSheet
import app.harbor.phone.look.LazyColumn
import app.harbor.phone.look.LineLook
import app.harbor.phone.look.LineSize
import app.harbor.phone.look.LineWaiting
import app.harbor.phone.look.LineWords
import app.harbor.phone.look.ListHead
import app.harbor.phone.look.LocalBarRoom
import app.harbor.phone.look.LocalReduced
import app.harbor.phone.look.Motion
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.Question
import app.harbor.phone.look.Says
import app.harbor.phone.look.SheetHead
import app.harbor.phone.look.SheetSteps
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.WordButton
import app.harbor.phone.look.Working
import app.harbor.phone.look.here
import app.harbor.phone.look.press
import app.harbor.phone.look.semibold
import app.harbor.phone.pages.search.heldBy
import app.harbor.phone.pages.search.isOpen
import app.harbor.phone.pages.settings.SetBetween
import app.harbor.phone.pages.settings.SetGroup
import app.harbor.phone.pages.settings.SetLine
import app.harbor.phone.pages.settings.SetSwitch
import app.harbor.tv.Meta
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * A collection being made or changed: its name, its picture, and its titles in the order they are dragged to. Nothing
 * is written until Done. What stands in the sheet; the sheet itself is `MainTabs`'.
 */
@Composable
fun CollectionEditor(draft: CollectionDraft) {
    val way = LocalWay.current
    val desk = LocalLibraryDesk.current
    if (desk == null) return SheetHead(tr("New collection"), { way.editing = null })
    val first = remember(draft.id) {
        val of = draft.of?.let(desk.collections::collection)
        val adding = draft.adding
        when {
            of != null -> Draft.of(of, desk.collectionRows.pages(of.id))
            draft.of != null -> Draft(draft.of)
            adding != null -> Draft.adding(adding).copy(id = draft.id)
            else -> Draft(id = draft.id)
        }
    }
    var held by remember(draft.id) { mutableStateOf(first.held) }
    var problem by remember(draft.id) { mutableStateOf<String?>(null) }
    var adding by remember(draft.id) { mutableStateOf(false) }
    val dirty = held != first.held

    fun save() {
        try {
            val name = CollectionActions.save(first.copy(held = held), desk.collections, desk.collectionRows, tr("Untitled collection"))
            desk.collectionsChanged()
            val words = when {
                draft.of != null -> tr("Saved")
                draft.adding == null -> tr("Created \"{name}\"", "name" to name)
                else -> tr("Added to \"{name}\"", "name" to name)
            }
            way.editing = null
            Says.say(words, "rectangle.stack")
        } catch (e: MyCollections.Refused) {
            problem = if (e.failure == MyCollections.Failure.full && draft.of == null) tr("You have reached {max} collections. Remove one to make room.", "max" to MyCollections.most)
            else CollectionWords.refused(e.failure)
        }
    }

    fun leave() {
        if (!dirty) way.editing = null
        else Says.ask(
            Question(tr("Leave without saving?"), tr("Your changes to this collection aren't saved yet. They'll be lost if you leave now."), tr("Discard"), danger = true, dismiss = tr("Keep editing")) { way.editing = null },
        )
    }

    // Told before the steps, whose own way back comes first.
    HoldsSheet(dirty, ::leave)
    SheetSteps(adding, if (adding) 1 else 0, { adding = false }) { adds ->
        if (adds) AddTitles(desk, held.items, { held = held.copy(items = it) }) { adding = false }
        else Form(desk, draft, held, problem, dirty, { held = it }, { adding = true }, ::leave, ::save)
    }
}

@Composable
private fun ColumnScope.Form(
    desk: LibraryDesk, draft: CollectionDraft, held: Draft.Held, problem: String?, dirty: Boolean,
    change: (Draft.Held) -> Unit, add: () -> Unit, leave: () -> Unit, save: () -> Unit,
) {
    val way = LocalWay.current
    SheetHead(if (draft.of == null) tr("New collection") else tr("Edit collection"), leave) {
        WordButton(tr("Done"), strong = true, enabled = draft.of == null || dirty, go = save)
    }
    // What a PIN holds isn't shown here either, and stays in the collection as it is.
    val open = held.items.filter { it.isOpen(desk.held) }
    val full = held.items.size >= MyCollections.mostItems
    val inset = Modifier.padding(horizontal = 16.dp)
    val list = rememberLazyListState()
    val naming = remember { FocusRequester() }
    var asked by rememberSaveable { mutableStateOf(false) }
    // A new one begins with its name, once the sheet stands.
    LaunchedEffect(Unit) {
        if (asked || draft.of != null || held.name.isNotEmpty()) return@LaunchedEffect
        asked = true
        delay(400)
        runCatching { naming.requestFocus() }
    }
    LaunchedEffect(problem) { if (problem != null) list.animateScrollToItem(0) }
    LazyColumn(Modifier.fillMaxWidth().weight(1f), list, contentPadding = PaddingValues(top = 12.dp, bottom = LocalBarRoom.current + 24.dp)) {
        if (problem != null) item("problem") { Text(problem, inset.padding(start = 16.dp, end = 16.dp, bottom = 16.dp).semantics { liveRegion = LiveRegionMode.Polite }, Theme.danger, style = Type.subheadline) }
        item("words") {
            Column(inset, Arrangement.spacedBy(8.dp)) {
                Field(held.name, { change(held.copy(name = it.take(MyCollections.longestName))) }, tr("Name this collection"), search = false, focus = naming)
                Field(held.about, { change(held.copy(about = it.take(MyCollections.longestDescription))) }, tr("Description"), search = false, lines = 5)
            }
        }
        item("titles head") { Text(tr("Titles"), Modifier.padding(start = 32.dp, end = 32.dp, top = 24.dp, bottom = 8.dp).semantics { heading() }, Theme.inkMuted, style = Type.footnote.semibold) }
        // One card, a line at a time.
        val numbers = open.size > 1
        item("add") {
            Box(inset.clip(if (open.isEmpty()) Theme.cardShape else top).background(Theme.surface)) { SetLine(tr("Add titles"), leading = "plus", opens = true, enabled = !full, go = add) }
        }
        items(open.size, { "item " + open[it].id }) { i ->
            val item = open[i]
            DraggedRow(
                item, i, open.size, last = i == open.lastIndex && !numbers,
                move = { from, to -> change(held.copy(items = CollectionActions.move(held.items, from, to, desk.held))) },
                remove = { change(held.copy(items = held.items.filter { it.id != item.id })) },
            )
        }
        if (numbers) item("numbered") {
            Column(inset.clip(foot).background(Theme.surface)) {
                SetBetween()
                SetSwitch(tr("Number the titles"), held.numbered) { change(held.copy(numbered = it)) }
            }
        }
        // Where some aren't shown, no number is said that can't be counted here.
        if (full) item("full") {
            Text(if (open.size < held.items.size) CollectionWords.refused(MyCollections.Failure.full) else tr("{n} / {max} titles", "n" to held.items.size, "max" to MyCollections.mostItems), inset.padding(start = 16.dp, end = 16.dp, top = 8.dp), Theme.inkMuted, style = Type.footnote)
        }
        item("pictures") {
            Box(Modifier.padding(top = 24.dp)) {
                SetGroup {
                    PictureLine(tr("Cover image"), held.cover, CoverPicture.Size.cover) { change(held.copy(cover = it)) }
                    SetBetween()
                    PictureLine(tr("Background"), held.background, CoverPicture.Size.page) { change(held.copy(background = it)) }
                }
            }
        }
        item("rows") {
            val known = desk.collections.all.map { it.id }
            Box(Modifier.padding(top = 24.dp)) {
                SetGroup(tr("Show as a row on")) {
                    CollectionRows.Page.entries.filter { offered(desk, it) }.forEachIndexed { i, p ->
                        if (i > 0) SetBetween()
                        val isFull = p !in held.pages && desk.collectionRows.isFull(p, draft.of ?: "", known)
                        SetSwitch(pageName(p), p in held.pages, if (isFull) CollectionWords.refused(MyCollections.Failure.pageFull) else null, enabled = !isFull) {
                            change(held.copy(pages = if (it) held.pages + p else held.pages - p))
                        }
                    }
                }
            }
        }
        val of = draft.of?.let(desk.collections::collection)
        if (of != null) item("delete") {
            Box(Modifier.padding(top = 24.dp)) {
                SetGroup { SetLine(tr("Delete collection"), danger = true) { way.editing = null; way.leave(Page.Collection(of.id)); desk.takeAway(of) } }
            }
        }
    }
}

private val top = RoundedCornerShape(topStart = Theme.card, topEnd = Theme.card)
private val foot = RoundedCornerShape(bottomStart = Theme.card, bottomEnd = Theme.card)

/** One title of the draft: taken out by its button, moved by drawing its handle up or down. */
@Composable
private fun LazyItemScope.DraggedRow(item: TitleCollection.Item, at: Int, count: Int, last: Boolean, move: (Int, Int) -> Unit, remove: () -> Unit) {
    var drawn by remember { mutableStateOf(0f) }
    var height by remember { mutableStateOf(1) }
    val now by rememberUpdatedState(at)
    val of by rememberUpdatedState(count)
    val go by rememberUpdatedState(move)
    Row(
        // The one in the hand follows it; the others make room.
        (if (drawn != 0f || LocalReduced.current) Modifier else Modifier.animateItem(Motion.quick.here(), Motion.quick.spec(), Motion.quick.here()))
            .fillMaxWidth().zIndex(if (drawn != 0f) 1f else 0f).graphicsLayer { translationY = drawn }.onSizeChanged { height = it.height }.padding(horizontal = 16.dp)
            .clip(if (last) foot else RectangleShape).background(if (drawn != 0f) Theme.elevated else Theme.surface).padding(horizontal = 4.dp, vertical = 4.dp)
            .semantics(mergeDescendants = true) {
                customActions = listOfNotNull(
                    if (now > 0) CustomAccessibilityAction(tr("Move up")) { go(now, now - 1); true } else null,
                    if (now < of - 1) CustomAccessibilityAction(tr("Move down")) { go(now, now + 1); true } else null,
                )
            },
        Arrangement.spacedBy(8.dp), Alignment.CenterVertically,
    ) {
        Box(Modifier.press(to = 0.9f, go = remove).size(48.dp).semantics { contentDescription = "${tr("Remove")}, ${item.name}" }, Alignment.Center) {
            Symbol("minus.circle", tint = Theme.danger)
        }
        Box(Modifier.size(44.dp, 66.dp).clip(RoundedCornerShape(6.dp))) { Art(item.poster, 66.dp, Modifier.size(44.dp, 66.dp), without = item.name) }
        Column(Modifier.weight(1f)) {
            Text(item.name, maxLines = 2)
            Text(if (item.type == "movie") tr("Movie") else if (item.type == "manga") tr("Manga") else tr("Series"), color = Theme.inkMuted, style = Type.footnote)
        }
        if (count > 1) Box(
            Modifier.size(48.dp).pointerInput(Unit) {
                detectVerticalDragGestures(onDragEnd = { drawn = 0f }, onDragCancel = { drawn = 0f }) { change, by ->
                    change.consume()
                    drawn += by
                    // Past half of its neighbour, the two change places.
                    val step = if (drawn > height / 2f && now < of - 1) 1 else if (drawn < -height / 2f && now > 0) -1 else 0
                    if (step != 0) { go(now, now + step); drawn -= step * height }
                }
            },
            Alignment.Center,
        ) { Symbol("line.3.horizontal", tint = Theme.inkMuted) }
    }
}

/** One of a collection's two pictures, from the phone's own photos. */
@Composable
private fun PictureLine(name: String, picture: String?, size: CoverPicture.Size, change: (String?) -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    val take by rememberUpdatedState(change)
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) scope.launch {
            busy = true; failed = false
            val made = CoverPicture.address(context, uri, size)
            busy = false
            if (made != null) take(made) else failed = true
        }
    }
    Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 4.dp, top = 4.dp, bottom = 4.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        Row(
            Modifier.weight(1f).press(!busy, to = 0.98f) { pick.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }.heightIn(min = 62.dp),
            Arrangement.spacedBy(14.dp), Alignment.CenterVertically,
        ) {
            Box(Modifier.size(96.dp, 54.dp).clip(RoundedCornerShape(8.dp)).background(Theme.elevated), Alignment.Center) {
                if (busy) Working() else if (picture != null) Art(picture, 96.dp, Modifier.size(96.dp, 54.dp)) else Symbol("photo", tint = Theme.inkMuted)
            }
            Column {
                Text(name)
                Text(
                    if (failed) tr("That picture couldn't be read. Choose another one.") else if (picture == null) tr("From your photos") else tr("Change"),
                    color = if (failed) Theme.danger else Theme.inkMuted, style = Type.footnote,
                )
            }
        }
        if (picture != null) Box(Modifier.press { take(null) }.size(48.dp).semantics { contentDescription = tr("Remove {name}", "name" to name) }, Alignment.Center) {
            Symbol("xmark.circle.fill", tint = Theme.inkMuted)
        }
    }
}

/** Films and shows found by name, each put in or taken out by a press; before anything is typed, the watchlist's. */
@Composable
private fun AddTitles(desk: LibraryDesk, items: List<TitleCollection.Item>, change: (List<TitleCollection.Item>) -> Unit, back: () -> Unit) {
    val state by desk.model.state.collectAsState()
    var text by remember { mutableStateOf("") }
    var hits by remember { mutableStateOf<List<Meta>>(emptyList()) }
    var looking by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    var again by remember { mutableStateOf(0) }
    val q = text.trim()
    LaunchedEffect(Unit) { desk.model.load() }
    LaunchedEffect(q, Reach.on, again) {
        failed = false
        if (q.length < 2) { hits = emptyList(); looking = false; return@LaunchedEffect }
        looking = true
        delay(350)
        try {
            hits = desk.find(q)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            hits = emptyList(); failed = true
        }
        looking = false
    }
    val own = if (q.length < 2) desk.saved(state.library).map { it.title }.filter { !it.heldBy(desk.held) }.take(60) else emptyList()
    val shown = hits.filter { !it.heldBy(desk.held) }
    val count = items.count { it.isOpen(desk.held) }

    SheetHead(tr("Add titles"), back, symbol = "chevron.backward")
    Field(text, { text = it }, tr("Search"), Modifier.padding(horizontal = Theme.inset).padding(top = 12.dp))
    Text(titleCount(count), Modifier.padding(horizontal = Theme.inset, vertical = 8.dp), Theme.inkMuted, style = Type.footnote)

    @Composable
    fun line(t: Meta) {
        val on = items.any { it.id == t.id }
        val full = !on && items.size >= MyCollections.mostItems
        Row(
            Modifier.fillMaxWidth().press(!full, to = 0.98f) { change(if (on) items.filter { it.id != t.id } else items + TitleCollection.Item.of(t)) }.alpha(if (full) 0.4f else 1f)
                .padding(horizontal = Theme.inset, vertical = 6.dp),
            Arrangement.spacedBy(14.dp), Alignment.CenterVertically,
        ) {
            LineLook(t.name, Modifier.weight(1f), LineWords.of(t)) {
                Box(Modifier.size(LineSize.picture, LineSize.picture * 1.5f).clip(RoundedCornerShape(8.dp))) { Art(t.poster, LineSize.picture * 1.5f, Modifier.size(LineSize.picture, LineSize.picture * 1.5f), without = t.name) }
            }
            Symbol(if (on) "checkmark.circle.fill" else "plus.circle", size = 26.dp, tint = if (on) Theme.ink else Theme.inkMuted, label = if (on) tr("On") else null)
        }
    }

    LazyColumn(Modifier.fillMaxWidth(), contentPadding = PaddingValues(bottom = LocalBarRoom.current + 24.dp)) {
        if (own.isNotEmpty()) item("watchlist") { ListHead(tr("Watchlist")) }
        items(own.size, { "own " + own[it].id }) { line(own[it]) }
        items(shown.size, { "hit " + shown[it].id }) { line(shown[it]) }
        if (looking && shown.isEmpty()) items(6, { "waiting$it" }) { LineWaiting() }
        if (shown.isEmpty() && own.isEmpty() && !looking) item("empty") {
            when {
                failed -> Failed(Failure.Unreachable) { again++ }
                q.length > 1 -> Nothing("magnifyingglass", tr("Nothing found for \"{q}\"", "q" to text), text = tr("Check the spelling, or try fewer words."))
                else -> Nothing("magnifyingglass", tr("Search movies and shows to add"))
            }
        }
    }
}
