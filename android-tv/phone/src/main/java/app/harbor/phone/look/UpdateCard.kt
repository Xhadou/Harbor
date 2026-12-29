package app.harbor.phone.look

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import app.harbor.core.base.tr
import app.harbor.phone.base.LocalCardDesk
import app.harbor.phone.base.megabytes
import app.harbor.tv.AppModel
import app.harbor.tv.TvRelease
import app.harbor.tv.UpdateStatus

/** A newer version, where the model has found one: at the top of a page. A child isn't asked. */
@Composable
fun UpdateCard(app: AppModel, modifier: Modifier = Modifier) {
    // Back from Android's page that allows installs, the update goes on.
    LifecycleResumeEffect(app) { app.backFromInstallPage(); onPauseOrDispose { } }
    val release = app.update ?: return
    if (LocalCardDesk.current.kid) return
    AnimatedVisibility(!app.updateLeaving, modifier, fadeIn() + expandVertically(), fadeOut(Motion.close.spec()) + shrinkVertically()) {
        UpdateCard(release, app.updateStatus, app::updatePressed, app::updateLater)
    }
}

/** The card itself: what is new, how far the update is, and what can be done. */
@Composable
fun UpdateCard(release: TvRelease, status: UpdateStatus, update: () -> Unit, later: () -> Unit, modifier: Modifier = Modifier) {
    val busy = status is UpdateStatus.Downloading || status is UpdateStatus.Installing
    Column(
        modifier.padding(horizontal = Theme.inset).fillMaxWidth().background(Theme.surface, Theme.cardShape).padding(16.dp),
        Arrangement.spacedBy(8.dp),
    ) {
        Column(Modifier.semantics(mergeDescendants = true) { heading() }) {
            Text(tr("update.available"), style = Type.headline)
            Text(tr("update.harborVersion", "version" to release.version), color = Theme.inkMuted, style = Type.subheadline)
        }
        release.notes.forEach { Text("• $it", color = Theme.inkMuted, style = Type.footnote) }
        val said = when (status) {
            is UpdateStatus.Downloading -> tr("update.downloading") + " · " + tr("update.of", "downloaded" to megabytes(status.done), "total" to megabytes(status.total))
            UpdateStatus.Installing -> tr("update.installing")
            is UpdateStatus.NeedsPermission ->
                if (status.refused) tr("Android doesn't allow Harbor to install apps yet.") else tr("Allow Harbor to install apps, then come back.")
            // The shared updater's own sentences are in the tables; Android's reason comes in its own words.
            is UpdateStatus.Failed -> tr(status.message)
            UpdateStatus.Idle -> null
        }
        if (said != null) Text(said, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, if (status is UpdateStatus.Failed) Theme.danger else Theme.ink, style = Type.footnote)
        if (status is UpdateStatus.Downloading && status.total > 0) {
            Box(Modifier.fillMaxWidth().height(4.dp).clip(pill).background(Color.White.copy(alpha = 0.16f))) {
                Box(Modifier.fillMaxWidth((status.done.toFloat() / status.total).coerceIn(0f, 1f)).fillMaxHeight().background(Color.White))
            }
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp), itemVerticalAlignment = Alignment.CenterVertically) {
            val words = when {
                status !is UpdateStatus.Failed -> tr("update.download")
                status.byHand -> tr("Open in browser")
                else -> tr("Try again")
            }
            MainButton(words, wide = false, busy = busy, go = update)
            if (!busy) WordButton(tr("update.later"), go = later)
        }
    }
}
