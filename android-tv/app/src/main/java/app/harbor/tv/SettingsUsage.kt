package app.harbor.tv

import android.os.SystemClock
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import androidx.media3.common.Player
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.downloads.DownloadWords
import app.harbor.core.usage.Meter
import app.harbor.core.usage.PartRing
import app.harbor.core.usage.UsageBook
import app.harbor.core.usage.UsageKeeper
import coil.compose.AsyncImage
import coil.request.ImageRequest
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.util.Locale
import kotlinx.coroutines.delay
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

// ------------------------------------------------------------ what is played

/** What a video's bytes are counted as: the film or show, whose watching it is, and in which quality. */
internal fun playLabel(p: Screen.Play, stream: Stream?, profile: String?): Meter.Label {
    val quality = streamTags(stream?.let { "${it.name} ${it.detail}" }.orEmpty(), p.bingeGroup.orEmpty()).resolution.takeIf { it != "—" }
    val kind = if (p.type in setOf("tv", "channel", "events")) UsageBook.Kind.live else UsageBook.Kind.film
    return Meter.Label(kind, Meter.Use(p.id, p.name, p.poster, profile, quality))
}

/** How long of it was played, for what an hour of it costs. */
@Composable
internal fun CountPlayed(player: Player, url: String, label: Meter.Label) = LaunchedEffect(player) {
    if (url.toHttpUrlOrNull()?.let { Meter.shared.counts(it.host) } != true) return@LaunchedEffect
    var before = SystemClock.elapsedRealtime()
    while (true) {
        delay(1_000)
        val now = SystemClock.elapsedRealtime()
        if (player.isPlaying) Meter.shared.add(label, seconds = (now - before) / 1e3 * player.playbackParameters.speed, mobile = false)
        before = now
    }
}

// ------------------------------------------------------------ the pages

/** The time looked at last, also when the page is opened again. */
internal object UsageView { var period by mutableStateOf(UsageBook.Period.month) }

internal fun periodKey(p: UsageBook.Period) = "period:${p.name}"

/** So many titles stand on the page itself, the rest behind "See all". */
private const val FEW = 6
/** So many rows of the whole list are made at a time. */
private const val MORE = 30

/** The book, looked at again and again: what comes while the page is open is seen to come. */
@Composable
private fun watchedBook(): UsageKeeper {
    val keeper = (LocalContext.current.applicationContext as TvApp).usage
    val life = LocalLifecycleOwner.current.lifecycle
    LaunchedEffect(life) { life.repeatOnLifecycle(Lifecycle.State.STARTED) { while (true) { keeper.look(); delay(2_000) } } }
    return keeper
}

/** What Harbor fetched on this TV: what for, and of which of the open profile's own titles. */
@Composable
internal fun UsagePage(model: AppModel, nav: SettingsNav) {
    val keeper = watchedBook()
    val book = keeper.book
    val period = UsageView.period
    val sum = remember(book, period, keeper.today) { book.sum(period, keeper.today) }
    val size = sizes()

    Column(Modifier.endsHere(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Periods(period) { UsageView.period = it }
        val live = remember(book) { book.lines.any { it.kind == UsageBook.Kind.live } }
        val kinds = listOf(
            Triple(UsageBook.Kind.film, Color(PartRing.FILM), tr("Films and episodes")), Triple(UsageBook.Kind.trailer, Color(PartRing.TRAILER), tr("Trailers")),
            Triple(UsageBook.Kind.live, Color(PartRing.LIVE), tr("Live TV")), Triple(UsageBook.Kind.other, Color(PartRing.PICTURES), tr("Pictures and lists")),
        )
        RingBeside({
            PartsRing(kinds.map { (k, colour) -> RingPart(colour, sum.kinds[k] ?: 0) }, size(sum.total), if (sum.total == 0L) tr("Nothing counted yet") else null)
        }) {
            kinds.forEach { (k, colour, words) -> if (k != UsageBook.Kind.live || live) PartRow(colour, words, size(sum.kinds[k] ?: 0)) }
        }
        // All of it at once: a list of another length moves what is under it only while nothing is seen.
        SoftSwap(period) { at ->
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                val titles = titles(keeper, model, at)
                if (titles.isNotEmpty()) SettingsHeading(tr("What used the most"))
                titles.take(FEW).forEach { t -> key(t.id) { TitleRow(t, size) } }
                if (titles.size > FEW) PageRow(tr("See all"), "", "${titles.size}", nav, SettingsStep("usage-titles", tr("What used the most")), key = "all")
                Spacer(Modifier.size(6.dp))
                SettingsNote(tr("Counting since {date}", "date" to since(book.since)) + "\n" + tr("Your home network and this device don't count."))
                if (book.lines.isNotEmpty()) PageRow(tr("Reset"), "", null, nav, SettingsStep("usage-reset", tr("Reset data usage?")), key = "reset")
            }
        }
    }
}

@Composable
private fun titles(keeper: UsageKeeper, model: AppModel, period: UsageBook.Period): List<UsageBook.TitleUse> {
    val me = model.active?.syncId ?: return emptyList()
    return remember(keeper.book, keeper.today, period, me) { keeper.book.titles(period, keeper.today, me) }
}

/** Every title of the time chosen. */
@Composable
internal fun UsageTitlesPage(model: AppModel) {
    val titles = titles(watchedBook(), model, UsageView.period)
    val size = sizes()
    var made by remember { mutableIntStateOf(MORE) }
    Column(Modifier.endsHere(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        titles.take(made).forEachIndexed { i, t -> key(t.id) { TitleRow(t, size) { if (i > made - 10) made += MORE } } }
    }
}

/** Asks before everything counted is gone. The remote starts on Cancel, and Back is one too. */
@Composable
internal fun UsageResetPage(nav: SettingsNav) {
    val keeper = (LocalContext.current.applicationContext as TvApp).usage
    Column(Modifier.endsHere(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        SettingsNote(tr("All numbers start again from zero."))
        SettingRow(tr("Cancel"), key = "cancel") { nav.up() }
        SettingRow(tr("Reset"), key = "yes") { keeper.reset(); nav.up() }
    }
}

private fun since(day: String): String =
    DateTimeFormatter.ofLocalizedDate(FormatStyle.LONG).withLocale(Locale.forLanguageTag(Words.current.language)).format(LocalDate.parse(day))

/** Today, this month, or all of it. Left goes to the one on the left; the page takes it from the outermost and goes up a layer. */
@Composable
private fun Periods(at: UsageBook.Period, pick: (UsageBook.Period) -> Unit) {
    val focus = LocalFocusManager.current
    val mirrored = LocalLayoutDirection.current == LayoutDirection.Rtl
    val all = listOf(UsageBook.Period.today to tr("Today"), UsageBook.Period.month to tr("This month"), UsageBook.Period.all to tr("All time"))
    Row(Modifier.padding(start = 20.dp, top = 2.dp, bottom = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        all.forEachIndexed { i, (p, words) ->
            val more = if (mirrored) i < all.lastIndex else i > 0
            FilterChip(
                words, chosen = p == at,
                Modifier.settingsSpot(periodKey(p)).semantics { selected = p == at }
                    .onKeyEvent { more && it.key == Key.DirectionLeft && it.type == KeyEventType.KeyDown && focus.moveFocus(FocusDirection.Left) },
            ) { pick(p) }
        }
    }
}

/** A film or show with what it cost. The remote stops at it, so that a long list moves along with it; there is nothing to press. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun TitleRow(t: UsageBook.TitleUse, size: (Long) -> String, onFocus: () -> Unit = {}) {
    val fx = LocalFx.current
    var focused by remember { mutableStateOf(false) }
    val lift = animateFloatAsState(if (focused) 1.02f else 1f, tween(fx.liftMs), label = "useLift")
    val fill = animateColorAsState(if (focused) H.light else Color.Transparent, tween(fx.liftMs), label = "useFill")
    Row(
        Modifier.fillMaxWidth()
            .settingsSpot("title:${t.id}")
            .onFocusChanged { focused = it.isFocused; if (it.isFocused) onFocus() }
            .graphicsLayer { scaleX = lift.value; scaleY = lift.value }
            .roundFill(fill, 14.dp)
            .semantics(mergeDescendants = true) {}
            .focusable()
            .padding(horizontal = 20.dp, vertical = 9.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(40.dp, 60.dp).clip(RoundedCornerShape(6.dp)).background(H.surfaceHi)) {
            val context = LocalContext.current
            val density = LocalDensity.current
            val request = remember(t.poster) {
                ImageRequest.Builder(context).data(t.poster).size(with(density) { 40.dp.roundToPx() }, with(density) { 60.dp.roundToPx() }).crossfade(fx.crossfadeMs).build()
            }
            if (t.poster != null) AsyncImage(request, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        }
        Spacer(Modifier.width(16.dp))
        Column(Modifier.weight(1f)) {
            Text(t.name, style = H.label.copy(color = if (focused) H.onLight else H.text, fontSize = 17.sp_()), maxLines = 2, overflow = TextOverflow.Ellipsis)
            val under = DownloadWords.joined(listOf(t.quality, t.perHour?.let { tr("{size} an hour", "size" to size(it)) }))
            if (under.isNotEmpty()) Text(under, style = H.body.copy(color = if (focused) H.onLight.copy(alpha = 0.66f) else H.dim))
        }
        Spacer(Modifier.width(24.dp))
        Text(size(t.total), style = H.label.copy(color = if (focused) H.onLight else H.dim, fontSize = 16.sp_()), maxLines = 1)
    }
}
