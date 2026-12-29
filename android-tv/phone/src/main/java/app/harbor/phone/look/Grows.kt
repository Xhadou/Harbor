package app.harbor.phone.look

import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Dp

/** How a page grows out of a card; the tabs' pages supply it. */
interface Grows { @Composable fun card(modifier: Modifier, key: String, corner: Dp): Modifier }

val LocalGrows = staticCompositionLocalOf<Grows?> { null }

/** The page this card opens grows out of it, and shrinks back into it. `key` is what `Way.open(…, from)` is given. */
@Composable
fun Modifier.growsPage(key: String, corner: Dp = Theme.poster): Modifier = LocalGrows.current?.card(this, key, corner) ?: this
