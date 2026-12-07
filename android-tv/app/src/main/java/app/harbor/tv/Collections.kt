package app.harbor.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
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
                onSpot(Spotlight(key, c.name, null, found?.backdrop, "Collection" + (found?.parts?.size?.let { "  ·  $it films" } ?: ""), null, found?.overview, null))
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
    LazyColumn(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(14.dp), contentPadding = PaddingValues(top = 48.dp, bottom = 40.dp)) {
        item(key = "title") {
            Column(Modifier.padding(start = PageEdge)) {
                Text("Collections", style = H.title.copy(fontSize = 40.sp_()))
                if (!model.hasTmdbKey()) Text("Posters and films need the TMDB key from Harbor on your Mac.", style = H.body.copy(color = H.dim))
            }
        }
        items(rows, key = { it.first }) { (cat, list) ->
            val back = model.collectionsReturn
            Section(cat, startIndex = list.indexOfFirst { "$cat/${it.id}" == back }.coerceAtLeast(0)) {
                items(list, key = { it.id }) { c ->
                    val key = "$cat/${c.id}"
                    CollectionCard(model, c, width, Modifier.focusRequester(requesters.getOrPut(key) { FocusRequester() }), {}) { model.collectionsReturn = key }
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
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun CollectionScreen(model: AppModel, s: Screen.Collection) {
    val c = model.collections[s.id]
    val loading = model.collections.containsKey(s.id) && c == null
    val requesters = remember { HashMap<String, FocusRequester>() }
    val width = cardWidth()
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(top = 48.dp, bottom = 56.dp)) {
        item {
            Row(Modifier.padding(start = PageEdge, end = Gutter, bottom = 24.dp), verticalAlignment = Alignment.Top) {
                val poster = c?.poster ?: s.poster
                androidx.compose.foundation.layout.Box(Modifier.size(150.dp, 225.dp).clip(RoundedCornerShape(12.dp)).background(H.surface)) {
                    if (poster != null) AsyncImage(poster, s.name, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                }
                Spacer(Modifier.width(32.dp))
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(c?.name?.ifBlank { null } ?: s.name, style = H.title.copy(fontSize = 40.sp_()))
                    c?.parts?.takeIf { it.isNotEmpty() }?.let { parts ->
                        val years = parts.mapNotNull { it.releaseInfo?.toIntOrNull() }
                        val span = if (years.isEmpty()) "" else if (years.min() == years.max()) "  ·  ${years.min()}" else "  ·  ${years.min()} – ${years.max()}"
                        Text("${parts.size} ${if (parts.size == 1) "film" else "films"}$span", style = H.body.copy(color = H.dim))
                    }
                    c?.overview?.let { Text(it, style = H.body, maxLines = 5, overflow = TextOverflow.Ellipsis) }
                    when {
                        loading -> Text("Loading…", style = H.body.copy(color = H.dim))
                        c == null -> Text("Its films need the TMDB key from Harbor on your Mac.", style = H.body.copy(color = H.dim))
                        c.parts.isEmpty() -> Text("No films listed.", style = H.body.copy(color = H.dim))
                    }
                }
            }
        }
        if (!c?.parts.isNullOrEmpty()) item(key = "films") {
            Section("Films") {
                items(c!!.parts, key = { it.id }) { m ->
                    val me = requesters.getOrPut(m.id) { FocusRequester() }
                    PreviewCard(m, width, Modifier.focusRequester(me).holdMenu(model) { posterMenu(model, m, it) }, onFocus = {}) {
                        model.collectionReturn[s.id] = m.id
                        model.openDetail(Screen.Detail(m.type, m.id, m.name, m.poster))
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
