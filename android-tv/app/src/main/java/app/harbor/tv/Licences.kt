package app.harbor.tv

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.Image
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.layout.size
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import kotlinx.coroutines.launch

/** Written into the APK's assets by the build (LicenceNotices in app/build.gradle.kts). */
private const val DIR = "licences"

/**
 * Settings > Licences: the terms the app is distributed under and the licences of what is in it.
 * The documents are listed on the left and the focused one is shown on the right. Right (or OK)
 * moves into the text, where Up and Down read through it; Left comes back.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun LicencesScreen() {
    val assets = LocalContext.current.assets
    val files = remember { assets.list(DIR).orEmpty().sorted() }
    var shown by remember { mutableStateOf(files.firstOrNull().orEmpty()) }
    var reading by remember { mutableStateOf(false) }
    val rows = remember { files.associateWith { FocusRequester() } }
    val focus = LocalFocusManager.current
    Row(Modifier.fillMaxSize().padding(start = PageEdge, end = Gutter)) {
        LazyColumn(
            Modifier.width(250.dp).fillMaxHeight(),
            contentPadding = PaddingValues(top = 36.dp, bottom = 36.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            item { Text("Licences", style = H.title.copy(fontSize = 28.sp_()), modifier = Modifier.padding(start = 14.dp, bottom = 14.dp)) }
            items(files, key = { it }) { file ->
                DocumentRow(
                    title(file), kept = reading && file == shown,
                    Modifier.focusRequester(rows.getValue(file)),
                    onFocus = { shown = file },
                ) { focus.moveFocus(FocusDirection.Right) }
            }
        }
        SoftSwap(shown, Modifier.weight(1f).fillMaxHeight().padding(start = 28.dp, top = 36.dp, bottom = 36.dp)) { file ->
            val paragraphs = remember(file) {
                if (file.isEmpty()) emptyList()
                else assets.open("$DIR/$file").bufferedReader().use { it.readText() }.split(Regex("\\n[ \\t\\f]*\\n")).filter { it.isNotBlank() }
            }
            // Keyed, so each document opens at its beginning.
            key(file) { DocumentText(paragraphs, tmdbLogo = file.startsWith("00 "), onLeft = { rows[file]?.requestFocus() }) { reading = it } }
        }
    }
    LaunchedEffect(Unit) { runCatching { rows[shown]?.requestFocus() } }
}

/** "03 GNU GPL 2.0, Classpath Exception.txt" is listed without its order number and ending. */
private fun title(file: String) = file.substringAfter(' ').removeSuffix(".txt")

/** A document's name; it fills light in focus, and stays marked while its text is being read. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun DocumentRow(name: String, kept: Boolean, modifier: Modifier, onFocus: () -> Unit, onClick: () -> Unit) {
    val fx = LocalFx.current
    var focused by remember { mutableStateOf(false) }
    val lift by animateFloatAsState(if (focused) 1.03f else 1f, tween(fx.liftMs), label = "documentLift")
    val fill by animateColorAsState(if (focused) H.light else if (kept) H.surfaceHi else Color.Transparent, tween(fx.liftMs), label = "documentFill")
    Text(
        name,
        modifier.fillMaxWidth()
            .onFocusChanged { focused = it.isFocused; if (it.isFocused) onFocus() }
            .graphicsLayer { scaleX = lift; scaleY = lift }
            .background(fill, RoundedCornerShape(12.dp))
            .clickable(interactionSource = null, indication = null, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 10.dp),
        style = H.label.copy(color = if (focused) H.onLight else H.text),
    )
}

/** One document, read a stretch at a time with Up and Down. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun DocumentText(paragraphs: List<String>, tmdbLogo: Boolean, onLeft: () -> Unit, onReading: (Boolean) -> Unit) {
    val state = rememberLazyListState()
    val scope = rememberCoroutineScope()
    val fx = LocalFx.current
    var focused by remember { mutableStateOf(false) }
    val fill by animateColorAsState(if (focused) H.surfaceHi else H.surface, tween(fx.liftMs), label = "textFill")
    LazyColumn(
        Modifier.fillMaxSize()
            .background(fill, RoundedCornerShape(18.dp))
            .onFocusChanged { focused = it.isFocused; onReading(it.isFocused) }
            .onPreviewKeyEvent { event ->
                // Left goes back to this document's name, not to whichever row is level with it.
                val way = when (event.key) { Key.DirectionDown -> 1f; Key.DirectionUp -> -1f; Key.DirectionLeft -> 0f; else -> return@onPreviewKeyEvent false }
                if (event.type == KeyEventType.KeyDown) {
                    if (way == 0f) onLeft() else scope.launch { state.animateScrollBy(way * state.layoutInfo.viewportSize.height * 0.6f) }
                }
                true
            }
            .focusable(),
        state = state,
        contentPadding = PaddingValues(horizontal = 26.dp, vertical = 22.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        items(paragraphs) { Text(it, style = H.body.copy(color = H.text.copy(alpha = if (focused) 0.92f else 0.7f))) }
        // The first document ends with TMDB's notice, which they ask to be shown with their logo.
        if (tmdbLogo) item {
            Image(painterResource(R.drawable.tmdb_logo), contentDescription = "TMDB", Modifier.size(72.dp).clip(RoundedCornerShape(14.dp)))
        }
    }
}
