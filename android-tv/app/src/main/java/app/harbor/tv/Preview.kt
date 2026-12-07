package app.harbor.tv

import android.os.SystemClock
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.layout.layout
import androidx.compose.ui.unit.Constraints
import kotlin.math.roundToInt
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import coil.compose.AsyncImage
import coil.request.ImageRequest
import coil.transform.RoundedCornersTransformation
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * The Mac's card previews (`lib/card-preview/policy.ts`): a poster the focus rests on opens wide
 * in place onto the title's picture, with its trailer where the tier plays them. Resting is long,
 * so moving along a row opens nothing; once one has been open the next opens sooner.
 */
object Previews {
    /** How long focus rests on a card before the first preview opens (`PREVIEW_REST_MS`). */
    private const val REST_MS = 3_000L
    /** The wait on the next card while a preview is, or has just been, open (`PREVIEW_HANDOFF_MS`). */
    private const val HANDOFF_MS = 1_000L
    /** How long after a preview closes the next card still counts as the next (`PREVIEW_WARM_MS`). */
    private const val WARM_MS = 1_200L
    /** When the trailer is looked up, well before the card opens (`PREVIEW_LOOKUP_MS`). */
    const val LOOKUP_MS = 300L

    /** A card's trailer is on screen: the hero's own waits for it, as on the Mac. */
    var playing by mutableStateOf(false)
    private var lastOpenAt = Long.MIN_VALUE / 2

    fun touch() { lastOpenAt = SystemClock.uptimeMillis() }
    fun waitMs(): Long = if (SystemClock.uptimeMillis() - lastOpenAt <= WARM_MS) HANDOFF_MS else REST_MS
}

/**
 * A title's poster in a row. Resting on it no longer opens it in place: the page's stage shows the
 * title's picture and trailer behind everything, as the Apple TV app does. `label`: its name under it.
 */
@Composable
internal fun PreviewCard(meta: Meta, width: Dp, modifier: Modifier, label: Boolean = true, onFocus: () -> Unit, onClick: () -> Unit) =
    PosterTile(meta.name, meta.poster, width, modifier, label = label, sub = if (label) meta.releaseInfo else null, onFocus = onFocus, onClick = onClick)
