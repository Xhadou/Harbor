package app.harbor.phone.pages.title

import app.harbor.core.titles.episodeStill
import app.harbor.phone.look.bold
import app.harbor.phone.look.medium
import app.harbor.phone.look.semibold
import android.os.Build
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import app.harbor.core.base.tr
import app.harbor.core.titles.CommentsModel
import app.harbor.core.titles.EpisodeText
import app.harbor.core.titles.ReleaseDates
import app.harbor.core.titles.TitleState
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Page
import app.harbor.phone.look.Art
import app.harbor.phone.look.Banner
import app.harbor.phone.look.CardSize
import app.harbor.phone.look.LocalPageWidth
import app.harbor.phone.look.MainButton
import app.harbor.phone.look.RoundButton
import app.harbor.phone.look.Shelf
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.backdrop
import app.harbor.phone.look.press
import app.harbor.phone.pages.PageFrame
import app.harbor.tv.Meta
import app.harbor.tv.Video

/** An episode's own page. */
@Composable
fun EpisodePage(title: Meta, video: Video, meta: Meta?) {
    val desk = LocalTitles.current
    val way = LocalWay.current
    val scope = rememberCoroutineScope()
    // The show's model, for where the episode was left and whether it was watched.
    val model = remember(title.id, video.id) { desk.title(scope, meta ?: title, video.id) }
    val state = model?.state?.collectAsState()?.value ?: TitleState(meta ?: title)
    val covered = way.sources != null || way.film != null
    LaunchedEffect(model, covered) { if (model != null && !covered) model.load() }
    val extra by produceState<EpisodeExtra?>(null, video.id) { value = desk.episodePage(state.meta, video) }
    val talk = remember(video.id) { if (desk.kid) null else desk.comments(scope, state.meta, video) }
    var talking by remember { mutableStateOf<CommentsModel?>(null) }
    var revealed by rememberSaveable(video.id) { mutableStateOf(false) }

    val watched = video.key in state.watched
    val veiled = desk.flag("hideSpoilers") && desk.flag("blurEpisodes") && !revealed && !watched
    val width = LocalPageWidth.current
    val tall = min(520.dp, width * 1.1f)
    val name = extra?.note?.name?.takeIf { it.isNotBlank() } ?: video.label
    val ahead = (ReleaseDates.days(video.released, desk.today()) ?: 0) > 0
    val art = if (veiled) title.backdrop else episodeStill(extra?.note?.still ?: video.thumbnail, desk.flag("hdEpisodeImages")) ?: title.backdrop

    PageFrame(name, art = true, until = tall - 210.dp) {
        item("hero") {
            Banner(art, tall) {
                Column(
                    Modifier.align(Alignment.BottomCenter).padding(horizontal = Theme.inset).widthIn(max = 520.dp),
                    Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally,
                ) {
                    Box(Modifier.press { way.open(Page.Title(title), null) }.heightIn(min = 48.dp), Alignment.Center) {
                        Text(title.name, color = Color.White.copy(alpha = 0.72f), style = Type.subheadline.semibold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    Text(name, style = Type.title.bold, textAlign = TextAlign.Center, maxLines = 3, overflow = TextOverflow.Ellipsis)
                    Text(line(video, extra, watched, ahead), color = Color.White.copy(alpha = 0.72f), style = Type.subheadline.medium, textAlign = TextAlign.Center, maxLines = 2)
                    Row(Modifier.padding(top = 4.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                        if (ahead) {
                            val act = MainAct.of(false, video, begun = false, upcoming = true, soon = EpisodeWords.ahead(video.released, desk.today()))
                            MainButton(act.words, Modifier.weight(1f), symbol = act.symbol) { way.play(state, desk, video, list = true) }
                        } else {
                            MainButton(if (desk.resumeMs(state, video.id) != null) tr("Resume") else tr("Play Episode"), Modifier.weight(1f), symbol = "play.fill") { way.play(state, desk, video) }
                            // There are none yet of one that isn't out.
                            RoundButton("list.bullet", tr("Sources")) { way.play(state, desk, video, list = true) }
                        }
                        if (veiled) RoundButton("eye", tr("Reveal episode artwork")) { revealed = true }
                    }
                }
            }
        }
        val words = extra?.note?.overview?.takeIf { it.isNotBlank() } ?: video.overview
        if (!words.isNullOrBlank()) item("story") { StoryPart(words) }
        val guests = refs(extra?.guests.orEmpty()).filter { it.number != 0L }
        if (guests.isNotEmpty()) item("guests") { PeopleShelf(tr("Guest Stars · {n}", "n" to guests.size), guests, "guests ${video.id}") }
        val stills = extra?.stills.orEmpty()
        // Without a blur they are left out rather than shown.
        if (stills.isNotEmpty() && !(veiled && Build.VERSION.SDK_INT < 31)) item("stills") {
            val w = CardSize.wide(LocalPageWidth.current)
            Shelf(tr("Stills"), stills, { it }) { _, url ->
                Box(Modifier.size(w, w * 9f / 16f).clip(Theme.cardShape)) { Art(url, w, Modifier.fillMaxSize().then(if (veiled) Modifier.blur(20.dp) else Modifier)) }
            }
        }
        if (talk != null) item("talk") { MoreRow(tr("Trakt Comments"), null, Modifier.padding(horizontal = Theme.inset)) { talking = talk } }
    }
    CommentsSheet(talking) { talking = null }
}

private fun line(v: Video, extra: EpisodeExtra?, watched: Boolean, ahead: Boolean): String {
    val score = extra?.score ?: extra?.note?.vote
    val date = EpisodeText.date(v.released)
    return TitleLine.joined(
        EpisodeWords.number(v), if (watched) tr("Watched") else null, date?.let { if (ahead) it else tr("Aired {date}", "date" to it) },
        extra?.note?.runtime?.let { tr("{n} min", "n" to it) },
        score?.let { "${if (extra?.score != null) "IMDb" else "TMDB"} " + String.format(java.util.Locale.US, "%.1f", it) },
    )
}
