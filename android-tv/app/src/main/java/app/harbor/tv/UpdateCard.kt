package app.harbor.tv

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import java.util.Locale

/**
 * The Mac's update card, made a strip for the TV: what changed on the left, Update or Later on the right.
 * It takes its place in the layout below everything else, so it never covers a control, and it opens and
 * closes the same way. Android's own installer confirms the install.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun UpdateCard(model: AppModel, leaveFocus: () -> Unit, modifier: Modifier = Modifier) {
    AnimatedVisibility(
        visible = model.update != null && !model.updateLeaving,
        enter = fadeIn(tween(260)) + expandVertically(tween(260)),
        exit = fadeOut(tween(260)) + shrinkVertically(tween(260)),
        modifier = modifier,
    ) {
        val r = model.update ?: return@AnimatedVisibility
        val status = model.updateStatus
        // background(shape) draws a rounded rect; no clip, which the Mali-470 pays for.
        Row(
            Modifier.widthIn(max = 820.dp).background(H.surface, RoundedCornerShape(16.dp)).padding(horizontal = 22.dp, vertical = 16.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(Modifier.weight(1f, fill = false).padding(end = 20.dp)) {
                Text(
                    when (status) {
                        is UpdateStatus.Downloading -> "Downloading update"
                        UpdateStatus.Installing -> "Installing update"
                        is UpdateStatus.Failed -> "Update didn't finish"
                        else -> "Update available"
                    } + "  ·  Harbor for TV ${model.version} → ${r.version}",
                    style = H.label,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Spacer(Modifier.height(4.dp))
                val line = when (status) {
                    is UpdateStatus.Failed -> status.message
                    UpdateStatus.Installing -> "Android will ask you to confirm."
                    is UpdateStatus.NeedsPermission -> needsPermission(status)
                    else -> r.notes.joinToString("  ·  ")
                }
                if (line.isNotEmpty()) Text(
                    line,
                    style = H.body.copy(color = if (status is UpdateStatus.Failed) Color(0xFFFF8A80) else H.dim),
                    maxLines = if (status is UpdateStatus.Failed) 3 else 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            // The first button stays the same node in every state, so focus on it survives the download.
            val busy = status is UpdateStatus.Downloading || status == UpdateStatus.Installing
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                FocusButton(
                    when (status) {
                        is UpdateStatus.Downloading -> progress(status.done, status.total)
                        UpdateStatus.Installing -> "Installing…"
                        is UpdateStatus.Failed -> if (status.byHand) "Open browser" else "Try again"
                        else -> "Update"
                    },
                ) { if (!busy) model.updatePressed() }
                // Focus moves to a safe place the screen picks before the card goes: never nowhere, and
                // never onto a neighbour like "Sign out" where one more OK does something drastic.
                if (!busy) FocusButton("Later") { leaveFocus(); model.updateLater() }
            }
        }
    }
}

/** On the way to being allowed to install, on the card and in Settings. */
internal fun needsPermission(status: UpdateStatus.NeedsPermission) =
    if (status.refused) "Harbor still isn't allowed to install apps. Press Update to go on: the TV may ask you about it."
    else "Allow Harbor to install apps on the page that opened, then come back."

private fun progress(done: Long, total: Long): String {
    fun mb(b: Long) = String.format(Locale.US, "%.1f", b / 1_048_576.0)
    return if (total > 0) "${mb(done)} of ${mb(total)} MB" else "${mb(done)} MB"
}
