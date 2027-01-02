package app.harbor.phone.look

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.Dp
import app.harbor.core.data.Award
import coil.compose.AsyncImage

/** An award's own mark inside a wreath of its colour, as the Mac draws it; an anime ceremony has its own logo. */
@Composable
fun AwardMark(award: Award, size: Dp, modifier: Modifier = Modifier) = Box(modifier.size(size, size * 0.841f), Alignment.Center) {
    val logo = "file:///android_asset/Lists/awards/${award.logo}"
    // Kobe's logo is black lettering.
    if (award.isAnime) AsyncImage(logo, null, Modifier.fillMaxSize(), contentScale = ContentScale.Fit, colorFilter = if (award.type == "animation_kobe") ColorFilter.tint(Theme.ink) else null)
    else {
        AsyncImage("file:///android_asset/Lists/laurel.svg", null, Modifier.fillMaxSize(), contentScale = ContentScale.FillBounds, colorFilter = ColorFilter.tint(cssColor(award.tint)))
        AsyncImage(logo, null, Modifier.offset(y = size * -0.07f).size(size * 0.44f, size * 0.46f), contentScale = ContentScale.Fit)
    }
}
