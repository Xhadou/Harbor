package app.harbor.phone.pages.title

import app.harbor.phone.look.ActFace
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import app.harbor.core.base.tr
import app.harbor.core.downloads.DownloadItem
import app.harbor.core.titles.EpisodesModel
import app.harbor.core.titles.TitleState
import app.harbor.phone.look.ActLabel
import app.harbor.phone.look.MenuButton
import app.harbor.phone.look.MenuItem
import kotlinx.coroutines.flow.StateFlow

/** A film's file, or a show's: the episode Play means, or its season. */
@Composable
internal fun DownloadButton(all: StateFlow<List<DownloadItem>>, state: TitleState, episodes: EpisodesModel?, modifier: Modifier = Modifier) {
    val desk = LocalTitles.current
    val m = state.meta
    val episode = state.opening?.episode
    val now by all.collectAsState()
    val item = remember(now, m.id, episode?.id) { desk.saved(m, episode?.id ?: m.id) }
    if (state.isMovie && item == null) {
        ActLabel("arrow.down", tr("Download"), modifier) { (desk.downloads(m, null).firstOrNull() as? MenuItem.Deed)?.go?.invoke() }
        return
    }
    val items = {
        buildList {
            if (state.isMovie || episode != null) addAll(desk.downloads(m, episode).map { d ->
                if (item == null && episode != null && d is MenuItem.Deed) d.copy(words = "${EpisodeWords.number(episode)} · ${episode.label}") else d
            })
            episodes?.items()?.map { it.video }?.let { desk.seasonDownload(m, it) }?.let(::add)
        }
    }
    val pct = ((item?.ratio ?: 0.0) * 100).toInt()
    val (symbol, words) = when (item?.status) {
        DownloadItem.Status.downloading -> "arrow.down.circle.dotted" to "$pct%"
        DownloadItem.Status.paused -> "pause.circle" to tr("Paused")
        DownloadItem.Status.done -> "checkmark.circle.fill" to tr("Downloaded")
        DownloadItem.Status.error, DownloadItem.Status.interrupted -> "arrow.clockwise" to tr("Retry")
        else -> "arrow.down" to tr("Download")
    }
    val label = if (item?.status == DownloadItem.Status.downloading) tr("Downloading {pct}%", "pct" to pct) else words
    MenuButton(items, label, modifier, enabled = state.isMovie || state.arrived) { ActFace(symbol, words, Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = label }) }
}
