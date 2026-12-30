package app.harbor.tv

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import app.harbor.core.base.tr
import app.harbor.core.usage.PartRing
import app.harbor.core.usage.UsageBook
import kotlinx.coroutines.delay

/** The ways to both pages, among This TV's rows. */
@Composable
internal fun RoomRows(nav: SettingsNav) {
    val app = LocalContext.current.applicationContext as TvApp
    val size = sizes()
    PageRow(tr("Storage"), tr("{size} still free", "size" to size(app.storage.free)), null, nav, SettingsStep("storage", tr("Storage")), key = "storage")
    PageRow(
        tr("Data usage"), tr("This month"), size(app.usage.book.sum(UsageBook.Period.month, app.usage.today).total), nav,
        SettingsStep("usage", tr("Data usage")), key = "usage", on = periodKey(UsageView.period),
    )
}

/** What Harbor keeps on this TV, and what of it can go. */
@Composable
internal fun StoragePage(model: AppModel) {
    val desk = (LocalContext.current.applicationContext as TvApp).storage
    val size = sizes()
    var ticked by remember { mutableStateOf(StoragePart.caches) }
    var said by remember { mutableStateOf<String?>(null) }
    val updating = model.updateStatus != UpdateStatus.Idle
    LaunchedEffect(updating) { desk.measure(updating) }
    LaunchedEffect(said) { if (said != null) { delay(5_000); said = null } }
    val sizes = desk.sizes
    fun amount(p: StoragePart) = sizes?.of?.get(p) ?: 0
    fun told(p: StoragePart) = if (sizes == null) "" else size(amount(p))

    Column(Modifier.endsHere(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        RingBeside({
            PartsRing(
                listOf(
                    RingPart(Color(PartRing.PICTURES), amount(StoragePart.Pictures), StoragePart.Pictures in ticked),
                    RingPart(Color(PartRing.LISTS), amount(StoragePart.Lists), StoragePart.Lists in ticked),
                    RingPart(Color(PartRing.TEMPORARY), amount(StoragePart.Temporary), StoragePart.Temporary in ticked),
                    RingPart(Color(PartRing.SETTINGS), amount(StoragePart.Settings), false),
                ),
                sizes?.let { size(it.total) }.orEmpty(), sizes?.let { tr("{size} still free", "size" to size(it.free)) },
            )
        }) {
            @Composable
            fun part(p: StoragePart, colour: Long, words: String) =
                PartRow(Color(colour), words, told(p), key = p.name, ticked = p in ticked) { ticked = if (p in ticked) ticked - p else ticked + p }
            part(StoragePart.Pictures, PartRing.PICTURES, tr("Pictures"))
            part(StoragePart.Lists, PartRing.LISTS, tr("Lists and pages"))
            part(StoragePart.Temporary, PartRing.TEMPORARY, tr("Temporary files"))
            PartRow(Color(PartRing.SETTINGS), tr("Settings are always kept"), told(StoragePart.Settings), room = true)
        }
        val goes = ticked.sumOf(::amount)
        ClearButton(if (goes > 0) tr("Clear {size}", "size" to size(goes)) else tr("Clear"), enabled = goes > 0 && !desk.clearing) {
            desk.clear(ticked, updating) { ok -> said = if (ok) tr("Cleared") else tr("Could not clear this cache. Try again.") }
        }
        Box(Modifier.semantics { liveRegion = LiveRegionMode.Polite }) {
            SoftSwap(said ?: tr("Posters and lists are fetched again as you browse.")) { SettingsNote(it) }
        }
    }
}

/**
 * The page's one button. It keeps the focus while there is nothing to clear, or the remote would
 * fall out of the page the moment it did its work.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun ClearButton(label: String, enabled: Boolean, onClick: () -> Unit) {
    val fx = LocalFx.current
    var focused by remember { mutableStateOf(false) }
    val fill = animateColorAsState(if (focused) H.light.copy(alpha = if (enabled) 1f else 0.5f) else H.glass.copy(alpha = if (enabled) 0.2f else 0.08f), tween(fx.liftMs), label = "clearFill")
    Box(
        Modifier.fillMaxWidth().padding(start = 20.dp)
            .settingsSpot("clear")
            .controlLift(focused, by = 0.25f)
            .roundFill(fill, 14.dp)
            .onFocusChanged { focused = it.isFocused }
            .semantics { if (!enabled) disabled() }
            .clickable(interactionSource = null, indication = null, role = Role.Button) { if (enabled) onClick() }
            .padding(horizontal = 20.dp, vertical = 14.dp),
        contentAlignment = Alignment.Center,
    ) {
        val ink = if (focused) H.onLight else if (enabled) H.text else H.faint
        SoftSwap(label) { Text(it, style = H.label.copy(color = ink, fontSize = 17.sp_()), maxLines = 1) }
    }
}
