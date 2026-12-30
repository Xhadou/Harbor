package app.harbor.phone.look

import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp

/** The page's main button where holding it offers more. */
@Composable
fun HeldButton(words: String, symbol: String, items: () -> List<MenuItem>, modifier: Modifier = Modifier, busy: Boolean = false, go: () -> Unit) {
    val source = remember { MutableInteractionSource() }
    Box(
        modifier.fillMaxWidth().sinks(source).holdMenu(source, enabled = !busy, items = items, go = go).heightIn(min = 50.dp)
            .background(Color.White, pill).padding(horizontal = 30.dp, vertical = 4.dp),
        Alignment.Center,
    ) {
        Row(Modifier.alpha(if (busy) 0f else 1f), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            Symbol(symbol, size = 22.dp, tint = Color.Black)
            Fit(words, Type.headline, color = Color.Black, lines = if (bigText) 2 else 1, align = TextAlign.Center)
        }
        if (busy) Working(color = Color.Black)
    }
}
