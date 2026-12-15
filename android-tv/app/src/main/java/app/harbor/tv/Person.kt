package app.harbor.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.gestures.LocalBringIntoViewSpec
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import coil.compose.AsyncImage

/**
 * A person's page (the Mac's person.tsx, cut to the TV): photo, name, what they do, when and
 * where they were born and the start of their biography, then their work as rows, then About
 * with the whole biography. It moves as a title's page does, only to its stops: with the focus
 * in the first row the whole top shows; each row after it settles on one line near the top. A
 * title opens its page; Back from it lands on the card again.
 */
@OptIn(ExperimentalTvMaterial3Api::class, androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
fun PersonScreen(model: AppModel, s: Screen.Person) {
    val person = model.people[s.id]
    val loading = model.people.containsKey(s.id) && person == null
    val requesters = remember { HashMap<String, FocusRequester>() }
    val width = cardWidth()
    // Their best-known work stands behind the page, drifting in slowly, and gives way to the
    // focused title's picture as the rows are browsed.
    var behind by remember { mutableStateOf<Meta?>(null) }
    val lead = person?.rows?.firstOrNull()?.items?.firstOrNull()
    StageOf((behind ?: lead)?.let { it.background ?: backdropOf(it.id) }, dim = 0.55f, drift = behind == null)
    val scroll = rememberScrollState()
    val page = remember(scroll) { StopPage(scroll) }
    val screen = LocalConfiguration.current.screenHeightDp
    val fade = with(LocalDensity.current) { 160.dp.toPx() }
    CompositionLocalProvider(LocalBringIntoViewSpec provides Still) {
        Column(
            // Only what is on the page takes focus, never the scrolling column itself.
            Modifier.fillMaxSize().focusProperties { canFocus = false }.verticalScroll(scroll).onPlaced { page.content = it }.padding(top = 36.dp),
        ) {
            // The top fades as the page leaves it, as a title's words do.
            Row(
                Modifier.padding(start = PageEdge, end = Gutter, bottom = 12.dp)
                    .graphicsLayer { alpha = (1f - scroll.value / fade).coerceIn(0f, 1f); compositingStrategy = CompositingStrategy.ModulateAlpha },
                verticalAlignment = Alignment.CenterVertically,
            ) {
                val photo = person?.photo ?: s.photo
                // A round portrait resting a little off the page, as the Apple TV app shows cast.
                Box(
                    Modifier.arrive(s.id, 0, rise = 24.dp).size(168.dp)
                        .focusShadow(round = true) { 0.8f }
                        .clip(CircleShape).background(H.surface),
                    contentAlignment = Alignment.Center,
                ) {
                    if (photo != null) AsyncImage(photo, s.name, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                    else Text(s.name.take(1), style = H.title.copy(fontSize = 64.sp_(), color = H.dim))
                }
                Spacer(Modifier.width(40.dp))
                Column(Modifier.widthIn(max = 900.dp)) {
                    person?.department?.let { Eyebrow(departmentLabel(it), Modifier.arrive(s.id, 1).padding(bottom = 6.dp)) }
                    Text(person?.name ?: s.name, Modifier.arrive(s.id, 1), style = H.title.copy(fontSize = 40.sp_()))
                    val facts = listOfNotNull(person?.born?.let { b -> lifeLabel(b, person.died) }, person?.place).joinToString("  ·  ")
                    if (facts.isNotEmpty()) Text(facts, Modifier.arrive(s.id, 2).padding(top = 6.dp), style = H.body.copy(color = H.text.copy(alpha = 0.7f)))
                    person?.bio?.let {
                        Text(it, Modifier.arrive(s.id, 3).padding(top = 10.dp), style = H.body.copy(color = H.text.copy(alpha = 0.86f), lineHeight = 26.sp_()), maxLines = 2, overflow = TextOverflow.Ellipsis)
                    }
                    when {
                        loading -> {}
                        person == null -> Text("Their work needs a TMDB key. Add one in Settings, under Connections & keys.", Modifier.padding(top = 10.dp), style = H.body.copy(color = H.dim))
                        person.rows.isEmpty() -> Text("No work on record.", Modifier.padding(top = 10.dp), style = H.body.copy(color = H.dim))
                    }
                }
            }
            if (loading) ShimmerRow(width)
            person?.rows.orEmpty().forEachIndexed { i, row ->
                val start = row.items.indexOfFirst { "${row.title}/${it.id}" == model.personReturn[s.id] }
                val work: @Composable () -> Unit = {
                    TitleRow(row.title, startIndex = start) {
                        items(row.items, key = { it.id }) { m ->
                            val key = "${row.title}/${m.id}"
                            val me = requesters.getOrPut(key) { FocusRequester() }
                            PreviewCard(m, width, Modifier.focusRequester(me).holdMenu(model) { posterMenu(model, m, it) }, onFocus = { behind = m }) {
                                model.personReturn[s.id] = key
                                model.openDetail(Screen.Detail(m.type, m.id, m.name, m.poster))
                            }
                        }
                    }
                }
                Spacer(Modifier.height(if (i == 0) 10.dp else 22.dp))
                Stop(page, top = i == 0) { work() }
            }
            if (person != null && (person.bio != null || person.born != null || person.place != null)) {
                Spacer(Modifier.height(22.dp))
                Stop(page) { PersonAbout(person) }
            }
            // Room under the last part, so it too can rise to its line.
            Spacer(Modifier.height((screen * 0.52f).dp))
        }
    }
    // Focus on the card left last time, else the first, once the rows are there.
    LaunchedEffect(person) {
        val rows = person?.rows ?: return@LaunchedEffect
        val key = model.personReturn[s.id] ?: rows.firstOrNull()?.let { r -> r.items.firstOrNull()?.let { "${r.title}/${it.id}" } } ?: return@LaunchedEffect
        repeat(20) { if (runCatching { requesters[key]?.requestFocus() }.isSuccess && requesters[key] != null) return@LaunchedEffect; kotlinx.coroutines.delay(32) }
    }
}

/**
 * The page's last part, as a title's page ends: their whole biography on a panel to read, and
 * their facts on one beside it. The panels take the focus so the page can be brought down to
 * them; a press does nothing.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun PersonAbout(p: Person) {
    val facts = listOfNotNull(
        p.department?.let { "Known for" to departmentLabel(it) },
        p.born?.let { "Born" to longDate(it) },
        p.died?.let { "Died" to longDate(it) },
        p.place?.let { "Birthplace" to it },
    )
    TitleRow("About") {
        p.bio?.let { bio ->
            item(key = "bio") {
                Panel(480.dp, height = 252.dp) {
                    Text(p.name, style = H.label.copy(fontSize = 17.sp_()), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Spacer(Modifier.height(8.dp))
                    Text(bio, style = H.body.copy(color = H.text.copy(alpha = 0.78f), fontSize = 14.sp_(), lineHeight = 20.sp_()), maxLines = 9, overflow = TextOverflow.Ellipsis)
                }
            }
        }
        if (facts.isNotEmpty()) item(key = "facts") {
            Panel(260.dp, height = 252.dp) {
                Eyebrow("Information")
                Spacer(Modifier.height(8.dp))
                facts.forEach { (name, value) ->
                    Text(name, style = H.caption.copy(color = H.text.copy(alpha = 0.55f), fontSize = 12.sp_()), maxLines = 1)
                    Text(value, style = H.label.copy(fontSize = 14.sp_(), fontWeight = FontWeight.Medium), maxLines = 2, overflow = TextOverflow.Ellipsis)
                    Spacer(Modifier.height(6.dp))
                }
            }
        }
    }
}

/** "27 December 1995" from TMDB's "1995-12-27"; the text as given when it isn't a date. */
private fun longDate(iso: String): String = runCatching {
    java.time.LocalDate.parse(iso).format(java.time.format.DateTimeFormatter.ofPattern("d MMMM yyyy"))
}.getOrDefault(iso)

private fun departmentLabel(d: String) = when (d) {
    "Acting" -> "Actor"; "Directing" -> "Director"; "Writing" -> "Writer"; "Production" -> "Producer"
    else -> d
}

/** "Born 1974" with the age, or "1931 – 2008". */
private fun lifeLabel(born: String, died: String?): String {
    val b = born.take(4).toIntOrNull() ?: return born
    val d = died?.take(4)?.toIntOrNull()
    if (d != null) return "$b – $d"
    val now = java.time.LocalDate.now()
    val age = runCatching { java.time.Period.between(java.time.LocalDate.parse(born), now).years }.getOrNull()
    return if (age != null) "Born $b · $age" else "Born $b"
}
