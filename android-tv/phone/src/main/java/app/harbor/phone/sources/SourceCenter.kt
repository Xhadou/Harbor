package app.harbor.phone.sources

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import app.harbor.core.debrid.PastedLink
import app.harbor.core.debrid.SourceRoute
import app.harbor.core.debrid.TorrentRules
import app.harbor.core.picker.Addon
import app.harbor.core.picker.AddonClient
import app.harbor.core.picker.AnimeSourceNames
import app.harbor.core.picker.AnswersAhead
import app.harbor.core.picker.AskedFacts
import app.harbor.core.picker.AutoChoice
import app.harbor.core.picker.DeadSources
import app.harbor.core.picker.EmbeddedVideo
import app.harbor.core.picker.HTTPClient
import app.harbor.core.picker.MemoryStore
import app.harbor.core.picker.PickDebrid
import app.harbor.core.picker.PlayableHere
import app.harbor.core.picker.PlayedSource
import app.harbor.core.picker.SeasonEpisode
import app.harbor.core.picker.SkipFinder
import app.harbor.core.picker.SourceHistory
import app.harbor.core.picker.SourceQuestion
import app.harbor.core.picker.SourceShelf
import app.harbor.core.picker.Store
import app.harbor.core.picker.StreamChoices
import app.harbor.core.picker.embedded
import app.harbor.core.picker.sourceKey
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.EpisodeHint
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.ScoredStream
import app.harbor.core.streams.SourceSort
import app.harbor.core.streams.StreamEpisode
import app.harbor.core.titles.aired
import app.harbor.phone.base.AutoPick
import app.harbor.phone.base.SourcesRequest
import app.harbor.phone.base.Way
import app.harbor.phone.player.PlaybackRequest
import app.harbor.tv.MacDefaults
import app.harbor.tv.Meta
import app.harbor.tv.isAnime
import app.harbor.tv.playId
import app.harbor.tv.seasonEpisode
import java.io.File
import java.util.Locale
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull

/** What has failed to play since the app was opened, by source: marked in the list, and not picked again. */
class FailedSources {
    var keys by mutableStateOf(emptySet<String>())
        private set

    fun add(s: AddonStream) { s.sourceKey?.let { keys = keys + it } }
    fun remove(s: AddonStream) { s.sourceKey?.let { keys = keys - it } }
    fun clear() { keys = emptySet() }
    fun has(s: AddonStream): Boolean = keys.isNotEmpty() && s.sourceKey in keys
}

/** The ids a video goes by and the names it is checked against, as far as they are known when the search starts. */
data class SourceBrief(
    val request: SourcesRequest,
    val meta: Meta?,
    /** The anime entry its episode was found in. */
    val entry: String?,
    val names: List<String>,
    val question: SourceQuestion,
)

internal val Meta.isFilm: Boolean get() = type == "movie"

/**
 * What is known of a video before its sources are asked for, the one rule for what starts by itself, and what is
 * remembered of what played (use-stream-ids.ts, use-pipeline-result.ts, use-auto-candidates.ts). One for the app,
 * used from the main thread.
 */
class SourceCenter(
    val host: SourceHost,
    /** Lasts as long as the app, on the main thread. */
    val scope: CoroutineScope,
    http: HTTPClient,
    store: Store = MemoryStore(),
    /** Where long lists about anime are kept. */
    folder: File? = null,
    here: () -> PlayableHere? = { null },
) {
    /** What this phone can show, asked once; null: it isn't asked. */
    val here: PlayableHere? by lazy(here)

    val client = AddonClient(http)
    val ahead = AnswersAhead()
    val shelf = SourceShelf()
    /** Until the app is closed. */
    val failed = FailedSources()
    /** What started by itself and turned out dead or a placeholder, for hours after and across launches. */
    val dead = DeadSources(store)
    val history = SourceHistory(store)
    private val anime = AnimeSourceNames(http, store, folder)
    val skipFinder = SkipFinder(anime)

    /** The last titles whose pages were read, the oldest first. */
    private val titles = LinkedHashMap<String, Meta>()

    // The settings

    /** A setting of the profile, else the Mac's default for it. */
    fun setting(field: String): JsonElement? = host.settings?.get(field) ?: MacDefaults.settings[field]
    fun flag(field: String): Boolean = (setting(field) as? JsonPrimitive)?.booleanOrNull == true
    fun word(field: String): String? = (setting(field) as? JsonPrimitive)?.contentOrNull
    val sourceSort: SourceSort get() = word("sourceSort").let { w -> SourceSort.entries.firstOrNull { it.text == w } } ?: SourceSort.default

    /** The services the profile has a key for, as they were when a list was last made. */
    val pickDebrids: List<PickDebrid> get() = host.debrids.desk.services.map { PickDebrid(it.slug, it.name, it.queues) }
    /** Nobody to ask for a source: no addon that finds streams, and no service with a library. */
    val findsNothing: Boolean get() = host.addons.none { it.givesStreams } && host.debrids.desk.isEmpty
    val canOpenSettings: Boolean get() = !host.kid
    val mayAddAddons: Boolean get() = canOpenSettings && host.addonsRefused == null
    /** A source that is only a web page leads anywhere: not for a child. */
    val opensPages: Boolean get() = !host.kid
    val canDownload: Boolean get() = !host.kid && host.downloads != null

    /** The addon as installed, by its own id or by one it goes by. */
    fun addon(like: String): Addon? = host.addons.firstOrNull { it.id == like } ?: host.addons.firstOrNull { PlayedSource.identity(it.id) == PlayedSource.identity(like) }

    // A title's page

    /** Its details, kept while they are among the last forty. */
    suspend fun meta(title: Meta): Meta? {
        known(title)?.let { return it }
        val m = try { host.meta(title) } catch (e: CancellationException) { throw e } catch (_: Exception) { null } ?: return null
        keep(m, title.id)
        return m
    }

    private fun known(title: Meta): Meta? = titles[title.id]
        // What an addon lists may have its sources in the details, which its list doesn't say.
        ?: title.takeIf { it.videos.isNotEmpty() || (it.released != null && it.origin == null) }

    /** A title's details, however they were come by. `id`: the one it was asked for. */
    fun keep(m: Meta, id: String) {
        for (k in setOf(id, m.id)) { titles.remove(k); titles[k] = m }
        while (titles.size > 40) titles.remove(titles.keys.first())
    }

    // What to ask for

    fun video(r: SourcesRequest, m: Meta?): StreamEpisode? {
        if (r.title.isFilm) return null
        val v = r.episode ?: m?.videos?.firstOrNull { it.id == r.videoId }
        val (season, episode) = v?.let { it.season to it.episode } ?: seasonEpisode(r.title.id, r.videoId) ?: return null
        val aired = v?.aired
        return StreamEpisode(season, episode, imdbSeason = aired?.season, imdbEpisode = aired?.episode, kitsuStreamId = r.videoId.takeIf(kitsu::matches), videoId = r.videoId)
    }

    private fun facts(b: SourceBrief, m: Meta?): AskedFacts {
        val r = b.request
        val id = r.title.id
        val imdb = if (id.startsWith("tt")) id.substringBefore(':') else m?.imdb_id?.takeIf { it.startsWith("tt") }
        val e = video(r, m)
        val origin = m?.origin ?: r.title.origin
        val from = origin?.let { o -> host.addons.firstOrNull { it.origin == o } }
        val f = AskedFacts.of(
            id, r.title.type, e, imdb, verified = imdb != null, entry = b.entry,
            // A show whose video says nothing of its number is asked for by that video's id.
            defaultVideo = if (r.videoId != id) r.videoId else m?.defaultVideo, prefersImdb = flag("animePreferImdbStreams"),
            native = AskedFacts.isAddonOwn(id, m?.type ?: r.title.type, origin), origin = origin,
        )
        val s = f.season
        val n = f.episode
        val me = host.profile
        return f.copy(
            originId = from?.id, embedded = own(m, id, r.videoId, e, from),
            released = m?.released ?: r.title.released, runtime = minutes(m?.runtime ?: r.title.runtime)?.toDouble(),
            titles = if (f.isAnime) b.names.ifEmpty { null }?.let { listOf(r.title.name) + it } else m?.name?.takeIf { it.isNotEmpty() && it != r.title.name }?.let(::listOf),
            group = if (me != null && s != null && n != null && n > 1 && e != null) history.played(me, id, s, n - 1)?.releaseGroup else null,
        )
    }

    /** The sources a title's details hold for the video. */
    private fun own(m: Meta?, id: String, videoId: String, e: StreamEpisode?, from: Addon?): List<AddonStream> {
        if (m == null || m.videos.none { !it.streams.isNullOrEmpty() }) return emptyList()
        val videos = m.videos.map { EmbeddedVideo(it.id, it.season, it.episode, it.streams.orEmpty()) }
        return embedded(videos, id, videoId.takeIf { e != null }, e?.let { SeasonEpisode(it.season, it.episode) }, from)
    }

    /** The title's details, waited for only where the ids to ask for are in them, and the anime entry of the episode. */
    private suspend fun placed(r: SourcesRequest): Pair<Meta?, String?> {
        val id = r.title.id
        val listing = SourceHistory.isAnimeListing(id)
        var m = known(r.title)
        if (m == null && (!id.startsWith("tt") || r.title.origin != null || (!r.title.isFilm && video(r, null) == null))) m = withTimeoutOrNull(8_000) { meta(r.title) }
        val genres = r.title.genres.ifEmpty { m?.genres.orEmpty() }
        val known = listing || isAnime(id, genres)
        val e = video(r, m) ?: return m to null
        if (listing || AnimeSourceNames.eligible(id, e) || known || genres.isEmpty() || genres.any { "animation" in it.lowercase(Locale.ROOT) }) {
            return m to anime.entry(id, m?.imdb_id, e, r.title.name, known)
        }
        return m to null
    }

    suspend fun brief(r: SourcesRequest): SourceBrief {
        val id = r.title.id
        val (m, entry) = placed(r)
        val names = if (SourceHistory.isAnimeListing(id)) anime.kitsu(id)?.let { anime.names(it) }.orEmpty() else emptyList()
        val b = SourceBrief(r, m, entry, names, SourceQuestion(r.title.type, listOf(r.videoId)))
        return b.copy(question = facts(b, m).question)
    }

    fun asked(r: SourcesRequest): StreamChoices.Asked {
        val at = if (r.title.isFilm) null else r.episode?.let { it.season to it.episode } ?: seasonEpisode(r.title.id, r.videoId)
        return StreamChoices.Asked(r.title.type, r.title.id, r.title.name, r.title.releaseInfo?.take(4)?.toIntOrNull(), r.title.genres, at?.first, at?.second)
    }

    /** What the answers are checked against, with what the title's details added since. */
    fun asked(b: SourceBrief): StreamChoices.Asked {
        val m = b.meta ?: known(b.request.title)
        val t = b.request.title
        val r = b.request.copy(title = t.copy(genres = t.genres.ifEmpty { m?.genres.orEmpty() }, releaseInfo = t.releaseInfo ?: m?.releaseInfo))
        return asked(r).copy(facts = facts(b, m))
    }

    /**
     * Asks the addons for what Play would start while it is still being looked at, where the profile wants Play to
     * be quick (stream-prefetch.tsx).
     */
    fun lookAhead(r: SourcesRequest) {
        if (!flag("instantPlay") && !flag("instantPlaybackPreparation")) return
        if (host.downloads?.saved(r.title.id, r.videoId) != null) return
        scope.launch {
            host.addonsKnown()
            val b = brief(r)
            if (asked(b).facts?.embedded?.isNotEmpty() != true) client.askAhead(host.addons, b.question, StreamChoices.of(host.settings), ahead)
        }
    }

    // What starts by itself

    /** The source the season keeps to, where the profile wants one. */
    fun keptSource(r: SourcesRequest): PlayedSource? {
        if (!flag("seasonSourceLock") || (r.title.isFilm && !SourceHistory.isAnimeListing(r.title.id))) return null
        return history.season(r.title.id, asked(r).season)
    }

    /** What this very video was last played from. */
    fun playedSource(r: SourcesRequest): PlayedSource? = host.profile?.let { me -> asked(r).let { history.played(me, r.title.id, it.season, it.episode) } }

    /** The rule for Play and for the next episode. */
    fun choice(r: SourcesRequest, auto: AutoPick, facts: AskedFacts?, names: List<String> = emptyList()): AutoChoice {
        val listing = SourceHistory.isAnimeListing(r.title.id) && !r.title.isFilm
        val at = asked(r)
        val anime = facts?.isAnime ?: isAnime(r.title.id, r.title.genres)
        val kept = keptSource(r)
        val me = host.profile
        return AutoChoice(
            name = r.title.name, titles = if (names.isEmpty()) emptyList() else listOf(r.title.name) + names,
            season = if (listing) null else at.season, episode = if (listing) null else at.episode, isAnime = anime,
            unchecked = StreamChoices.of(host.settings).safety == StreamChoices.Safety.off, languages = AutoChoice.languages(host.settings, anime, null),
            prefers1080 = host.kid, prefersPacks = flag("seasonSourceLock") && !r.title.isFilm,
            played = if (auto.last && flag("rememberLastStream")) playedSource(r) else null,
            series = kept ?: if (auto.best && flag("keepSourceNextEpisode") && !r.title.isFilm && me != null) history.last(me, r.title.id) else null,
            locked = kept != null, knownOnly = !auto.best, dead = dead.list, failed = failed.keys, here = here, smaller = host.sparesData,
        ).taking(host.addons)
    }

    /** What Play may start without asking; null shows the list. */
    fun autoPick(r: SourcesRequest): AutoPick? =
        AutoPick(last = flag("rememberLastStream") && playedSource(r) != null, season = keptSource(r) != null, best = flag("instantPlay")).takeIf { it.last || it.season || it.best }

    /** Whether this may start by itself: on a phone every torrent but those a service holds waits for a press. */
    fun mayStart(s: ParsedStream): Boolean = SourceRoute.startsItself(s, host.debrids.desk.slugs, TorrentRules(), consent = false)

    /** The first of `list` that needs no question, with those to try after it. */
    fun starting(list: List<ScoredStream>): Pair<ScoredStream, List<ScoredStream>>? = list.filter { mayStart(it.parsed) }.let { able -> able.firstOrNull()?.let { it to able.drop(1) } }

    /** The search for what to start `r` with, ended: found as Play finds it. */
    suspend fun automatic(r: SourcesRequest, auto: AutoPick = AutoPick(last = true, season = true, best = true)): SourceDesk =
        SourceDesk(this).also { it.run(r, partial = false, auto = auto) }

    // Playing

    /** Play on a title, an episode or a Continue Watching card: what is saved, the source the settings pick, or the list. */
    fun launch(r: SourcesRequest, way: Way) {
        val saved = if (r.download) null else host.downloads?.saved(r.title.id, r.videoId)
        if (saved != null) return host.play(saved)
        way.sources = r.copy(auto = if (r.download || r.season.isNotEmpty()) null else autoPick(r))
    }

    /** `others`: what to try when `s` was started by itself and doesn't come up. */
    fun play(s: ScoredStream, r: SourcesRequest, meta: Meta?, others: List<ScoredStream>? = null, standsIn: Boolean = false) =
        host.play(request(s.parsed, r, meta, others, standsIn))

    /** The player's request. Its title is the page's own with all that is known of it: the episodes come from there. */
    fun request(s: ParsedStream, r: SourcesRequest, meta: Meta?, others: List<ScoredStream>? = null, standsIn: Boolean = false): PlaybackRequest {
        val m = meta ?: known(r.title)
        val title = m?.copy(
            id = r.title.id, type = r.title.type, name = r.title.name.ifEmpty { m.name }, poster = r.title.poster ?: m.poster, background = m.background ?: r.title.background,
            videos = m.videos.ifEmpty { listOfNotNull(r.episode) },
        ) ?: r.title.copy(videos = r.title.videos.ifEmpty { listOfNotNull(r.episode) })
        val imdb = listOf(m?.imdb_id, m?.id).firstOrNull { it?.startsWith("tt") == true } ?: r.videoId
        return PlaybackRequest(title, playId(r.title.id, imdb), r.videoId, filmSource(s), others.orEmpty().map { filmSource(it.parsed) }, auto = others != null, standsIn = standsIn, startMs = r.startMs)
    }

    fun filmSource(s: ParsedStream) = filmSource(s, pickDebrids)

    /** The episode a service is to look for in a torrent. */
    fun hint(r: PlaybackRequest): EpisodeHint? =
        if (r.isMovie) null else (r.episode?.let { it.season to it.episode } ?: seasonEpisode(r.title.id, r.videoId))?.let { EpisodeHint(it.first, it.second) }

    /** Every source that plays, picked by hand or not. */
    fun noteHistory(r: PlaybackRequest) {
        val s = r.source.raw as? ParsedStream ?: return
        val me = host.profile ?: return
        if (PastedLink.isOwnId(r.title.id)) return
        val at = hint(r)
        history.note(PlayedSource.of(s), me, r.title.id, at?.season, at?.episode, locks = flag("seasonSourceLock"), standsIn = r.standsIn)
    }

    /** It was a clip in place of the film. */
    fun dropHistory(r: PlaybackRequest) {
        val s = r.source.raw as? ParsedStream ?: return
        val at = hint(r)
        history.drop(s, host.profile ?: return, r.title.id, at?.season, at?.episode)
    }

    /** The one marked in a list: what this video was played from, else what the show is. */
    fun playedLast(list: List<ScoredStream>, r: SourcesRequest): ScoredStream? {
        playedSource(r)?.remembered(list)?.let { return it }
        val me = host.profile
        if (r.title.isFilm || me == null) return null
        val series = keptSource(r) ?: history.last(me, r.title.id) ?: return null
        return series.nearest(list, series::isRelease)
    }

    internal companion object {
        private val kitsu = Regex("kitsu:\\d+:\\d+")
        private val numbers = Regex("\\d+")

        /** "2h 10min", "130 min". */
        fun minutes(runtime: String?): Int? {
            val n = numbers.findAll(runtime ?: return null).mapNotNull { it.value.toIntOrNull() }.toList()
            return (if ('h' in runtime && n.isNotEmpty()) n[0] * 60 + (n.getOrNull(1) ?: 0) else n.firstOrNull())?.takeIf { it > 0 }
        }
    }
}

/** Null in the gallery, where nothing can be looked for. */
val LocalSources = staticCompositionLocalOf<SourceCenter?> { null }
