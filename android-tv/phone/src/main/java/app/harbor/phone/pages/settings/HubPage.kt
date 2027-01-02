package app.harbor.phone.pages.settings

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.Hyphens
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.phone.base.LocalWay
import app.harbor.phone.look.*
import app.harbor.phone.look.UpdateCard
import app.harbor.tv.AppModel

private val between = 10.dp
private val corner = RoundedCornerShape(18.dp)

/** The first page of Settings: who is on, three shortcuts, and the rest as tiles (the iPhone's `HubPage`). */
@Composable
internal fun HubPage(catalog: SettingsCatalog, app: AppModel, stremio: Boolean, scroll: ScrollState = rememberScrollState(), search: () -> Unit) {
    val me = app.active ?: return
    val nav = LocalSettingsNav.current
    val way = LocalWay.current
    val columns = SettingsHub.columns(LocalConfiguration.current.screenWidthDp, bigText)
    val colour = cssColor(me.color)
    Box(Modifier.fillMaxSize()) {
        Column(
            Modifier.fillMaxSize().verticalScroll(scroll).navigationBarsPadding().padding(bottom = LocalBarRoom.current + 32.dp),
        ) {
            // The profile's colour, from the screen's top edge, scrolling away with what it is behind.
            val glow = Modifier.drawBehind {
                drawRect(Brush.radialGradient(listOf(colour.copy(alpha = 0.55f), Color.Transparent), center = Offset(size.width / 2, 0f), radius = 330.dp.toPx()))
            }
            Column(Modifier.fillMaxWidth().then(glow).statusBarsPadding().padding(top = 8.dp).padding(horizontal = 20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Column(Modifier.padding(top = 28.dp).press(to = 0.98f) { nav.push(Stop.Profile(me.syncId)) }, horizontalAlignment = Alignment.CenterHorizontally) {
                    Face(me, size = 92.dp)
                    Text(me.name, Modifier.padding(top = 10.dp), style = Type.title2.bold, textAlign = TextAlign.Center)
                    app.harbor.username?.let { Text("\u200E@" + it.lowercase(), color = Theme.inkMuted, style = Type.footnote) }
                }
                GlassButton(tr("Switch profile"), Modifier.padding(top = 12.dp, bottom = 20.dp), symbol = "arrow.left.arrow.right") { way.settings = null; app.switchProfile() }
                // Side by side their names don't fit at the largest sizes.
                if (bigText) Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(between)) { SettingsHub.shortcuts.forEach { Shortcut(catalog, it, Modifier.fillMaxWidth()) } }
                else Row(Modifier.fillMaxWidth().height(IntrinsicSize.Max), Arrangement.spacedBy(between)) { SettingsHub.shortcuts.forEach { Shortcut(catalog, it, Modifier.weight(1f).fillMaxHeight()) } }
            }
            UpdateCard(app, Modifier.padding(top = 10.dp))
            ReminderLines()
            Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp), Arrangement.spacedBy(between)) {
                SettingsHub.groups(stremio).forEach { group ->
                    Text(tr(group.title), Modifier.padding(top = 14.dp, bottom = 2.dp).semantics { heading() }, style = Type.title3.bold)
                    SettingsHub.rows(group.ids, columns).forEach { row ->
                        Row(Modifier.fillMaxWidth().height(IntrinsicSize.Max), Arrangement.spacedBy(between)) {
                            row.forEach { id -> Tile(catalog, id, SettingsHub.now(id, app.phoneSettings, catalog.facts, app.harbor.username, app.version), Modifier.weight(1f).fillMaxHeight()) }
                        }
                    }
                }
            }
        }
        // Once scrolled, the page fades out under the buttons and the status bar.
        Box(
            Modifier.fillMaxWidth().graphicsLayer { alpha = (scroll.value / 48.dp.toPx()).coerceIn(0f, 1f) }
                .background(Brush.verticalGradient(0f to Color.Black, 0.6f to Color.Black.copy(alpha = 0.85f), 1f to Color.Transparent))
                .statusBarsPadding().height(72.dp),
        )
        Row(Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = 16.dp, vertical = 8.dp), Arrangement.SpaceBetween) {
            RoundButton("chevron.backward", tr("Back"), size = 44.dp) { way.settings = null }
            RoundButton("magnifyingglass", tr("Search settings"), size = 44.dp, go = search)
        }
    }
}

@Composable
private fun Shortcut(catalog: SettingsCatalog, id: String, modifier: Modifier) {
    val page = catalog.page(id) ?: return
    val nav = LocalSettingsNav.current
    Column(
        modifier.press { nav.push(Stop.Page(id)) }.clip(corner).background(Theme.surface).padding(horizontal = 4.dp, vertical = 14.dp),
        Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally,
    ) {
        Symbol(page.symbol, size = 26.dp)
        Text(tr(page.label), style = Type.footnote.medium.copy(hyphens = Hyphens.Auto), textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
        if (id == "trackers") trackersConnected()?.let {
            Text(it, color = Theme.inkMuted, style = Type.caption2, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
    }
}

@Composable
private fun Tile(catalog: SettingsCatalog, id: String, now: String?, modifier: Modifier) {
    val page = catalog.page(id) ?: return
    val nav = LocalSettingsNav.current
    val alone = bigText
    Column(modifier.press(to = 0.98f) { nav.push(Stop.Page(id)) }.clip(corner).background(Theme.surface).padding(14.dp), Arrangement.spacedBy(3.dp)) {
        Symbol(page.symbol, Modifier.padding(bottom = 10.dp), size = 26.dp)
        Text(tr(page.label), style = Type.subheadline.semibold.copy(hyphens = Hyphens.Auto), maxLines = 2, overflow = TextOverflow.Ellipsis)
        if (now != null) Text(now, color = Theme.inkMuted, style = Type.footnote, maxLines = if (alone) Int.MAX_VALUE else 2, overflow = TextOverflow.Ellipsis)
    }
}
