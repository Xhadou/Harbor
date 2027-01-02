package app.harbor.tv

import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Dp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private const val LOOKUP_MS = 400L
private const val REST_MS = 1_000L

/** Only feature shelves have a preview. The poster stays in place while the stage plays it. */
@Composable
internal fun PreviewCard(meta: Meta, width: Dp, modifier: Modifier, label: Boolean = true, shelf: Spot? = null, onFocus: () -> Unit, onClick: () -> Unit) {
    val preview = shelf?.takeIf { meta.background != null || backdropOf(meta.imdb_id ?: meta.id) != null }
    PosterTile(
        meta.name, meta.poster, width, modifier, label = label, sub = if (label) meta.releaseInfo else null,
        preview = if (preview != null) ({ ShelfPreview(meta, preview) }) else null,
        onFocus = onFocus, onClick = onClick,
    )
}

@Composable
private fun ShelfPreview(meta: Meta, shelf: Spot) {
    if (LocalOffstage.current || Trailers.mode == TrailerMode.Off) return
    val height = LocalFx.current.trailerHeight
    LaunchedEffect(shelf, meta.id, height) {
        delay(LOOKUP_MS)
        launch { Trailers.warm(meta, height) }
        delay(REST_MS - LOOKUP_MS)
        shelf.previewId = meta.id
    }
    DisposableEffect(shelf, meta.id) {
        onDispose { if (shelf.previewId == meta.id) shelf.previewId = null }
    }
}
