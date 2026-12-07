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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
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
 * where they were born, the start of their biography, then their work as rows. A title opens
 * its page; Back from it lands on the card again.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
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
    // Nothing moves while the focused row is in view, so the header stays above the first row.
    CompositionLocalScroll {
        LazyColumn(Modifier.fillMaxSize(), contentPadding = androidx.compose.foundation.layout.PaddingValues(top = 36.dp, bottom = 56.dp)) {
            item {
                Row(Modifier.padding(start = PageEdge, end = Gutter, bottom = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                    val photo = person?.photo ?: s.photo
                    // A round portrait with a thin ring, as the Apple TV app shows cast.
                    androidx.compose.foundation.layout.Box(
                        Modifier.arrive(s.id, 0, rise = 24.dp).size(168.dp)
                            .border(2.dp, Color.White.copy(alpha = 0.22f), CircleShape).padding(6.dp)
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
                            person == null -> Text("Their work needs the TMDB key from Harbor on your Mac.", Modifier.padding(top = 10.dp), style = H.body.copy(color = H.dim))
                            person.rows.isEmpty() -> Text("No work on record.", Modifier.padding(top = 10.dp), style = H.body.copy(color = H.dim))
                        }
                    }
                }
            }
            if (loading) item(key = "loading") { ShimmerRow(width) }
            items(person?.rows.orEmpty(), key = { it.title }) { row ->
                Section(row.title) {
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
        }
    }
    // Focus on the card left last time, else the first, once the rows are there.
    LaunchedEffect(person) {
        val rows = person?.rows ?: return@LaunchedEffect
        val key = model.personReturn[s.id] ?: rows.firstOrNull()?.let { r -> r.items.firstOrNull()?.let { "${r.title}/${it.id}" } } ?: return@LaunchedEffect
        repeat(20) { if (runCatching { requesters[key]?.requestFocus() }.isSuccess && requesters[key] != null) return@LaunchedEffect; kotlinx.coroutines.delay(32) }
    }
}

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
