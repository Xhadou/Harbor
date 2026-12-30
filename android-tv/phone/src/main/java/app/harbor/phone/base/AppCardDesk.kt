package app.harbor.phone.base

import android.content.Intent
import android.net.Uri
import androidx.compose.runtime.mutableStateMapOf
import app.harbor.core.titles.PosterService
import app.harbor.core.base.tr
import app.harbor.phone.look.Says
import app.harbor.phone.look.backdrop
import app.harbor.phone.look.isMovie
import app.harbor.phone.pages.title.quietly
import app.harbor.phone.pages.trailers.TrailerPlayer
import app.harbor.tv.AppModel
import app.harbor.tv.Meta
import app.harbor.tv.Stremio
import app.harbor.tv.Trailers
import app.harbor.tv.Video
import app.harbor.tv.openingEpisode
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.coroutines.launch

/** Cards and menus joined to the model, for the profile that is on. */
class AppCardDesk(private val mine: ProfileParts) : CardDesk() {
    private val app: AppModel get() = mine.app
    private val way: Way get() = mine.all.way

    // Filled in by whoever has them; until then the title's page is opened, or nothing is offered.
    var marksShow: ((title: Meta, seen: Boolean) -> Unit)? = null
    var showSeen: (Meta) -> Boolean = { false }
    /** The model's own answer, which it works out anew each time, until something remembers it. */
    var filmSeen: (id: String) -> Boolean = { mine.app.filmWatched(it) }
    /** The id a title is saved and watched under, where its card has another: known already, and asked for. */
    var otherId: (String) -> String? = { null }
    var resolved: suspend (Meta) -> Meta = { it }
    var saved: (title: Meta, on: Boolean) -> Unit = { _, _ -> }
    var marked: () -> Unit = {}
    var marks: (Meta) -> List<CollectionMark> = { emptyList() }
    var puts: (title: Meta, collection: String, on: Boolean) -> Unit = { _, _, _ -> }
    var playsTrailer: ((Meta) -> Unit)? = { TrailerPlayer.press(it, app.kid) }
    var pictures: HeroPictures? = null

    override val kid: Boolean get() = app.kid
    override val tellsWatched: Boolean get() = app.settingOn("showWatchedBadge", true)
    override fun isWatched(title: Meta): Boolean = title.isMovie && names(title).any(filmSeen)
    override fun isSaved(title: Meta): Boolean = names(title).any(app::inWatchlist)
    override fun isShowSeen(title: Meta): Boolean = showSeen(title)
    override fun playWord(title: Meta): String = if (app.settingOn("resumePlayback", true) && app.partWay(title) != null) tr("Resume") else tr("Play")

    private fun names(t: Meta) = listOfNotNull(t.id, t.imdb_id, otherId(t.id)).distinct()

    /** Straight to its sources: a film's, or those of the episode the show is at. A show nobody has details of opens its page. */
    override fun play(title: Meta) {
        val who = mine.profile.syncId
        mine.scope.launch {
            val request = if (title.isMovie) request(title, null) else {
                val m = quietly { mine.all.app.titleMeta(mine.all.addons, title.type, title.id, title.name) }
                val episodes = m?.videos.orEmpty().filter { it.season > 0 }.sortedWith(compareBy(Video::season, Video::episode))
                val seen = app.active?.let { app.vault.watchedMarks(it.syncId) }?.episodes.orEmpty().let { all -> names(title).flatMap { id -> all.filter { it.startsWith("$id|") }.map { it.removePrefix("$id|").replace('|', ':') } } }.toSet()
                openingEpisode(episodes, seen, null, app.partWay(title), app.lastPlace(title.type, title.id, title.imdb_id ?: m?.imdb_id), System.currentTimeMillis())?.episode?.let { request(title, it) }
            }
            if (app.active?.syncId != who || way.covered) return@launch
            if (request == null) way.open(title, null) else way.launch(request)
        }
    }

    private fun request(title: Meta, v: Video?): SourcesRequest {
        val id = v?.id ?: title.imdb_id ?: title.id
        val at = app.partWay(title)?.state?.takeIf { v == null || it.video_id == id }?.timeOffset
        return SourcesRequest(title, id, v, at.takeIf { app.settingOn("resumePlayback", true) })
    }

    /** With the id the addons know, as the other devices keep it. The scope ends with the profile, so nothing lands in another's. */
    private fun named(title: Meta, then: (Meta) -> Unit) {
        mine.scope.launch { resolved(title).let { if (app.active?.syncId == mine.profile.syncId) then(it) } }
    }

    override fun save(title: Meta, on: Boolean) = named(title) { t ->
        app.setLibrary(t, on)
        saved(title, on)
        mine.trackers.saved(t, (names(t) + names(title)).distinct(), on)
        Says.say(if (on) tr("Added to watchlist") else tr("Removed from watchlist"), if (on) "bookmark.fill" else "bookmark")
    }

    override fun mark(title: Meta, seen: Boolean) {
        // Kept for this profile, though another comes in while its id is asked for.
        if (title.isMovie) mine.all.scope.launch {
            if (!mine.titles.markFilm(resolved(title), seen) && app.active?.syncId == mine.profile.syncId)
                Says.say(tr("Couldn't save. Check your internet connection and try again."), "exclamationmark.triangle")
        } else marksShow?.invoke(title, seen) ?: way.open(title, null)
    }

    override fun collections(title: Meta): List<CollectionMark> = marks(title)
    override fun put(title: Meta, collection: String, on: Boolean) = puts(title, collection, on)
    override fun newCollection(title: Meta) { way.editing = CollectionDraft(adding = title) }

    override fun share(title: Meta) {
        // Harbor's own address of a title, as the iPhone shares it.
        val id = otherId(title.id) ?: title.id
        val link = "harbor://detail/${title.type}/${Uri.encode(id)}"
        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, link)
        mine.all.context.startActivity(Intent.createChooser(send, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    private val found = mutableStateMapOf<String, List<String>>()
    private val asked = HashSet<String>()

    override fun trailers(title: Meta): List<String>? {
        if (playsTrailer == null) return emptyList()
        found[title.id]?.let { return it }
        if (asked.add(title.id)) mine.scope.launch { found[title.id] = quietly { Trailers.idsFor(title) }.orEmpty() }
        return null
    }
    override fun playTrailer(title: Meta) { playsTrailer?.invoke(title) }

    override fun poster(title: Meta): String? = rated(title) ?: pictures?.poster(title)

    /** The profile's RPDB key, or its own poster service, draws the posters; the card keeps its own behind it. */
    private fun rated(title: Meta): String? {
        val settings = app.settingsNow
        fun said(k: String) = (settings?.get(k) as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotEmpty() }
        val language = (said("tmdbLanguage") ?: said("uiLanguage"))?.substringBefore('-')?.lowercase().orEmpty()
        val service = PosterService.of(app.keyInUse("rpdbKey"), said("posterBaseUrl"), language) ?: return null
        return service.poster(PosterService.Ids(title.id, !title.isMovie, title.imdb_id))
    }
    /** Without a book of pictures the title's own backdrop is what there is, at once. */
    override fun portrait(title: Meta): HeroPicture? = pictures.let { if (it == null) HeroPicture(title.backdrop, tall = false) else it.portrait(title) }
    override fun wide(title: Meta): String? = pictures.let { if (it == null) title.backdrop else it.wide(title) }
    override suspend fun seek(title: Meta) { pictures?.seek(title) }
    override fun seekPoster(title: Meta) { pictures?.seekPoster(title) }
    override fun known(title: Meta): HeroKnown? = pictures?.known(title)
    override suspend fun learn(title: Meta, next: Boolean) { pictures?.learn(title, next) }
}

/** The pictures and facts of titles beyond what a card brings along (`TitleLooks` on the iPhone). */
interface HeroPictures {
    fun poster(title: Meta): String?
    fun seekPoster(title: Meta)
    fun portrait(title: Meta): HeroPicture?
    fun wide(title: Meta): String?
    suspend fun seek(title: Meta)
    fun known(title: Meta): HeroKnown?
    suspend fun learn(title: Meta, next: Boolean)
}
