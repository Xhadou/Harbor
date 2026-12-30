package app.harbor.phone.pages.sources

import android.Manifest
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.Crossfade
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.downloads.SeasonDownload
import app.harbor.core.streams.ScoredStream
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.SourcesRequest
import app.harbor.phone.downloads.PhoneDownloads
import app.harbor.phone.look.GlassButton
import app.harbor.phone.look.Motion
import app.harbor.phone.look.SheetHead
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.Working
import app.harbor.phone.look.here
import app.harbor.phone.pages.title.SeasonDownloads
import app.harbor.phone.sources.LocalSources
import app.harbor.phone.sources.SourceDesk
import app.harbor.phone.sources.SourceFinder
import app.harbor.phone.sources.SourceSeason
import app.harbor.phone.sources.episodeLine
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.drop

/**
 * Where a video's sources are found and picked, half over the page it was asked from. While Play looks for one by
 * itself it only says so. The sheet itself is `MainTabs`'.
 */
@Composable
fun SourcesSheet(request: SourcesRequest) {
    val way = LocalWay.current
    val center = LocalSources.current ?: return SheetHead(request.title.name, { way.sources = null })
    val context = LocalContext.current
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {}
    val finder = remember(request, center) { SourceFinder(request, center) }
    Searches(finder) { pick, others ->
        // It may have been closed at the last moment, and be on its way down.
        if (way.sources === request) {
            center.play(pick, finder.filled, finder.meta, others)
            way.sources = null
        }
    }

    fun pick(s: ScoredStream) {
        if (request.download) {
            if (!finder.saves(s)) return
            way.sources = null
            PhoneDownloads.get(context).ask { ask.launch(Manifest.permission.POST_NOTIFICATIONS) }
        } else {
            center.play(s, finder.filled, finder.meta)
            // The film goes over the list, which is there again after it, and starts nothing by itself then.
            way.sources = request.copy(auto = null, startMs = null)
        }
    }

    val spec = Motion.open.here<Float>()
    AnimatedContent(finder.stage == SourceFinder.Stage.Looking, transitionSpec = { fadeIn(spec) togetherWith fadeOut(spec) }, label = "sources") { looks ->
        if (looks) Looking(finder.filled, finder.desk) { finder.leaveToViewer() } else Column(Modifier.fillMaxWidth()) {
            SheetHead(if (request.download) tr("Download") else tr("Sources"), { way.sources = null }) {
                if (finder.stage == SourceFinder.Stage.List && finder.state.all.isNotEmpty()) SourceFilterMenu(finder)
            }
            SourceRows(finder, ::pick)
        }
    }
}

/** A season to save. What is begun there goes on with the sheet gone. */
@Composable
fun SeasonSheet(request: SourcesRequest) {
    val way = LocalWay.current
    val center = LocalSources.current ?: return
    val downloads = center.host.downloads ?: return
    val season = remember(request, center) { SeasonDownload(SourceSeason(center, request), downloads, request.title, request.season, center.scope) }
    SeasonDownloads(request, season) { way.sources = null }
}

/** Runs the finder's search, again whenever it is turned, and shows what comes in. */
@Composable
internal fun Searches(finder: SourceFinder, plays: (ScoredStream, List<ScoredStream>) -> Unit = { _, _ -> }) {
    LaunchedEffect(finder, finder.turn) { finder.search(plays) }
    LaunchedEffect(finder) { snapshotFlow { finder.desk.found }.drop(1).collectLatest { finder.take() } }
}

/** The part of a sheet that shows while it stands at half height, under its handle. */
@Composable
internal fun halfRoom(): Dp = with(LocalDensity.current) { LocalWindowInfo.current.containerSize.height.toDp() } / 2 - 40.dp

/** Play looks for a source by itself. */
@Composable
private fun Looking(request: SourcesRequest, desk: SourceDesk, list: () -> Unit) {
    Column(
        Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).heightIn(min = halfRoom()).padding(horizontal = Theme.inset, vertical = 12.dp),
        Arrangement.spacedBy(14.dp, Alignment.CenterVertically), Alignment.CenterHorizontally,
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(3.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(request.title.name, style = Type.headline, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
            request.episodeLine?.let { Text(it, color = Theme.inkMuted, style = Type.subheadline, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis) }
        }
        Working(Modifier.padding(vertical = 6.dp), 34.dp)
        Crossfade(desk.awaited?.let { tr("Waiting for {name}…", "name" to it) } ?: tr("Searching sources…"), animationSpec = Motion.quick.here(), label = "asked") {
            Text(it, Modifier.fillMaxWidth(), Theme.inkMuted, style = Type.footnote, textAlign = TextAlign.Center)
        }
        GlassButton(tr("Sources"), symbol = "list.bullet", go = list)
    }
}
