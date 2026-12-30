package app.harbor.phone.pages.library

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.library.CalendarChoices
import app.harbor.core.library.CalendarSource
import app.harbor.core.library.CalendarState
import app.harbor.core.library.CalendarWords
import app.harbor.core.library.Days
import app.harbor.core.library.Release
import app.harbor.core.library.ReleaseFilter
import app.harbor.core.library.ReleaseMonth
import app.harbor.phone.base.AsksAgain
import app.harbor.phone.base.LocalCardDesk
import app.harbor.phone.base.Reach
import app.harbor.phone.base.RemindersSheet
import app.harbor.phone.base.rememberReminderMenu
import app.harbor.phone.look.Failed
import app.harbor.phone.look.Failure
import app.harbor.phone.look.HarborSheet
import app.harbor.phone.look.LineWaiting
import app.harbor.phone.look.ListHead
import app.harbor.phone.look.LocalBarRoom
import app.harbor.phone.look.LocalReduced
import app.harbor.phone.look.MenuButton
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Motion
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.QuietLine
import app.harbor.phone.look.SheetHead
import app.harbor.phone.look.SheetSteps
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.TitleRow
import app.harbor.phone.look.Type
import app.harbor.phone.look.WaitingPage
import app.harbor.phone.look.WordButton
import app.harbor.phone.look.bigText
import app.harbor.phone.look.bold
import app.harbor.phone.look.here
import app.harbor.phone.look.medium
import app.harbor.phone.look.press
import app.harbor.phone.pages.BarAct
import app.harbor.phone.pages.BarGroup
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.pages.discover.countryName
import app.harbor.phone.pages.search.Held
import app.harbor.phone.pages.settings.SetBetween
import app.harbor.phone.pages.settings.SetGroup
import app.harbor.phone.pages.settings.SetLine
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.util.Locale
import kotlin.math.abs
import kotlinx.serialization.json.JsonPrimitive

object CalendarDays {
    /** The weeks the month is in: the last of the six is often all of the next. */
    fun weeks(m: ReleaseMonth): List<List<ReleaseMonth.Day>> = m.days.chunked(7).filter { w -> w.any { it.inMonth } }

    /** The days under the month: the one that was pressed, or all that bring something, from today on where this month has more to come. */
    fun shown(m: ReleaseMonth, day: String?): List<ReleaseMonth.Day> {
        val all = m.busy()
        all.firstOrNull { it.date == day }?.let { return listOf(it) }
        return m.busy(upcoming = true).ifEmpty { all }
    }
}

/** "S1 E2", "Episode 5", "Premiere" */
fun releaseNumber(r: Release): String? = r.episode?.let { e ->
    if (r.number?.startsWith("E") == true) tr("Episode {n}", "n" to e.episode) else tr("S{s} E{e}", "s" to e.season, "e" to e.episode)
} ?: if (r.premiere) tr("Premiere") else null

private fun time(ms: Long): String =
    DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT).withLocale(Locale.forLanguageTag(Words.current.language)).format(Instant.ofEpochMilli(ms).atZone(ZoneId.systemDefault()))

/** What comes out when: the month, and under it its days with what they bring. */
@Composable
fun CalendarPage() {
    val desk = LocalLibraryDesk.current ?: return PageFrame(tr("Calendar")) { item { WaitingPage() } }
    val calendar = desk.calendar
    val state by calendar.state.collectAsState()
    val reminders by desk.reminders.state.collectAsState()
    val cards = LocalCardDesk.current
    val remind = rememberReminderMenu(desk.reminders)
    var day by rememberSaveable { mutableStateOf<String?>(null) }
    var choosing by remember { mutableStateOf(false) }
    var listing by remember { mutableStateOf(false) }
    val monday = (desk.settings?.get("weekStartsMonday") as? JsonPrimitive)?.content == "true"
    LaunchedEffect(calendar) { calendar.load() }
    AsksAgain(state.failed) { calendar.load(again = true) }
    LaunchedEffect(desk.reminders, reminders.unseen.isNotEmpty()) { desk.reminders.clearUnseen() }
    LaunchedEffect(state.year, state.month, state.source) { day = null }
    val month = remember(state.year, state.month, state.shown, monday) { ReleaseMonth(state.year, state.month, state.shown, monday) }
    // Two hands of words don't fit seven columns: with the largest the days alone say it.
    val grid = !bigText
    val days = CalendarDays.shown(month, day)

    PageFrame(tr("Calendar"), spacing = 0.dp, note = Words.current.text(state.source.label), again = { calendar.load(again = true) }, end = {
        BarGroup {
            BarAct(if (reminders.all.isEmpty()) "bell" else "bell.fill", tr("Reminders")) { listing = true }
            Options(desk, state, monday) { choosing = true }
        }
    }) {
        item("head") { MonthHead(desk, state) }
        if (grid) item("weeks") {
            val spec = Motion.open.here<Float>()
            val turns = (if (LocalLayoutDirection.current == LayoutDirection.Rtl) -1 else 1) * with(LocalDensity.current) { if (LocalReduced.current) 0 else 60.dp.roundToPx() }
            // The next month comes in from its own side.
            AnimatedContent(month, contentKey = { it.year to it.month }, transitionSpec = {
                val by = if (targetState.year * 12 + targetState.month > initialState.year * 12 + initialState.month) turns else -turns
                (fadeIn(spec) + slideInHorizontally(Motion.open.spec()) { by }) togetherWith (fadeOut(spec) + slideOutHorizontally(Motion.open.spec()) { -by })
            }, label = "month") { m -> Weeks(m, monday, day, { calendar.go(it) }) { day = if (day == it) null else it } }
        }
        if (!Reach.on && state.releases.isNotEmpty()) item("offline") { QuietLine("wifi.slash", tr("You're offline")) }
        when {
            state.signIn && state.releases.isEmpty() -> item("sign in") {
                Nothing(
                    "person.crop.circle.badge.questionmark", tr("Sign in first"), text = tr("This list comes from an account you haven't connected. Connect it in Settings."),
                    action = if (desk.canOpenSettings) tr("Open Settings") else null,
                ) { desk.openSettings("trackers") }
            }
            state.failed && state.releases.isEmpty() -> item("failed") { Failed(Failure.Unreachable) { calendar.load(again = true) } }
            days.isEmpty() && state.loading -> items(4, { "waiting$it" }) { LineWaiting() }
            days.isEmpty() -> item("quiet") {
                val words = CalendarWords.quiet(state, state.saved.isEmpty())
                val library = state.source == CalendarSource.library
                Nothing("calendar", words.first, text = words.second, action = if (library) Words.current.text(CalendarSource.all.label) else null) { calendar.pick(CalendarSource.all) }
            }
            else -> for (d in days) {
                item("day ${d.date}") { ListHead(Days.weekday(d.date) ?: d.date) { if (d.isToday) Text(tr("Today")) } }
                items(d.releases.size, { "${d.date} ${d.releases[it].id}" }) { i ->
                    val r = d.releases[i]
                    val t = r.title
                    val saved = cards.isSaved(t)
                    val line = listOfNotNull(if (r.isMovie) tr("Movie") else releaseNumber(r) ?: tr("TV show"), r.at?.let(::time), r.episodeTitle).joinToString(" · ")
                    Swipe(
                        start = if (desk.kid) null else Aside(if (saved) tr("Remove from watchlist") else tr("Add to watchlist")) { cards.save(t, !saved) },
                        end = if (r.isMovie) null else Aside(remind.words(t)) { remind.press(t) },
                    ) {
                        TitleRow(t, "calendar ${r.date}", line = line, trailing = if (!r.isMovie && remind.isOn(t)) "bell.fill" else null) {
                            if (r.isMovie) emptyList() else listOf(remind.item(t))
                        }
                    }
                }
            }
        }
    }

    HarborSheet(choosing, { choosing = false }) { Choices(desk) { choosing = false } }
    HarborSheet(listing, { listing = false }) { RemindersSheet(desk.reminders) { listing = false } }
}

@Composable
private fun MonthHead(desk: LibraryDesk, state: CalendarState) {
    val calendar = desk.calendar
    val name = @Composable { m: Modifier -> Text(Days.month(state.year, state.month), m.semantics { heading() }, style = Type.title2.bold) }
    val now = remember { java.time.LocalDate.now() }
    val arrows = @Composable {
        Row(verticalAlignment = Alignment.CenterVertically) {
            if (state.year != now.year || state.month != now.monthValue) WordButton(tr("Today"), strong = true) { calendar.today() }
            Arrow("chevron.before", tr("Previous month")) { calendar.go(-1) }
            Arrow("chevron.forward", tr("Next month")) { calendar.go(1) }
        }
    }
    val room = Modifier.fillMaxWidth().padding(start = Theme.inset, end = 8.dp)
    // The largest text gives the month its own line, so its name isn't broken in two.
    if (bigText) Column(room) { name(Modifier); arrows() } else Row(room, verticalAlignment = Alignment.CenterVertically) { name(Modifier.weight(1f)); arrows() }
}

@Composable
private fun Arrow(symbol: String, label: String, go: () -> Unit) =
    Box(Modifier.press(to = 0.9f, go = go).size(48.dp).semantics { contentDescription = label }, Alignment.Center) { Symbol(symbol, size = 28.dp) }

@Composable
private fun Weeks(month: ReleaseMonth, monday: Boolean, day: String?, go: (Int) -> Unit, press: (String) -> Unit) {
    val side = if (LocalLayoutDirection.current == LayoutDirection.Rtl) -1 else 1
    var drawn by remember { mutableStateOf(0f) }
    Column(
        Modifier.fillMaxWidth().padding(horizontal = 8.dp).pointerInput(side) {
            detectHorizontalDragGestures(onDragStart = { drawn = 0f }, onDragEnd = { if (abs(drawn) > 50.dp.toPx()) go(if (drawn * side < 0) 1 else -1) }) { c, by -> c.consume(); drawn += by }
        },
        Arrangement.spacedBy(2.dp),
    ) {
        Row(Modifier.fillMaxWidth().clearAndSetSemantics { }) {
            for (w in Days.weekdays(monday)) Text(w, Modifier.weight(1f), Theme.inkSubtle, style = Type.caption2.medium, textAlign = TextAlign.Center, maxLines = 1)
        }
        for (week in CalendarDays.weeks(month)) Row(Modifier.fillMaxWidth()) {
            for (d in week) {
                val on = day == d.date
                val busy = d.inMonth && d.releases.isNotEmpty()
                val says = listOfNotNull(Days.weekday(d.date) ?: d.date, if (busy) titleCount(d.releases.size) else null).joinToString(", ")
                Column(
                    Modifier.weight(1f).then(if (busy) Modifier.press { press(d.date) } else Modifier).heightIn(min = 48.dp).alpha(if (d.inMonth) 1f else 0f)
                        .then(if (d.inMonth) Modifier.semantics(mergeDescendants = true) { contentDescription = says; selected = on } else Modifier.clearAndSetSemantics { }),
                    Arrangement.spacedBy(3.dp, Alignment.CenterVertically), Alignment.CenterHorizontally,
                ) {
                    Box(Modifier.size(32.dp).background(if (on) androidx.compose.ui.graphics.Color.White else if (d.isToday) Theme.elevated else androidx.compose.ui.graphics.Color.Transparent, CircleShape), Alignment.Center) {
                        Text("${d.day}", Modifier.clearAndSetSemantics { }, if (on) androidx.compose.ui.graphics.Color.Black else if (busy || d.isToday) Theme.ink else Theme.inkSubtle, style = if (d.isToday || on) Type.callout.bold else Type.callout)
                    }
                    Box(Modifier.size(5.dp).background(if (busy) Theme.ink else androidx.compose.ui.graphics.Color.Transparent, CircleShape))
                }
            }
        }
    }
}

/** What it is of. */
@Composable
private fun Options(desk: LibraryDesk, state: CalendarState, monday: Boolean, choose: () -> Unit) {
    val calendar = desk.calendar
    MenuButton({
        buildList {
            add(MenuItem.Sub(tr("Source"), null, CalendarSource.entries.map { s ->
                MenuItem.Deed(Words.current.text(s.label), on = s == state.source) {
                    desk.change("calendarSource", JsonPrimitive(s.raw))
                    calendar.pick(s)
                    if (s == CalendarSource.custom && CalendarChoices.from(desk.settings).active == 0) choose()
                }
            }))
            if (state.source == CalendarSource.custom) add(MenuItem.Deed(tr("Filters"), "slider.horizontal.3", go = choose))
            add(MenuItem.Line)
            val kinds = listOfNotNull(
                ReleaseFilter.Kind.all to tr("All"), ReleaseFilter.Kind.movie to tr("Movies"), ReleaseFilter.Kind.tv to tr("Shows"),
                (ReleaseFilter.Kind.anime to tr("Anime")).takeIf { Held.anime !in desk.held },
            )
            for ((k, words) in kinds) add(MenuItem.Deed(words, on = state.kind == k) { calendar.filter(kind = k) })
            add(MenuItem.Line)
            if (state.source == CalendarSource.anime) add(MenuItem.Deed(tr("DUB"), on = state.dubbed) { calendar.dubbed(!state.dubbed) })
            if (state.source != CalendarSource.library) add(MenuItem.Deed(tr("Watchlist only"), on = state.onlySaved) { calendar.filter(onlySaved = !state.onlySaved) })
            add(MenuItem.Deed(tr("Start week on Monday"), on = monday) { desk.change("weekStartsMonday", JsonPrimitive(!monday)) })
        }
    }, tr("Filter"), Modifier.size(50.dp, 48.dp)) { Symbol("line.3.horizontal.decrease", size = 23.dp) }
}

/** What the custom calendar is made of. */
@Composable
private fun Choices(desk: LibraryDesk, done: () -> Unit) {
    val choices = CalendarChoices.from(desk.settings)
    var group by rememberSaveable { mutableStateOf<CalendarChoices.Group?>(null) }
    fun take(next: CalendarChoices) = desk.change("customCalendar", next.json)
    val names = mapOf(CalendarChoices.Group.genres to tr("Genres"), CalendarChoices.Group.services to tr("Services"), CalendarChoices.Group.countries to tr("Countries"))

    @Composable
    fun <T> lines(all: List<T>, name: (T) -> String, on: (T) -> Boolean, turn: (T) -> CalendarChoices) = all.forEachIndexed { i, x ->
        if (i > 0) SetBetween()
        SetLine(name(x), checked = on(x)) { take(turn(x)) }
    }

    SheetSteps(group, if (group == null) 0 else 1, { group = null }) { g ->
        SheetHead(g?.let { names[it] } ?: tr("Filters"), if (g != null) ({ group = null }) else done, symbol = if (g != null) "chevron.backward" else "xmark")
        Column(
            Modifier.fillMaxWidth().weight(1f).verticalScroll(rememberScrollState()).padding(top = 12.dp, bottom = LocalBarRoom.current + 24.dp),
            Arrangement.spacedBy(24.dp),
        ) {
            when (g) {
                null -> {
                    SetGroup(tr("Type")) {
                        val kinds = listOfNotNull(
                            CalendarChoices.Kind.movie to tr("Movies"), CalendarChoices.Kind.tv to tr("Shows"),
                            (CalendarChoices.Kind.anime to tr("Anime")).takeIf { Held.anime !in desk.held },
                        )
                        lines(kinds, { it.second }, { choices.shows(it.first) }) { choices.toggle(it.first) }
                    }
                    SetGroup {
                        names.entries.forEachIndexed { i, (key, words) ->
                            if (i > 0) SetBetween()
                            val n = choices.count(key)
                            SetLine(words, now = if (n == 0) tr("All") else "$n", opens = true) { group = key }
                        }
                    }
                    if (desk.hasTrakt) SetGroup("Trakt") {
                        lines(listOf(CalendarChoices.Trakt.anticipated to Words.current.text(CalendarSource.anticipated.label), CalendarChoices.Trakt.watchlist to tr("Watchlist")), { it.second }, { choices.has(it.first) }) { choices.toggle(it.first) }
                    }
                }
                CalendarChoices.Group.genres -> SetGroup { lines(CalendarChoices.genres, { Words.current.text(it.name) }, { choices.has(it) }) { choices.toggle(it) } }
                CalendarChoices.Group.services -> SetGroup { lines(CalendarChoices.services, { it.name }, { choices.hasService(it.number) }) { choices.toggleService(it) } }
                else -> SetGroup { lines(CalendarChoices.countries, { countryName(it.id) }, { choices.hasCountry(it.id) }) { choices.toggleCountry(it.id) } }
            }
        }
    }
}
