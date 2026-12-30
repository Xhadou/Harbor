package app.harbor.phone.pages.player

import android.graphics.Bitmap
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import app.harbor.phone.look.backdrop
import app.harbor.phone.player.FilmModel
import coil.compose.AsyncImage

/**
 * A picture of the film over the timeline: it fills its box whatever its shape. Until there is any, [behind] stands
 * there. Both only lie in the box, so neither can stretch it or move the other.
 */
@Composable
internal fun FilmBox(image: Bitmap?, size: DpSize, corner: Dp, modifier: Modifier = Modifier, behind: @Composable () -> Unit) {
    Box(modifier.size(size).clip(RoundedCornerShape(corner)).background(Color.Black)) {
        Box(Modifier.fillMaxSize().alpha(0.6f)) { behind() }
        AnimatedVisibility(image != null, enter = fadeIn(tween(200)), exit = fadeOut(tween(200))) {
            if (image != null) Image(image.asImageBitmap(), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        }
    }
}

/**
 * The film where the finger is, over the line; the nearest picture there is until that one comes, and before there is
 * any the title's own: it is never empty.
 */
@Composable
internal fun LinePicture(film: FilmModel, at: Long) {
    val title = film.request.title
    FilmBox(film.pictures.near(at), DpSize(196.dp, 110.dp), 14.dp, Modifier.clearAndSetSemantics {}.shadow(14.dp, RoundedCornerShape(14.dp))) {
        AsyncImage(title.backdrop ?: title.poster, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
    }
}
