package app.harbor.phone.look

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.harbor.core.browse.StreamingService
import coil.compose.AsyncImagePainter
import coil.compose.rememberAsyncImagePainter
import coil.request.ImageRequest
import kotlin.math.sqrt

/**
 * A service's own mark in white; its name where there is none. [height]: how tall a word like Netflix'
 * stands. Marks of another shape take the same room for the eye, within [width].
 */
@Composable
fun ServiceMark(service: StreamingService, width: Dp, height: Dp = 25.dp, side: Alignment = Alignment.Center) {
    val context = LocalContext.current
    val painter = rememberAsyncImagePainter(
        remember(service.key) { ImageRequest.Builder(context).data("file:///android_asset/Lists/services/${service.logo}").size(720, 240).build() },
    )
    val state = painter.state
    if (state is AsyncImagePainter.State.Error) return Fit(service.name, Type.headline, lines = 2)
    val drawn = (state as? AsyncImagePainter.State.Success)?.result?.drawable
    val shape = if (drawn != null && drawn.intrinsicHeight > 0) drawn.intrinsicWidth.toFloat() / drawn.intrinsicHeight else 3.7f
    val wide = minOf(height * sqrt(3.7f * shape), width)
    // The painter asks for the picture only once it is drawn: it takes its room from the first frame.
    Image(painter, null, Modifier.size(wide, wide / shape).semantics { contentDescription = service.name }, side, ContentScale.Fit, colorFilter = ColorFilter.tint(Theme.ink))
}
