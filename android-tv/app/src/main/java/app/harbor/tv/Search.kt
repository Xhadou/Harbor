package app.harbor.tv

import androidx.compose.ui.draw.drawBehind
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
import androidx.compose.material.icons.outlined.History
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * What Search shows: the query typed so far, its results (TitleSearch.kt), or a genre's titles
 * picked while the query is empty, and the profile's recent searches.
 */
class SearchState internal constructor(
    private val prefs: SharedPreferences, private val scope: CoroutineScope, private val profile: () -> String?,
    /** Whom a query is asked; read off the thread that draws, as the TMDB key comes out of the vault. */
    private val sources: (String) -> List<SearchSource>,
) {
    var query by mutableStateOf("")
        private set
    /** Results for the query or the picked genre; null while there is neither. */
    internal var results by mutableStateOf<Found?>(null)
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
        val term = query.trim()
        job = scope.launch {
            delay(350)
            val asked = kotlinx.coroutines.withContext(Dispatchers.Default) { sources(term) }
            search(scope, asked) { results = it; loading = false }
        }
    }

    fun browse(g: String) {
        job?.cancel()
        query = ""
        genre = g
        loading = true
        job = scope.launch {
            search(scope, listOf("movie", "series").map { type ->
                SearchSource(SearchSource.Kind.CINEMETA) { Stremio.catalog(Stremio.CINEMETA, type, "top/genre=$g") }
            }) { f -> results = Found(f.rows.map { Row("$g ${it.title.lowercase()}", it.items) }, f.failed); loading = false }
        }
    }

    /** Keeps the query among the profile's recent searches, newest first. */
    fun keep() {
        val q = query.trim().takeIf { it.isNotEmpty() } ?: return
        recent = (listOf(q) + recent.filterNot { it.equals(q, ignoreCase = true) }).take(8)
        prefs.edit().putString(key(), recent.joinToString("\n")).apply()
    }
}

private val LETTERS = listOf("abcdef", "ghijkl", "mnopqr", "stuvwx", "yz1234", "567890")
private val KeySize = 42.dp
private val ResultInset = 14.dp
private val KeysWidth = KeySize * 6 + 6.dp * 5
/** The gap between the keys and what is beside them. */
private val KeysGap = 40.dp
/** How far under the results' top edge the line in focus rests: room above it for its section's name. */
private val ResultRest = 46.dp
private const val RESULTS_ACROSS = 4
private val KEYS = LETTERS.flatMap { l -> l.map { "key/$it" } } + listOf("key/space", "key/delete", "key/voice", "key/clear")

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
    // A recent search or a genre was picked: what it finds takes the focus from it. Any press since says otherwise.
    var picked by remember { mutableStateOf(false) }
    if (picked && !s.loading) s.results?.rows?.let { found ->
        androidx.compose.runtime.SideEffect {
            picked = false
            found.firstOrNull()?.let { r -> model.returnTo[Place.Search] = "${r.title}/${r.items.first().id}" }
        }
    }
    val keys = KEYS + s.results?.rows.orEmpty().flatMap { r -> r.items.map { "${r.title}/${it.id}" } }
    val spot = Spot(model, Place.Search, keys, LocalSpotRequesters.current)
    val width = cardWidth()

    Row(
        Modifier.fillMaxSize().padding(start = PageEdge, top = 68.dp)
            // A keyboard plugged into the TV types straight into the query.
            .onPreviewKeyEvent {
                if (it.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                picked = false
                val c = it.utf16CodePoint
                when {
                    it.key == Key.Backspace -> { s.delete(); true }
                    c > 0 && (Character.isLetterOrDigit(c) || c == ' '.code) -> { s.type(String(Character.toChars(c)).lowercase()); true }
                    else -> false
                }
            },
    ) {
        Column(Modifier.width(KeysWidth)) {
            QueryLine(s.query)
            Spacer(Modifier.height(18.dp))
            LETTERS.forEach { line ->
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    line.forEach { ch ->
                        val k = "key/$ch"
                        KeyCap(ch.uppercase(), null, KeySize, spot.key(k, first)) { s.type(ch.toString()) }
                    }
                }
                Spacer(Modifier.height(6.dp))
            }
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                KeyCap("Space", null, KeySize * 3 + 12.dp, spot.key("key/space", first)) { s.type(" ") }
                KeyCap("", Icons.AutoMirrored.Outlined.Backspace, KeySize * if (canVoice) 2f else 3f, spot.key("key/delete", first)) { s.delete() }
                if (canVoice) KeyCap("", Icons.Outlined.Mic, KeySize, spot.key("key/voice", first)) { runCatching { listen.launch(voice) } }
            }
            Spacer(Modifier.height(6.dp))
            KeyCap("Clear", null, KeySize * 6 + 30.dp, spot.key("key/clear", first)) { s.set("") }
        }
        // The results' rows keep a margin of their own, so a lifted first card is never cut.
        Spacer(Modifier.width(KeysGap - ResultInset))
        Box(Modifier.weight(1f).fillMaxHeight()) {
            // What was picked stays, stepped back, until there is something to go to: it holds the focus.
            val showing: Any = s.results ?: if (s.loading && !picked) "loading" else "start"
            val waiting = animateFloatAsState(if (picked && s.loading) 0.4f else 1f, tween(LocalFx.current.fadeInMs), label = "waiting")
            FadeThrough(showing, Modifier.fillMaxSize()) { now ->
                when (now) {
                    "start" -> Box(Modifier.padding(start = ResultInset).litBy { waiting.value }) { StartPane(model, s, onPick = { picked = true }) { behind = it } }
                    "loading" -> Text("Searching…", style = H.body.copy(color = H.dim), modifier = Modifier.padding(start = ResultInset, top = 4.dp).arrive("loading", 1))
                    else -> {
                        val found = now as Found
                        val rows = found.rows
                        if (found.failed) {
                            EmptyNote(Icons.Outlined.Search, "Search can't be reached right now", "Check the connection, then change a letter to try again.", Modifier.padding(top = 60.dp))
                        } else if (rows.isEmpty()) {
                            EmptyNote(Icons.Outlined.Search, "Nothing found", "No film or series matches “${s.query.trim()}”. Try fewer letters.", Modifier.padding(top = 60.dp))
                        } else {
                            ResultGrid(model, rows, spot, first, onKeep = s::keep) { behind = it }
                        }
                    }
                }
            }
        }
    }
}

/**
 * What was found, as Netflix sets results beside its keys: a grid of posters under each kind's
 * name, moving a whole line at a time. The line in focus always rests on the same line, with its
 * kind's name over it, and what has gone above fades out, so nothing stops half cut.
 */
@OptIn(ExperimentalTvMaterial3Api::class, androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
private fun ResultGrid(model: AppModel, rows: List<Row>, spot: Spot, first: FocusRequester, onKeep: () -> Unit, onBehind: (String?) -> Unit) {
    val screen = androidx.compose.ui.platform.LocalConfiguration.current
    val room = screen.screenWidthDp - PageEdge.value - KeysWidth.value - KeysGap.value - Gutter.value
    val width = ((room - CardGap.value * (RESULTS_ACROSS - 1)) / RESULTS_ACROSS).dp
    val rest = with(androidx.compose.ui.platform.LocalDensity.current) { ResultRest.toPx() }
    val scroll = remember(rest) {
        object : androidx.compose.foundation.gestures.BringIntoViewSpec {
            override fun calculateScrollDistance(offset: Float, size: Float, containerSize: Float): Float = offset - rest
        }
    }
    androidx.compose.runtime.CompositionLocalProvider(androidx.compose.foundation.gestures.LocalBringIntoViewSpec provides scroll) {
        // Opened again on a result left before, it opens scrolled to that result's line.
        val list = androidx.compose.foundation.lazy.rememberLazyListState(remember { lineOf(rows, spot.target) })
        LazyColumn(Modifier.fillMaxSize(), state = list, contentPadding = PaddingValues(bottom = (screen.screenHeightDp * 0.5f).dp)) {
            rows.forEachIndexed { ri, row ->
                val lines = row.items.chunked(RESULTS_ACROSS)
                item(key = "head/${row.title}") {
                    Text(
                        row.title, style = H.headline.copy(color = H.text.copy(alpha = 0.8f)),
                        // Its height sets the first line on the line every focused line comes to.
                        modifier = Modifier.fadeAbove(gone = -0.05f, whole = 0f).arrive(rows, ri).padding(start = ResultInset, bottom = 15.dp),
                    )
                }
                items(lines.size, key = { "${row.title}/line$it" }) { i ->
                    Row(
                        Modifier.fadeAbove(gone = -0.02f, whole = 0.04f).arrive(rows, ri + i).padding(start = ResultInset, end = Gutter, top = 12.dp, bottom = 14.dp),
                        horizontalArrangement = Arrangement.spacedBy(CardGap),
                    ) {
                        lines[i].forEach { m ->
                            val key = "${row.title}/${m.id}"
                            PreviewCard(m, width, spot.modifier(key, first).holdMenu(model) { posterMenu(model, m, it) }, onFocus = { spot.left(key); onBehind(m.background ?: backdropOf(m.id)) }) {
                                onKeep()
                                model.openDetail(Screen.Detail(m.type, m.id, m.name, m.poster))
                            }
                        }
                    }
                }
            }
        }
    }
}

/** Where the line holding `key` ("section/id") is in the grid, counting each section's name as a line; the top without it. */
internal fun lineOf(rows: List<Row>, key: String?, across: Int = RESULTS_ACROSS): Int {
    var line = 0
    for (row in rows) {
        val i = row.items.indexOfFirst { "${row.title}/${it.id}" == key }
        // The first line opens with its section's name over it.
        if (i >= 0) return if (i < across) line else line + 1 + i / across
        line += 1 + (row.items.size + across - 1) / across
    }
    return 0
}

/** A key, remembered as what was in focus last like any card, so the sidebar gives the focus back to it. */
private fun Spot.key(key: String, first: FocusRequester): Modifier = modifier(key, first).onFocusChanged { if (it.isFocused) left(key) }

/** The query as typed, with a blinking caret after it, over a rule that lights while typing; a hint while it is empty. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun QueryLine(query: String) {
    val blink by androidx.compose.animation.core.rememberInfiniteTransition(label = "caret").animateFloat(
        1f, 0f, androidx.compose.animation.core.infiniteRepeatable(tween(530, easing = androidx.compose.animation.core.FastOutLinearInEasing), androidx.compose.animation.core.RepeatMode.Reverse), label = "caretA",
    )
    val lit = animateFloatAsState(if (query.isEmpty()) 0f else 1f, tween(LocalFx.current.liftMs + 100), label = "rule")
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
            Box(Modifier.fillMaxSize().drawBehind { drawRect(H.light.copy(alpha = 0.8f), size = size.copy(width = size.width * lit.value)) })
        }
    }
}

/**
 * A recent search or a genre: as light as the keyboard's keys at rest (faint glass, words in
 * a regular weight), so the start pane doesn't outweigh the keys; focus fills it white and lifts
 * it as it does any control. A recent search carries a small clock, to say it is one.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun SearchChip(label: String, icon: androidx.compose.ui.graphics.vector.ImageVector? = null, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val fill = androidx.compose.animation.animateColorAsState(if (focused) H.light else Color.White.copy(alpha = 0.07f), tween(fx.liftMs), label = "chipFill")
    val ink = if (focused) H.onLight else H.text.copy(alpha = 0.86f)
    Row(
        Modifier
            .controlLift(focused, by = 0.5f)
            .roundFill(fill)
            .onFocusChanged { focused = it.isFocused }
            .clickable(interactionSource = null, indication = null, onClick = onClick)
            .padding(start = if (icon != null) 14.dp else 20.dp, end = 20.dp, top = 9.dp, bottom = 9.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) {
            androidx.compose.foundation.Image(icon, null, Modifier.size(17.dp), colorFilter = androidx.compose.ui.graphics.ColorFilter.tint(ink.copy(alpha = if (focused) 0.7f else 0.5f)))
            Spacer(Modifier.width(7.dp))
        }
        Text(label, style = H.body.copy(color = ink, fontSize = 16.sp_()), maxLines = 1)
    }
}

/** Before a search: the profile's recent searches, then genres to browse, as on the Mac. */
@OptIn(ExperimentalTvMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
private fun StartPane(model: AppModel, s: SearchState, onPick: () -> Unit, onBehind: (String?) -> Unit) {
    Column(Modifier.fillMaxSize().verticalScroll(androidx.compose.foundation.rememberScrollState())) {
        if (s.recent.isNotEmpty()) {
            Text("Recent searches", style = H.label.copy(fontSize = 19.sp_()))
            Spacer(Modifier.height(12.dp))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                s.recent.forEach { q -> SearchChip(q, androidx.compose.material.icons.Icons.Outlined.History) { onPick(); s.set(q) } }
            }
            Spacer(Modifier.height(30.dp))
        }
        Text("Browse by genre", style = H.label.copy(fontSize = 19.sp_()))
        Spacer(Modifier.height(12.dp))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            PLACE_GENRES.forEach { g -> SearchChip(g) { onPick(); s.browse(g) } }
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

/** One key of the grid: quiet glass until focused, then filled light and lifted off the grid. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun KeyCap(label: String, icon: ImageVector?, width: Dp, modifier: Modifier, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val fill = androidx.compose.animation.animateColorAsState(if (focused) H.light else Color.White.copy(alpha = 0.07f), tween(fx.liftMs), label = "keyFill")
    val ink = if (focused) H.onLight else H.text
    Box(
        modifier
            .width(width).height(KeySize)
            // A wide key lifts by less, so every key rises the same few pixels.
            .controlLift(focused, by = if (width > KeySize * 1.5f) 0.35f else 1.2f)
            .roundFill(fill, 9.dp)
            .onFocusChanged { focused = it.isFocused }
            .clickable(interactionSource = null, indication = null, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        if (icon != null) Image(icon, null, Modifier.size(22.dp), colorFilter = ColorFilter.tint(ink))
        else Text(label, style = H.label.copy(color = ink, fontSize = 18.sp_()))
    }
}
