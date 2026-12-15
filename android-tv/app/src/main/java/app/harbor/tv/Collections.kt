package app.harbor.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.widthIn
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.gestures.LocalBringIntoViewSpec
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.layout.onPlaced
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import coil.compose.AsyncImage

private const val COLLECTIONS = "Collections"
private const val ALL_COLLECTIONS = "all"

/** Discover's Collections row: the catalog's first sagas, then a card for all of them. */
private val ROW_COLLECTIONS get() = COLLECTIONS_CATALOG.take(20)
internal val collectionRowKeys get() = ROW_COLLECTIONS.map { "$COLLECTIONS/${it.id}" } + "$COLLECTIONS/$ALL_COLLECTIONS"

@Composable
internal fun CollectionsRow(model: AppModel, spot: Spot, first: FocusRequester, width: Dp, onSpot: (Spotlight) -> Unit = {}) {
    val list = ROW_COLLECTIONS
    Section(COLLECTIONS, startIndex = spot.indexIn(COLLECTIONS, list.map { it.id.toString() } + ALL_COLLECTIONS)) {
        items(list, key = { it.id }) { c ->
            val key = "$COLLECTIONS/${c.id}"
            CollectionCard(model, c, width, spot.modifier(key, first), {
                spot.left(key)
                val found = model.collections[c.id]
                val years = found?.parts.orEmpty().mapNotNull { it.releaseInfo?.take(4)?.toIntOrNull() }
                val span = if (years.isEmpty()) "" else if (years.min() == years.max()) "${years.min()}" else "${years.min()} – ${years.max()}"
                // What it is leads its facts: "Collection · 5 films · 2008 – 2019".
                val facts = listOfNotNull("Collection", found?.parts?.size?.let { "$it ${if (it == 1) "film" else "films"}" }, span.ifBlank { null }).joinToString("  ·  ")
                onSpot(Spotlight(key, c.name, null, found?.backdrop, facts, null, found?.overview, null))
            })
        }
        item(key = ALL_COLLECTIONS) {
            val key = "$COLLECTIONS/$ALL_COLLECTIONS"
            PosterCard("All collections", null, 0f, width, spot.modifier(key, first), { spot.left(key) }) { model.push(Screen.Collections) }
        }
    }
}

/** A collection's card; its poster is fetched when the card first shows. */
@Composable
private fun CollectionCard(model: AppModel, c: CatalogCollection, width: Dp, modifier: Modifier, onFocus: () -> Unit, onOpen: () -> Unit = {}) {
    LaunchedEffect(c.id) { model.loadCollection(c.id) }
    val poster = model.collections[c.id]?.poster
    PosterCard(c.name, poster, 0f, width, modifier, onFocus) {
        onOpen()
        model.openCollection(Screen.Collection(c.id, c.name, poster))
    }
}

/** All collections (the Mac's collections.tsx): its curated sagas, a row per category. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun CollectionsScreen(model: AppModel) {
    val width = cardWidth()
    val rows = remember { COLLECTION_CATEGORIES.map { c -> c to COLLECTIONS_CATALOG.filter { c in it.cats } }.filter { it.second.isNotEmpty() } }
    val requesters = remember { HashMap<String, FocusRequester>() }
    // The focused saga's wide picture stands faintly behind the page.
    var behind by remember { mutableStateOf<String?>(null) }
    StageOf(behind, dim = 0.62f)
    CompositionLocalScroll {
        LazyColumn(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(14.dp), contentPadding = PaddingValues(top = 48.dp, bottom = 40.dp)) {
            item(key = "title") {
                Column(Modifier.padding(start = PageEdge).arrive("collections", 0)) {
                    Eyebrow("${COLLECTIONS_CATALOG.size} sagas and series")
                    Spacer(Modifier.height(6.dp))
                    Text("Collections", style = H.title.copy(fontSize = 40.sp_()))
                    if (!model.hasTmdbKey()) Text("Posters and films need a TMDB key. Add one in Settings, under Connections & keys.", style = H.body.copy(color = H.dim))
                }
            }
            items(rows, key = { it.first }) { (cat, list) ->
                val back = model.collectionsReturn
                Section(cat, startIndex = list.indexOfFirst { "$cat/${it.id}" == back }.coerceAtLeast(0)) {
                    items(list, key = { it.id }) { c ->
                        val key = "$cat/${c.id}"
                        CollectionCard(model, c, width, Modifier.focusRequester(requesters.getOrPut(key) { FocusRequester() }), { behind = model.collections[c.id]?.backdrop }) { model.collectionsReturn = key }
                    }
                }
            }
        }
    }
    // Focus on the card left last time, else the first.
    LaunchedEffect(Unit) {
        val key = model.collectionsReturn ?: rows.firstOrNull()?.let { (cat, list) -> "$cat/${list.first().id}" } ?: return@LaunchedEffect
        repeat(20) { if (requesters[key] != null && runCatching { requesters[key]?.requestFocus() }.isSuccess) return@LaunchedEffect; kotlinx.coroutines.delay(32) }
    }
}

/** A collection's page: its poster, name and overview, then its films in release order. */
@OptIn(ExperimentalTvMaterial3Api::class, androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
fun CollectionScreen(model: AppModel, s: Screen.Collection) {
    val c = model.collections[s.id]
    val loading = model.collections.containsKey(s.id) && c == null
    val requesters = remember { HashMap<String, FocusRequester>() }
    val width = cardWidth()
    // The saga's own wide picture stands behind the page, drifting in; a focused film's takes over.
    var behind by remember { mutableStateOf<Meta?>(null) }
    StageOf(behind?.let { it.background ?: backdropOf(it.id) } ?: c?.backdrop, dim = 0.5f, drift = behind == null)
    // A page of stops, as a person's: the header and the films fit on the screen together, and
    // the films never move the page by themselves.
    val scroll = rememberScrollState()
    val page = remember(scroll) { StopPage(scroll) }
    CompositionLocalProvider(LocalBringIntoViewSpec provides Still) {
        Column(Modifier.fillMaxSize().focusProperties { canFocus = false }.verticalScroll(scroll).onPlaced { page.content = it }.padding(top = 36.dp)) {
            Row(Modifier.padding(start = PageEdge, end = Gutter, bottom = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                val poster = c?.poster ?: s.poster
                // As tall as a person's portrait, so the two pages sit alike.
                androidx.compose.foundation.layout.Box(
                    Modifier.arrive(s.id, 0, rise = 24.dp).size(112.dp, 168.dp)
                        .focusShadow { 0.8f }.clip(RoundedCornerShape(CardRadius)).background(H.surface),
                ) {
                    if (poster != null) AsyncImage(poster, s.name, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                }
                Spacer(Modifier.width(40.dp))
                Column(Modifier.widthIn(max = 900.dp)) {
                    val parts = c?.parts.orEmpty()
                    val years = parts.mapNotNull { it.releaseInfo?.take(4)?.toIntOrNull() }
                    val span = when {
                        years.isEmpty() -> ""
                        years.min() == years.max() -> " · ${years.min()}"
                        else -> " · ${years.min()} – ${years.max()}"
                    }
                    val count = if (parts.isEmpty()) "" else " · ${parts.size} ${if (parts.size == 1) "film" else "films"}"
                    Eyebrow("Collection$count$span", Modifier.arrive(s.id, 1).padding(bottom = 6.dp))
                    Text(c?.name?.ifBlank { null } ?: s.name, Modifier.arrive(s.id, 1), style = H.title.copy(fontSize = 40.sp_()), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    c?.overview?.let {
                        Text(it, Modifier.arrive(s.id, 2).padding(top = 10.dp), style = H.body.copy(color = H.text.copy(alpha = 0.86f), lineHeight = 26.sp_()), maxLines = 2, overflow = TextOverflow.Ellipsis)
                    }
                    when {
                        loading -> {}
                        c == null -> Text("Its films need a TMDB key. Add one in Settings, under Connections & keys.", Modifier.padding(top = 10.dp), style = H.body.copy(color = H.dim))
                        c.parts.isEmpty() -> Text("No films listed.", Modifier.padding(top = 10.dp), style = H.body.copy(color = H.dim))
                    }
                }
            }
            if (loading) ShimmerRow(width)
            if (!c?.parts.isNullOrEmpty()) {
                Spacer(Modifier.height(10.dp))
                Stop(page, top = true) {
                    val start = c!!.parts.indexOfFirst { it.id == model.collectionReturn[s.id] }
                    TitleRow("Films", startIndex = start) {
                        items(c.parts, key = { it.id }) { m ->
                            val me = requesters.getOrPut(m.id) { FocusRequester() }
                            PreviewCard(m, width, Modifier.focusRequester(me).holdMenu(model) { posterMenu(model, m, it) }, onFocus = { behind = m }) {
                                model.collectionReturn[s.id] = m.id
                                model.openDetail(Screen.Detail(m.type, m.id, m.name, m.poster))
                            }
                        }
                    }
                }
            }
        }
    }
    // Focus on the film left last time, else the first, once the films are there.
    LaunchedEffect(c) {
        val parts = c?.parts ?: return@LaunchedEffect
        val key = model.collectionReturn[s.id]?.takeIf { k -> parts.any { it.id == k } } ?: parts.firstOrNull()?.id ?: return@LaunchedEffect
        repeat(20) { if (requesters[key] != null && runCatching { requesters[key]?.requestFocus() }.isSuccess) return@LaunchedEffect; kotlinx.coroutines.delay(32) }
    }
}
