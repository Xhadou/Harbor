package app.harbor.phone.pages.title

import androidx.compose.runtime.staticCompositionLocalOf
import app.harbor.core.downloads.DownloadItem
import app.harbor.core.library.PeopleModel
import app.harbor.core.library.PersonModel
import app.harbor.core.titles.Adaptation
import app.harbor.core.titles.AnimeDetails
import app.harbor.core.titles.CommentsModel
import app.harbor.core.titles.EpisodeNote
import app.harbor.core.titles.EpisodesModel
import app.harbor.core.titles.ReviewsModel
import app.harbor.core.data.Award
import app.harbor.core.titles.TitleAward
import app.harbor.core.titles.FactLink
import app.harbor.core.titles.TitleFacts
import app.harbor.core.titles.TitleModel
import app.harbor.core.titles.TitleScore
import app.harbor.core.titles.TitleState
import app.harbor.phone.base.AutoPick
import app.harbor.phone.base.SourcesRequest
import app.harbor.phone.look.MenuItem
import app.harbor.tv.CastMember
import app.harbor.tv.Meta
import app.harbor.tv.TmdbCollection
import app.harbor.tv.Video
import java.time.LocalDate
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.StateFlow

/** What an episode's own page has besides the episode. */
data class EpisodeExtra(
    val note: EpisodeNote? = null,
    /** IMDb's. */
    val score: Double? = null,
    val guests: List<CastMember> = emptyList(),
    val stills: List<String> = emptyList(),
)

/**
 * What the title and people pages ask of the app. The app's own joins it to the model; as it stands
 * here nothing is known, so each page shows its empty state.
 */
open class TitleDesk {
    open val kid: Boolean get() = false
    open val hasKey: Boolean get() = false
    open fun flag(key: String): Boolean = false
    open fun today(): String = LocalDate.now().toString()

    /** What a press of Play may start by itself; null and the list of sources opens. */
    open fun plays(request: SourcesRequest): AutoPick? = playsBy(::flag)
    /** The page has stood a moment: what Play would start may be looked for already. */
    open fun lookAhead(request: SourcesRequest) {}
    /** False when it couldn't be saved. */
    open suspend fun markFilm(title: Meta, on: Boolean): Boolean = false

    open fun title(scope: CoroutineScope, title: Meta, videoId: String?): TitleModel? = null
    open fun episodes(scope: CoroutineScope, title: TitleModel): EpisodesModel? = null
    open suspend fun facts(title: Meta): TitleFacts? = null
    open suspend fun awards(title: Meta): List<TitleAward> = emptyList()
    /** What AniList and Kitsu add to an anime (`animeDetails`); null for anything else, and for a child. */
    open suspend fun anime(title: Meta, facts: TitleFacts?): AnimeDetails? = null
    open fun scores(state: TitleState): List<TitleScore> = emptyList()
    open suspend fun episodePage(title: Meta, video: Video): EpisodeExtra? = null
    open fun comments(scope: CoroutineScope, title: Meta, episode: Video?): CommentsModel? = null
    /** AniList's threads on an anime, Letterboxd's reviews of a film. */
    open suspend fun talkElsewhere(scope: CoroutineScope, title: Meta): List<ElsewhereTalk> = emptyList()
    open fun reviews(scope: CoroutineScope, title: Meta, video: Video): ReviewsModel? = null

    open fun person(scope: CoroutineScope, id: Int): PersonModel? = null
    open fun people(scope: CoroutineScope): PeopleModel? = null
    /** A PIN holds the films, and with them the film series. */
    open val holdsFilms: Boolean get() = false
    /** By its number, or by its name where TMDB gave it another or none is known. */
    open suspend fun saga(id: Long, name: String? = null): TmdbCollection? = null
    /** A collection of this name is there already, or the profile can make none. */
    open fun hasCollection(name: String): Boolean = true
    /** Keeps a film series among the profile's collections, and says how that went. */
    open fun keepCollection(name: String, parts: List<Meta>) {}

    /** The book or play behind it; not asked for a child. */
    open suspend fun adaptation(title: Meta): Adaptation? = null
    /** A name under Details was pressed: the titles of that network, studio, genre or person. [kind]: "movie" or "tv", whose page it stands on. */
    open fun openFact(link: FactLink, kind: String) {}
    open fun openAward(award: TitleAward) {}
    /** The award itself, for its mark. */
    open suspend fun prize(award: TitleAward): Award? = null
    /** The trackers, at the end of More. */
    open fun more(state: TitleState): List<MenuItem> = emptyList()
    /** Empty where the profile can't download. */
    open fun downloads(title: Meta, video: Video?): List<MenuItem> = emptyList()
    /** The rest of these episodes at once; null where there is nothing to say of it. */
    open fun seasonDownload(title: Meta, season: List<Video>): MenuItem? = null
    /** Moves with every download; null where the profile can't save any. */
    open val saving: StateFlow<List<DownloadItem>>? get() = null
    /** The profile's own of this film or episode, here or on its way. */
    open fun saved(title: Meta, videoId: String): DownloadItem? = null
}

val LocalTitles = staticCompositionLocalOf { TitleDesk() }
