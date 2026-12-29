package app.harbor.phone.pages.title

import android.Manifest
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.downloads.SeasonDownload
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.SourceDescription
import app.harbor.phone.base.SourcesRequest
import app.harbor.phone.downloads.PhoneDownloads
import app.harbor.phone.look.Detents
import app.harbor.phone.look.HarborSheet
import app.harbor.phone.look.MainButton
import app.harbor.phone.look.Says
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.Working
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

/**
 * A season to save: each episode from its best source, or all of it out of one package where a service has one
 * (SeasonDownloadSheet.swift). `season` is kept by the caller, so that what it does goes on with the sheet gone.
 */
@Composable
fun SeasonDownloadSheet(request: SourcesRequest, season: SeasonDownload, onClose: () -> Unit) = HarborSheet(true, onClose, Detents.Fits) {
    val context = LocalContext.current
    val downloads = remember { PhoneDownloads.get(context) }
    val state by season.shown.collectAsState()
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {}
    LaunchedEffect(season) { if (season.shown.value.packs == null) season.load() }

    // The sheet goes at once, and what comes of it is said over the page.
    fun go(begin: () -> Unit) {
        val who = downloads.owner
        begin()
        downloads.ask { ask.launch(Manifest.permission.POST_NOTIFICATIONS) }
        Says.say(season.shown.value.note ?: tr("Preparing download"), "arrow.down")
        onClose()
        downloads.scope.launch {
            season.shown.first { !it.each && it.working == null }
            if (downloads.owner == who) season.shown.value.note?.let { Says.say(it, "arrow.down") }
        }
    }

    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = Theme.inset).padding(top = 8.dp, bottom = 12.dp), Arrangement.spacedBy(20.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(request.title.name, style = Type.title)
            val name = request.season.firstOrNull()?.let { tr("Season {n}", "n" to it.season) } ?: tr("this season")
            val count = request.season.size
            Text("$name · ${if (count == 1) tr("{n} episode", "n" to 1) else tr("{n} episodes", "n" to count)}", color = Theme.inkMuted, style = Type.subheadline)
        }
        MainButton(tr("Download this season"), symbol = "arrow.down") { go { season.takeEach() } }
        val packs = state.packs
        if (packs == null) Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
            Working(size = 16.dp)
            Text(tr("Searching sources…"), color = Theme.inkMuted, style = Type.footnote)
        } else if (packs.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(tr("Choose one season package. Harbor will match and download every available episode from it."), color = Theme.inkMuted, style = Type.footnote)
            Column(Modifier.clip(RoundedCornerShape(22.dp)).background(Theme.elevated)) {
                for (s in packs) Pack(s.parsed) { go { season.take(s.parsed) } }
            }
        }
    }
}

@Composable
private fun Pack(s: ParsedStream, take: () -> Unit) {
    val facts = SourceDescription.facts(s)
    Column(Modifier.fillMaxWidth().clickable(onClick = take).heightIn(min = 48.dp).padding(horizontal = 16.dp, vertical = 10.dp), Arrangement.spacedBy(2.dp)) {
        Text(facts.quality, style = Type.headline)
        Text((facts.facts + s.stream.addonName).joinToString(" · "), color = Theme.inkMuted, style = Type.footnote)
    }
}
