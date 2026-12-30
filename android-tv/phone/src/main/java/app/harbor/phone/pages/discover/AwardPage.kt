package app.harbor.phone.pages.discover

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.browse.*
import app.harbor.core.data.*
import app.harbor.phone.base.*
import app.harbor.phone.look.*
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.follows
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.pages.lists.FilterButton
import app.harbor.phone.pages.lists.FilterPart
import app.harbor.phone.pages.lists.FilterSheet
import app.harbor.phone.pages.lists.decadeShown
import app.harbor.tv.Meta
import kotlinx.serialization.json.JsonObject

/** A prize: the films that won it, or everyone year by year. */
@Composable
fun AwardPage(award: Award) {
    val desk = LocalBrowseDesk.current
    val way = LocalWay.current
    var films by remember(award) { mutableStateOf<List<Meta>?>(null) }
    var history by remember(award) { mutableStateOf<List<AwardHistory>?>(null) }
    var tab by remember(award) { mutableStateOf(if (award.isAnime) 1 else 0) }
    var whole by remember(award) { mutableStateOf(false) }
    var decade by remember(award) { mutableStateOf<Int?>(null) }
    var asks by remember { mutableStateOf(false) }
    var people by remember(award) { mutableStateOf(emptyList<AwardWinner>()) }
    var found by remember(award, desk) { mutableStateOf(emptyMap<String, JsonObject?>()) }
    // Titles a PIN holds are in neither of its lists.
    val held = desk.held
    LaunchedEffect(desk, award, held) {
        val awards = desk.extras?.history ?: return@LaunchedEffect
        val all = awards.summary(award)
        films = all.first.filter { !it.heldBy(held) }
        people = all.second
        history = awards.history(award).filter { g ->
            val series = if (award.isAnime) !g.isFilm else g.isSeries
            g.winners.isNotEmpty() && !(award.isAnime && "anime" in held) && (if (series) "shows" else "movies") !in held
        }
    }
    LaunchedEffect(people, desk) {
        val tmdb = desk.browsing?.takeUnless { it.isKid }?.tmdb?.takeIf { it.hasKey } ?: return@LaunchedEffect
        learnFaces(people, { Awards.person(tmdb, it.name, it.role) }) { found = it }
    }
    val across = wallAcross()
    val few = across * 4
    val decades = history.orEmpty().flatMap { it.winners }.map { it.year / 10 * 10 }.distinct().sortedDescending()
    val title = Words.current.text(award.title)
    PageFrame(title, art = true, until = 200.dp, end = {
        if (tab == 1 && decades.size > 1) FilterButton(decade != null) { asks = true }
    }) {
        item("head") {
            PageHead(films?.firstOrNull(), if (award.isAnime) tr("Anime award") else award.shorthand, title, Words.current.text(award.sub), tr("Founded {year}", "year" to award.founded.toString()))
        }
        if (!award.isAnime) item("tabs") { Segments(listOf(tr("Gallery"), tr("Full list")), tab) { tab = it } }
        val none = tr("No winners are catalogued for this award yet.")
        if (tab == 0) {
            val all = films
            if (all != null && all.isEmpty()) item("none") {
                if (held.isEmpty()) Nothing("laurel.leading", none) else Nothing("lock", tr("Locked by this profile's PIN"))
            }
            else {
                item("won") { ShelfHead(tr("Winning films & shows"), Modifier.follows(12.dp), more = if (whole || all != null && all.size <= few) null else { { whole = true } }) }
                titleWall("films", if (whole) all.orEmpty() else all.orEmpty().take(few), across, going = all == null)
                if (!whole && all != null && all.size > few) item("all") {
                    Box(Modifier.fillMaxWidth(), Alignment.Center) { GlassButton(tr("View all {n} winners", "n" to all.size)) { whole = true } }
                }
                listOf(AwardWinner.Role.actor to tr("Celebrated actors"), AwardWinner.Role.director to tr("Acclaimed directors"), AwardWinner.Role.writer to tr("Honored writers")).forEach { (role, heading) ->
                    val faces = awardFaces(people, role, found).map {
                        PersonRef(it.number.toLong(), it.name, it.photo, if (it.wins > 1) tr("{n} wins", "n" to it.wins) else it.work.takeIf { held.isEmpty() })
                    }
                    if (faces.isNotEmpty()) item(role.name) { Shelf(heading, faces, { it.number }) { _, p -> DiscoverFace(p, role.name) } }
                }
            }
        } else {
            val groups = AwardHistory.filtered(history.orEmpty(), decade = decade, text = "")
            if (history == null) item("wait") { Box(Modifier.fillMaxWidth().padding(24.dp), Alignment.Center) { Working() } }
            else if (groups.isEmpty()) item("none") { Nothing("laurel.leading", none) }
            groups.forEach { g ->
                item("cat|${g.id}") { ShelfHead(Words.current.text(g.category.name), Modifier.follows(6.dp)) }
                items(g.winners, { "${g.id}|${it.id}" }) { w ->
                    val imdb = w.imdb?.takeIf { i -> listOf("tt", "kitsu:", "anilist:").any { i.startsWith(it) } }
                    val series = if (award.isAnime) !g.isFilm else g.isSeries
                    val opens = imdb?.let { Meta(id = it, type = if (series) "series" else "movie", name = w.work, releaseInfo = w.year.toString()) }
                    val others = w.recipients.filter { it != w.work }
                    Row(
                        Modifier.then(if (w === g.winners.last()) Modifier else Modifier.follows(0.dp)).fillMaxWidth().then(if (opens != null) Modifier.press { way.open(opens, null) } else Modifier).heightIn(min = 48.dp).padding(horizontal = Theme.inset),
                        Arrangement.spacedBy(14.dp), Alignment.CenterVertically,
                    ) {
                        Text(w.year.toString(), Modifier.alignByBaseline(), color = Theme.inkSubtle, style = Type.subheadline)
                        Column(Modifier.weight(1f).alignByBaseline()) {
                            Text(w.work, style = Type.body.medium)
                            if (others.isNotEmpty()) Text(others.joinToString(", "), color = Theme.inkMuted, style = Type.footnote)
                        }
                        if (opens != null) Symbol("chevron.forward", size = 20.dp, tint = Theme.inkSubtle)
                    }
                }
            }
        }
    }
    FilterSheet(asks, { asks = false }, listOf(FilterPart(tr("Decade"), tr("All years"), decades.map { "$it" to decadeShown(it) }, decade?.toString()) { decade = it?.toInt() }),
        if (decade == null) null else ({ decade = null }))
}
