package app.harbor.phone.pages.settings

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.downloads.DownloadWords
import app.harbor.core.usage.MobileLimit
import app.harbor.core.usage.UsageBook
import app.harbor.phone.base.LocalApp
import app.harbor.phone.look.*
import app.harbor.phone.usage.Sizes
import app.harbor.phone.usage.UsageDesk
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.util.Locale
import kotlinx.coroutines.delay

private val limits = listOf(1, 2, 5, 10, 20, 50, 100)

/** What Harbor fetched on this phone: over which network, what for, and of which of the profile's own titles. */
@Composable
internal fun UsagePage() {
    val context = LocalContext.current
    val nav = LocalSettingsNav.current
    val me = LocalApp.current?.app?.active?.syncId ?: return
    val desk = remember { UsageDesk.get(context) }
    val life = LocalLifecycleOwner.current.lifecycle
    // What comes while it is looked at is seen to come.
    LaunchedEffect(life) { life.repeatOnLifecycle(Lifecycle.State.STARTED) { while (true) { desk.look(); delay(2_000) } } }
    var period by remember { mutableStateOf(UsageBook.Period.month) }
    val book = desk.book
    val sum = remember(book, period, desk.today) { book.sum(period, desk.today) }
    val titles = remember(book, period, desk.today, me) { book.titles(period, desk.today, me) }
    val size = sizes()

    SetPage(tr("Data usage")) {
        SetSegments(listOf(tr("Today") to UsageBook.Period.today, tr("This month") to UsageBook.Period.month, tr("All time") to UsageBook.Period.all), period, Modifier.fillMaxWidth().padding(horizontal = 16.dp)) { period = it }
        val kinds = listOf(
            Triple(UsageBook.Kind.film, RingColours.film, tr("Films and episodes")), Triple(UsageBook.Kind.download, RingColours.download, tr("Downloads")),
            Triple(UsageBook.Kind.trailer, RingColours.trailer, tr("Trailers")), Triple(UsageBook.Kind.other, RingColours.pictures, tr("Pictures and lists")),
        )
        val none = sum.total == 0L
        Ring(kinds.map { (k, colour, _) -> RingPart(colour, sum.kinds[k] ?: 0) }, size(sum.total), if (none) tr("Nothing counted yet") else null)
        if (!none) {
            SetGroup {
                val shown = kinds.filter { (k) -> (sum.kinds[k] ?: 0) > 0 }
                shown.forEachIndexed { i, (k, colour, words) ->
                    if (i > 0) SetBetween()
                    RingLine(colour, words, size(sum.kinds[k] ?: 0))
                }
            }
            SetGroup {
                SetLine(tr("Wi-Fi"), now = size(sum.wifi))
                SetBetween()
                SetLine(tr("Mobile data"), now = size(sum.mobile))
            }
        }
        if (titles.isNotEmpty()) SetGroup(tr("What used the most")) {
            Uses(titles.take(FEW), size)
            if (titles.size > FEW) {
                val at = period
                SetBetween()
                SetLine(tr("See all"), now = "${titles.size}", opens = true) {
                    nav.push(Stop.Own { SetPage(tr("What used the most")) { SetGroup { Uses(desk.book.titles(at, desk.today, me), size) } } })
                }
            }
        }
        val limit = desk.limit
        SetGroup(foot = limit.gigabytes?.let { tr("You have used {used} of {limit} mobile data this month.", "used" to size(desk.month.mobile), "limit" to Sizes.gigabytes(it)) }) {
            SetPicker(tr("Mobile data limit"), listOf(tr("No limit") to null) + limits.map { tr("{size} a month", "size" to Sizes.gigabytes(it)) to it }, limit.gigabytes) { desk.set(it) }
            val fades = Motion.quick.here<Float>()
            AnimatedVisibility(limit.gigabytes != null, enter = fadeIn(fades) + expandVertically(Motion.quick.spec()), exit = fadeOut(fades) + shrinkVertically(Motion.quick.spec())) {
                Column {
                    SetBetween()
                    SetPicker(tr("At the limit"), listOf(tr("Ask before playing") to MobileLimit.Then.ask, tr("Pick smaller sources") to MobileLimit.Then.smaller), limit.then) { desk.set(desk.limit.gigabytes, it) }
                }
            }
        }
        val since = remember(book.since) {
            DateTimeFormatter.ofLocalizedDate(FormatStyle.LONG).withLocale(Locale.forLanguageTag(Words.current.language)).format(LocalDate.parse(book.since))
        }
        SetGroup(foot = tr("Counting since {date}", "date" to since) + "\n" + tr("Your home network and this device don't count.")) {
            SetLine(tr("Reset"), danger = true, enabled = book.lines.isNotEmpty()) {
                Says.ask(Question(tr("Reset data usage?"), tr("All numbers start again from zero."), tr("Reset"), danger = true) { desk.reset() })
            }
        }
    }
}

@Composable
private fun ColumnScope.Uses(all: List<UsageBook.TitleUse>, size: (Long) -> String) = all.forEachIndexed { i, t ->
    key(t.id) {
        if (i > 0) SetBetween()
        val under = DownloadWords.joined(listOf(t.quality, t.perHour?.let { tr("{size} an hour", "size" to size(it)) }))
        ArtLine(t.poster, t.name, under.ifEmpty { null }, size(t.total))
    }
}
