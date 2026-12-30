package app.harbor.phone.sources

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.base.tr
import app.harbor.core.debrid.MagnetLink
import app.harbor.core.debrid.MagnetSearch
import app.harbor.core.debrid.PastedLink
import app.harbor.core.debrid.TorrentSource
import app.harbor.core.picker.PickTrouble
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.StreamParser
import app.harbor.phone.base.SourcesRequest
import app.harbor.tv.Meta
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * A link pasted into the search field: what it is, and playing it (magnet-card.tsx, url-card.tsx). A torrent goes
 * to a debrid service, which finds the file itself.
 */
class PastedLinks(private val center: SourceCenter) {
    sealed interface Phase {
        data object Idle : Phase
        data object Starting : Phase
        data class Failed(val words: String) : Phase
    }

    /** The title a torrent's name was read as. */
    data class Match(val title: Meta, val season: Int? = null, val episode: Int? = null, val episodeName: String? = null)

    var link by mutableStateOf<PastedLink?>(null)
        private set
    var phase by mutableStateOf<Phase>(Phase.Idle)
        private set
    var match by mutableStateOf<Match?>(null)
        private set
    private var naming: Job? = null
    private var starting: Job? = null
    private val names = MagnetSearch<Meta>({ center.host.search("movie", it) }, { center.host.search("series", it) }, { it.name }, { it.releaseInfo })

    /** The field's words, at every change. */
    fun typed(text: String) {
        val new = PastedLink.of(text)
        if (new == link) return
        naming?.cancel(); starting?.cancel()
        link = new; phase = Phase.Idle; match = null
        val m = (new as? PastedLink.Magnet)?.link ?: return
        naming = center.scope.launch {
            delay(150)
            val hit = names.title(m) ?: return@launch
            match = Match(hit.meta, hit.season, hit.episode)
            val s = hit.season ?: return@launch
            val e = hit.episode ?: return@launch
            val name = center.meta(hit.meta)?.videos?.firstOrNull { it.season == s && it.episode == e }?.let { it.title ?: it.name }
            if (!name.isNullOrEmpty()) match = match?.copy(episodeName = name)
        }
    }

    fun cancel() { starting?.cancel(); phase = Phase.Idle }

    fun play() {
        when (val l = link) {
            is PastedLink.Video -> {
                val file = PastedLink.fileName(l.address)
                val name = file ?: tr("Direct stream")
                start(StreamParser.parse(AddonStream(addonId = "", addonName = tr("Direct link"), title = file, url = l.address)), name)
            }
            is PastedLink.Magnet -> l.link?.let { play(it, null) }
            null -> {}
        }
    }

    /** One file of the torrent, where somebody lists them. */
    fun play(file: TorrentSource.File) { (link as? PastedLink.Magnet)?.link?.let { play(it, file) } }

    private fun play(m: MagnetLink, file: TorrentSource.File?) {
        if (phase == Phase.Starting) return
        phase = Phase.Starting
        starting = center.scope.launch {
            val source = StreamParser.parse(m.stream(file))
            val desk = center.host.debrids.current()
            PickTrouble.code(source.stream, services = !desk.isEmpty, peers = false)?.let { phase = Phase.Failed(PickerWords.trouble(it)); return@launch }
            val hit = match
            if (hit == null) { phase = Phase.Idle; return@launch start(source, m.shown) }
            // The file's own name knows better which episode it is than the name of the whole.
            val read = file?.let { MagnetLink.episode(it.path) }
            val season = read?.season ?: hit.season
            val episode = read?.episode ?: hit.episode
            val meta = center.meta(hit.title)
            phase = Phase.Idle
            val t = hit.title
            val video = if (t.isFilm) null else meta?.videos?.firstOrNull { it.season == season && it.episode == episode }
            val id = video?.id ?: if (!t.isFilm && season != null && episode != null) "${t.id}:$season:$episode" else t.id
            center.host.play(center.request(source, SourcesRequest(t, id, video), meta))
        }
    }

    /** Something nobody knows the title of. */
    private fun start(s: ParsedStream, name: String) {
        val own = Meta(id = link?.ownId ?: return, type = "movie", name = name)
        center.host.play(center.request(s, SourcesRequest(own, own.id), own))
    }
}

/** "Dune · 2021 · 1080p" */
val MagnetLink.shown: String get() {
    val r = reading ?: return plainName ?: tr("Magnet stream")
    val s = r.season
    val e = r.episode
    val at = if (s != null && e != null) tr("S{season} · E{episode}", "season" to s, "episode" to e) else r.year?.toString()
    return SourceWords.joined(listOf(r.title, at, r.resolution))
}
