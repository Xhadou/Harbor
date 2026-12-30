package app.harbor.phone.pages.tv

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.phone.base.PhoneParts
import app.harbor.phone.base.TvDesk
import app.harbor.phone.base.TvSheet
import app.harbor.phone.base.TvStep
import app.harbor.phone.look.Detents
import app.harbor.phone.look.Fit
import app.harbor.phone.look.GlassButton
import app.harbor.phone.look.HarborSheet
import app.harbor.phone.look.HoldsSheet
import app.harbor.phone.look.Line
import app.harbor.phone.look.LocalBarRoom
import app.harbor.phone.look.MainButton
import app.harbor.phone.look.Motion
import app.harbor.phone.look.SheetTop
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Text
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.Working
import app.harbor.phone.look.here
import app.harbor.phone.look.semibold
import app.harbor.tv.VaultStatus

/** The way there from Settings. */
@Composable
fun TvLine(tvs: TvDesk) = Line(tr("Set up a TV"), tr("Open Harbor on your TV, then scan the code it shows.")) { tvs.scan() }

/** A TV's code was scanned before anybody signed in. */
@Composable
internal fun TvWaits(modifier: Modifier = Modifier) = Row(
    modifier.fillMaxWidth().background(Theme.elevated, RoundedCornerShape(16.dp)).padding(horizontal = 18.dp, vertical = 14.dp).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
    Arrangement.spacedBy(14.dp), Alignment.CenterVertically,
) {
    Symbol("tv", size = 24.dp)
    Text(tr("Sign in, and your TV is set up with the same account."), Modifier.weight(1f), style = Type.subheadline)
}

/** Setting up a TV, over whatever is open: its scanner, and the question about it. */
@Composable
fun TvLayer(parts: PhoneParts) {
    val tvs = parts.tvs
    HarborSheet(tvs.sheet, tvs::close, Detents.Fits) { Sheet(parts, it) }
    TvScanner(tvs)
}

@Composable
private fun Sheet(parts: PhoneParts, s: TvSheet) {
    val tvs = parts.tvs
    val sends = s.at == TvStep.Sending
    HoldsSheet(sends) {}
    val opens = Motion.open.here<Float>(); val quick = Motion.quick.here<Float>()
    AnimatedContent(s.at, Modifier.fillMaxWidth(), { fadeIn(opens) togetherWith fadeOut(quick) using SizeTransform { _, _ -> Motion.open.spec() } }, Alignment.TopCenter, "tv") { at ->
        // With large letters it is as tall as the tallest sheet, and scrolls.
        Column(Modifier.fillMaxWidth().heightIn(max = LocalWindowInfo.current.containerDpSize.height * 0.9f)) {
            SheetTop(if (at == TvStep.Sending) null else tvs::close) {
                Fit(if (at == TvStep.Asking) tr("Set up this TV?") else tr("Set up a TV"), Type.headline, Modifier.semantics { heading() }, lines = 2, least = 0.5f, align = TextAlign.Center)
            }
            Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 24.dp, vertical = 16.dp), Arrangement.spacedBy(16.dp), Alignment.CenterHorizontally) {
                when (at) {
                    TvStep.Asking -> Asking(parts, s)
                    TvStep.Looking -> Waits(null)
                    TvStep.Sending -> Waits(tr("Setting up your TV…"))
                    TvStep.Done -> Says("checkmark.circle", tr("Your TV is ready"), tr("You can sign it out from your list of devices."), tr("Done"), tvs::close)
                    TvStep.Unreachable -> Says("wifi.exclamationmark", tr("Couldn't reach Harbor. Check your connection and try again."), null, tr("Try again"), tvs::again)
                    TvStep.Refused -> Says("exclamationmark.circle", tr("This TV can't be set up right now. Try again in a while."), null, tr("OK"), tvs::close)
                    TvStep.Ended -> ScanAgain("clock.badge.xmark", tr("This code has ended. Scan the one your TV shows now."), parts)
                    TvStep.Foreign -> ScanAgain("exclamationmark.circle", tr("This code isn't from a Harbor TV."), parts)
                }
                Spacer(Modifier.height(LocalBarRoom.current - 16.dp))
            }
        }
    }
}

/** Which TV it is and what it gets: the one thing that stands between a stranger's code and this account. */
@Composable
private fun ColumnScope.Asking(parts: PhoneParts, s: TvSheet) {
    val app = parts.app
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
        Symbol("tv", size = 24.dp, tint = Theme.inkMuted)
        Text(s.tv?.device.orEmpty(), Modifier.weight(1f, fill = false), style = Type.title3.semibold)
    }
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        Box(Modifier.fillMaxWidth().background(Theme.elevated, RoundedCornerShape(16.dp)).padding(horizontal = 12.dp, vertical = 18.dp), Alignment.Center) {
            // Heard letter by letter, as it is compared.
            Fit(s.code.shown, Type.largeTitle.copy(fontFamily = FontFamily.Monospace), Modifier.semantics { contentDescription = s.code.code.toList().joinToString(" ") }, least = 0.4f, align = TextAlign.Center)
        }
    }
    Text(tr("Only go on if your TV shows this code."), style = Type.headline, textAlign = TextAlign.Center)
    // Which way a name is written is its own: it doesn't turn an Arabic sentence round.
    val name = "\u2068${app.harbor.username.orEmpty()}\u2069"
    val spec = Motion.quick.here<Float>()
    // The key may come with a pull while this is read.
    AnimatedContent(app.vaultStatus == VaultStatus.Ready, Modifier.fillMaxWidth(), { fadeIn(spec) togetherWith fadeOut(spec) using SizeTransform { _, _ -> Motion.quick.spec() } }, Alignment.TopCenter, "brings") { signIns ->
        Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp), Alignment.CenterHorizontally) {
            val said = if (signIns) tr("It signs in to Harbor as {username} and gets your profiles and saved sign-ins. Your password stays on this phone.", "username" to name)
                else tr("It signs in to Harbor as {username} and gets your profiles. Your password stays on this phone.", "username" to name)
            Text(said, color = Theme.inkMuted, style = Type.subheadline, textAlign = TextAlign.Center)
            if (!signIns) Text(tr("Your saved sign-ins aren't unlocked on this phone, so your TV will ask for them."), color = Theme.inkMuted, style = Type.subheadline, textAlign = TextAlign.Center)
        }
    }
    Column(Modifier.fillMaxWidth().padding(top = 4.dp), Arrangement.spacedBy(10.dp)) {
        MainButton(tr("Set up"), go = parts.tvs::send)
        GlassButton(tr("common.cancel"), Modifier.fillMaxWidth(), go = parts.tvs::close)
    }
}

@Composable
private fun Waits(words: String?) = Column(
    Modifier.fillMaxWidth().padding(vertical = 40.dp).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
    Arrangement.spacedBy(18.dp), Alignment.CenterHorizontally,
) {
    Working(size = 32.dp)
    if (words != null) Text(words, style = Type.headline, textAlign = TextAlign.Center)
}

@Composable
private fun Says(symbol: String, words: String, more: String?, way: String, go: () -> Unit) {
    Column(Modifier.fillMaxWidth().padding(vertical = 12.dp).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
        Symbol(symbol, Modifier.padding(bottom = 6.dp), 48.dp, if (more != null) Theme.ink else Theme.inkMuted)
        Text(words, Modifier.semantics { heading() }, style = Type.title3.semibold, textAlign = TextAlign.Center)
        if (more != null) Text(more, color = Theme.inkMuted, style = Type.subheadline, textAlign = TextAlign.Center)
    }
    MainButton(way, go = go)
}

/** Only another code helps; where there is no camera it comes by the phone's browser. */
@Composable
private fun ScanAgain(symbol: String, words: String, parts: PhoneParts) =
    if (LocalContext.current.hasCamera()) Says(symbol, words, null, tr("Scan another code"), parts.tvs::scan) else Says(symbol, words, null, tr("OK"), parts.tvs::close)
