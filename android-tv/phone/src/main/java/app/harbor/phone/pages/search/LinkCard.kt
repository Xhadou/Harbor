package app.harbor.phone.pages.search

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.debrid.PastedLink
import app.harbor.core.debrid.TorrentSource
import app.harbor.phone.look.Art
import app.harbor.phone.look.GlassButton
import app.harbor.phone.look.LineLook
import app.harbor.phone.look.LineSize
import app.harbor.phone.look.MainButton
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.press

/** A link that was pasted into the field: what it is, and Play. */
@Composable
fun LinkCard(desk: LinkDesk) {
    val link = desk.link ?: return
    if (link is PastedLink.Magnet && link.link == null) return Nothing("link", tr("That does not look like a valid magnet link or infohash."))
    val address = (link as? PastedLink.Video)?.address
    val match = desk.match
    val phase = desk.phase
    val name = if (address != null) fileName(address) ?: tr("Direct stream") else match?.title?.name ?: (link as PastedLink.Magnet).link?.let { it.reading?.title ?: it.plainName ?: it.infoHash }.orEmpty()
    val season = match?.season
    val episode = match?.episode
    val line = when {
        phase is LinkDesk.Phase.Failed -> phase.words
        address != null -> listOfNotNull(tr("Direct link"), runCatching { java.net.URI(address).host }.getOrNull()).joinToString(" · ")
        match == null -> tr("Torrent link")
        season == null || episode == null -> listOfNotNull(tr("Torrent link"), match.title.releaseInfo).joinToString(" · ")
        else -> listOfNotNull(tr("S{season} · E{episode}", "season" to season, "episode" to episode), match.episodeName).joinToString(" · ")
    }
    Column(Modifier.fillMaxWidth().padding(horizontal = Theme.inset).padding(top = 12.dp), Arrangement.spacedBy(20.dp)) {
        LineLook(name, line = line) {
            if (match != null) Box(Modifier.size(LineSize.picture, LineSize.picture * 1.5f).clip(RoundedCornerShape(8.dp))) { Art(match.title.poster, LineSize.picture * 1.5f, Modifier.size(LineSize.picture, LineSize.picture * 1.5f)) }
            else Box(Modifier.size(LineSize.picture).background(Theme.surface, RoundedCornerShape(12.dp)), Alignment.Center) { Symbol(if (address == null) "square.stack.3d.down.right" else "link") }
        }
        if (phase is LinkDesk.Phase.Picking) Files(desk, phase.files)
        else MainButton(tr("Play"), symbol = "play.fill", busy = phase == LinkDesk.Phase.Starting) { desk.play() }
    }
}

/** The name of the file an address ends in; null where it ends in none. */
private fun fileName(address: String): String? =
    runCatching { java.net.URI(address).path }.getOrNull()?.substringAfterLast('/')?.takeIf { '.' in it }

@Composable
private fun Files(desk: LinkDesk, files: List<TorrentSource.File>) = Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(tr("{count} playable files", "count" to files.size), Modifier.weight(1f), style = Type.headline)
        GlassButton(tr("common.cancel")) { desk.cancel() }
    }
    for (f in files) Row(Modifier.fillMaxWidth().press(to = 0.98f) { desk.play(f) }.heightIn(min = 48.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
        Symbol("play.fill", size = 18.dp, tint = Theme.inkMuted)
        Text(f.path.substringAfterLast('/'), Modifier.weight(1f), style = Type.subheadline)
    }
}
