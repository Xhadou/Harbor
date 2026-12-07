package app.harbor.tv

import android.content.Intent
import android.content.SharedPreferences
import android.speech.RecognizerIntent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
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
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Backspace
import androidx.compose.material.icons.outlined.Mic
import androidx.compose.material.icons.outlined.Search
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.animation.core.animateFloat
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.key.utf16CodePoint
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.net.URLEncoder

/**
 * What Search shows: the query typed so far, its results (films and series from Cinemeta, as
 * the Mac's search starts with), or a genre's titles picked while the query is empty, and the
 * profile's recent searches.
 */
class SearchState(private val prefs: SharedPreferences, private val scope: CoroutineScope, private val profile: () -> String?) {
    var query by mutableStateOf("")
        private set
    /** Results for the query or the picked genre; null while there is neither. */
    var results by mutableStateOf<List<Row>?>(null)
        private set
    var loading by mutableStateOf(false)
        private set
    var genre by mutableStateOf<String?>(null)
        private set
    var recent by mutableStateOf<List<String>>(emptyList())
        private set
    private var job: Job? = null

    private fun key() = "recentSearches/${profile() ?: "-"}"

    fun reset() {
        job?.cancel()
        query = ""
        genre = null
        results = null
        loading = false
        recent = prefs.getString(key(), null)?.split('\n')?.filter { it.isNotBlank() }.orEmpty()
    }

    fun type(text: String) = set(query + text)
    fun delete() = set(query.dropLast(1))

    /** Sets the query; the search runs once typing pauses, so each letter does not start one. */
    fun set(q: String) {
        query = q.take(60)
        genre = null
        job?.cancel()
        if (query.isBlank()) { results = null; loading = false; return }
        loading = true
        val term = URLEncoder.encode(query.trim(), "UTF-8")
        job = scope.launch {
            delay(350)
            results = fetch(listOf("Films" to "movie", "Series" to "series"), "top/search=$term")
            loading = false
        }
    }

    fun browse(g: String) {
        job?.cancel()
        query = ""
        genre = g
        loading = true
        job = scope.launch {
            results = fetch(listOf("$g films" to "movie", "$g series" to "series"), "top/genre=$g")
            loading = false
        }
    }

    /** Keeps the query among the profile's recent searches, newest first. */
    fun keep() {
        val q = query.trim().takeIf { it.isNotEmpty() } ?: return
        recent = (listOf(q) + recent.filterNot { it.equals(q, ignoreCase = true) }).take(8)
        prefs.edit().putString(key(), recent.joinToString("\n")).apply()
    }

    private suspend fun fetch(kinds: List<Pair<String, String>>, catalog: String): List<Row> =
        kinds.map { (title, type) ->
            scope.async(Dispatchers.Default) { Row(title, runCatching { Stremio.catalog(Stremio.CINEMETA, type, catalog) }.getOrDefault(emptyList())) }
        }.map { it.await() }.filter { it.items.isNotEmpty() }
}

private val LETTERS = listOf("abcdef", "ghijkl", "mnopqr", "stuvwx", "yz1234", "567890")
private val KeySize = 46.dp
private val ResultInset = 14.dp
private const val KEY_FIRST = "key/a"

/**
 * Search as TV apps lay it out: the app's own letter grid on the left (the owner chose it over
 * the system keyboard, which covers the screen), with voice where the TV offers it, and on the
 * right the recent searches and genres, then the results as the query is typed.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun SearchPage(model: AppModel, first: FocusRequester) {
    // The result in focus shows faintly behind the page, as the Library's do.
    var behind by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(model.search.query.isBlank()) { if (model.search.query.isBlank()) behind = null }
    StageOf(behind, dim = 0.7f)
    val s = model.search
    val context = LocalContext.current
    val voice = remember {
        Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_WEB_SEARCH)
            .putExtra(RecognizerIntent.EXTRA_PROMPT, "Search films and series")
    }
    val canVoice = remember { voice.resolveActivity(context.packageManager) != null }
    val listen = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { r ->
        r.data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()?.let { s.set(it) }
    }
    val keys = listOf(KEY_FIRST) + s.results.orEmpty().flatMap { r -> r.items.map { "${r.title}/${it.id}" } }
    val spot = Spot(model, Place.Search, keys, LocalSpotRequesters.current)
    val width = cardWidth()

    Row(
        Modifier.fillMaxSize().padding(start = PageEdge, top = 40.dp)
            // A keyboard plugged into the TV types straight into the query.
            .onPreviewKeyEvent {
                if (it.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                val c = it.utf16CodePoint
                when {
                    it.key == Key.Backspace -> { s.delete(); true }
                    c > 0 && (Character.isLetterOrDigit(c) || c == ' '.code) -> { s.type(String(Character.toChars(c)).lowercase()); true }
                    else -> false
                }
            },
    ) {
        Column(Modifier.width(KeySize * 6 + 6.dp * 5)) {
            QueryLine(s.query)
            Spacer(Modifier.height(18.dp))
            LETTERS.forEach { line ->
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    line.forEach { ch ->
                        val k = "key/$ch"
                        KeyCap(ch.uppercase(), null, KeySize, spot.modifier(k, first)) { s.type(ch.toString()) }
                    }
                }
                Spacer(Modifier.height(6.dp))
            }
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                KeyCap("Space", null, KeySize * 3 + 12.dp, Modifier) { s.type(" ") }
                KeyCap("", Icons.AutoMirrored.Outlined.Backspace, KeySize * if (canVoice) 2f else 3f, Modifier) { s.delete() }
                if (canVoice) KeyCap("", Icons.Outlined.Mic, KeySize, Modifier) { runCatching { listen.launch(voice) } }
            }
            Spacer(Modifier.height(6.dp))
            KeyCap("Clear", null, KeySize * 6 + 30.dp, Modifier) { s.set("") }
        }
        // The results' rows keep a margin of their own, so a lifted first card is never cut.
        Spacer(Modifier.width(40.dp - ResultInset))
        Box(Modifier.weight(1f).fillMaxHeight()) {
            val showing: Any = s.results ?: if (s.loading) "loading" else "start"
            FadeThrough(showing, Modifier.fillMaxSize()) { now ->
                when (now) {
                    "start" -> Box(Modifier.padding(start = ResultInset)) { StartPane(model, s) { behind = it } }
                    "loading" -> Text("Searching…", style = H.body.copy(color = H.dim), modifier = Modifier.padding(start = ResultInset, top = 4.dp).arrive("loading", 1))
                    else -> {
                        @Suppress("UNCHECKED_CAST")
                        val rows = now as List<Row>
                        if (rows.isEmpty()) {
                            EmptyNote(Icons.Outlined.Search, "Nothing found", "No film or series matches “${s.query.trim()}”. Try fewer letters.", Modifier.padding(top = 60.dp))
                        } else {
                            LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 40.dp)) {
                                itemsIndexed(rows, key = { _, r -> r.title }) { ri, row ->
                                    Box(Modifier.arrive(rows, ri)) { Section(row.title, edge = ResultInset, startIndex = spot.indexIn(row.title, row.items.map { it.id })) {
                                        items(row.items, key = { it.id }) { m ->
                                            val key = "${row.title}/${m.id}"
                                            PreviewCard(m, width, spot.modifier(key, first).holdMenu(model) { posterMenu(model, m, it) }, onFocus = { spot.left(key); behind = m.background ?: backdropOf(m.id) }) {
                                                s.keep()
                                                model.openDetail(Screen.Detail(m.type, m.id, m.name, m.poster))
                                            }
                                        }
                                    } }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/** The query as typed, with a blinking caret after it, over a rule that lights while typing; a hint while it is empty. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun QueryLine(query: String) {
    val blink by androidx.compose.animation.core.rememberInfiniteTransition(label = "caret").animateFloat(
        1f, 0f, androidx.compose.animation.core.infiniteRepeatable(tween(530, easing = androidx.compose.animation.core.FastOutLinearInEasing), androidx.compose.animation.core.RepeatMode.Reverse), label = "caretA",
    )
    val lit by animateFloatAsState(if (query.isEmpty()) 0f else 1f, tween(LocalFx.current.liftMs + 100), label = "rule")
    Column {
        Row(Modifier.height(34.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(
                query.ifEmpty { "Search films and series" },
                style = if (query.isEmpty()) H.body.copy(fontSize = 20.sp_(), color = H.dim) else H.label.copy(fontSize = 24.sp_()),
                maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false),
            )
            if (query.isNotEmpty()) Box(Modifier.padding(start = 2.dp).width(2.dp).height(26.dp).graphicsLayer { alpha = blink }.background(H.light))
        }
        Box(Modifier.fillMaxWidth().height(2.dp).background(H.surfaceHi)) {
            Box(Modifier.fillMaxWidth(lit.coerceAtLeast(0.001f)).fillMaxHeight().background(H.light.copy(alpha = 0.8f)))
        }
    }
}

/** Before a search: the profile's recent searches, then genres to browse, as on the Mac. */
@OptIn(ExperimentalTvMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
private fun StartPane(model: AppModel, s: SearchState, onBehind: (String?) -> Unit) {
    Column(Modifier.fillMaxSize().verticalScroll(androidx.compose.foundation.rememberScrollState())) {
        if (s.recent.isNotEmpty()) {
            Text("Recent searches", style = H.label.copy(fontSize = 19.sp_()))
            Spacer(Modifier.height(12.dp))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                s.recent.forEach { q -> FocusButton(q) { s.set(q) } }
            }
            Spacer(Modifier.height(30.dp))
        }
        Text("Browse by genre", style = H.label.copy(fontSize = 19.sp_()))
        Spacer(Modifier.height(12.dp))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            PLACE_GENRES.forEach { g -> FocusButton(g) { s.browse(g) } }
        }
        // Something to land on before a word is typed, as the Apple TV app's search opens on what's popular: Home's first row.
        val first = model.rows.firstOrNull()
        val popular = first?.items.orEmpty().take(12)
        if (first != null && popular.isNotEmpty()) {
            Spacer(Modifier.height(30.dp))
            Text(first.title, style = H.label.copy(fontSize = 19.sp_()))
            androidx.compose.foundation.lazy.LazyRow(
                horizontalArrangement = Arrangement.spacedBy(CardGap),
                contentPadding = PaddingValues(top = 14.dp, bottom = 24.dp, end = PageEdge),
            ) {
                items(popular, key = { it.id }) { m ->
                    PreviewCard(m, 112.dp, Modifier.holdMenu(model) { posterMenu(model, m, it) }, onFocus = { onBehind(m.background ?: backdropOf(m.id)) }) {
                        model.openDetail(Screen.Detail(m.type, m.id, m.name, m.poster))
                    }
                }
            }
        }
    }
}

/** One key of the grid: quiet until focused, then filled light and lifted, like the rail's items. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun KeyCap(label: String, icon: ImageVector?, width: Dp, modifier: Modifier, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val scale by animateFloatAsState(if (focused) 1f + (fx.lift - 1f) * 0.8f else 1f, tween(fx.liftMs), label = "key")
    val ink = if (focused) H.onLight else H.text
    Box(
        modifier
            .width(width).height(KeySize)
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .clip(RoundedCornerShape(8.dp))
            .background(if (focused) H.light else H.surface)
            .onFocusChanged { focused = it.isFocused }
            .clickable(interactionSource = null, indication = null, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        if (icon != null) Image(icon, null, Modifier.size(22.dp), colorFilter = ColorFilter.tint(ink))
        else Text(label, style = H.label.copy(color = ink, fontSize = 18.sp_()))
    }
}
