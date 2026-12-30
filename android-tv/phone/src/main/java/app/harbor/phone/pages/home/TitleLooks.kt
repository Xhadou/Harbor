package app.harbor.phone.pages.home

import androidx.compose.runtime.mutableStateMapOf
import app.harbor.core.browse.byImdb
import app.harbor.core.browse.poster
import app.harbor.core.library.LocalStore
import app.harbor.core.titles.Textless
import app.harbor.core.titles.TmdbAsk
import app.harbor.core.titles.textless
import app.harbor.phone.base.HeroKnown
import app.harbor.phone.base.HeroPicture
import app.harbor.phone.base.HeroPictures
import app.harbor.phone.look.Portraits
import app.harbor.phone.look.SAGA
import app.harbor.tv.Meta
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/** Half of Harbor's own film series have only a name here: there is no number to ask TMDB with. */
private val NAMED_ONLY = Textless("", "")

/** What titles look like beyond what a card brings along, and what a hero says of them. Asked for once a title. */
class TitleLooks(
    store: LocalStore,
    private val scope: CoroutineScope,
    private val key: () -> String?,
    private val session: () -> BrowseSession?,
    textlessOf: suspend (Meta) -> Textless? = { t -> TmdbAsk(key().orEmpty()).let { if (t.type != SAGA) textless(it, t.id, t.type) else t.id.substringAfter(':').toIntOrNull()?.let { n -> textless(it, n) } ?: NAMED_ONLY } },
    private val details: suspend (Meta) -> Meta?,
) : HeroPictures {
    private val portraits = Portraits(store, scope, { key()?.isNotEmpty() == true }, textlessOf)
    private val facts = mutableStateMapOf<String, HeroKnown>()
    /** By title, for the session they were asked in; empty where TMDB has none in the artwork's language. */
    private val posters = mutableStateMapOf<String, String>()
    private val asked = HashSet<String>()
    private var of: BrowseSession? = null

    override fun portrait(title: Meta): HeroPicture? = portraits.picture(title)
    override fun wide(title: Meta): String? = portraits.wide(title)
    override fun known(title: Meta): HeroKnown? = facts[title.id]
    override suspend fun seek(title: Meta) = portraits.look(title, unseen = true)

    override suspend fun learn(title: Meta, next: Boolean) {
        portraits.look(title, unseen = next)
        if (title.id in facts) return
        val m = details(title) ?: return
        facts[title.id] = HeroKnown(m.releaseInfo, m.runtime, m.genres)
    }

    override fun poster(title: Meta): String? = posters[title.id]?.takeIf { it.isNotEmpty() }

    override fun seekPoster(title: Meta) {
        val s = session() ?: return
        if (of !== s) { of = s; asked.clear(); posters.clear() }
        val tmdb = s.browsing.tmdb
        if (!tmdb.hasKey || !s.browsing.options.art.differs || !(title.id.startsWith("tt") || title.id.startsWith("tmdb:")) || !asked.add(title.id)) return
        scope.launch {
            val found = tmdb.poster(title.id, title.type) { id, type -> tmdb.byImdb(id, type) }.orEmpty()
            if (of === s) posters[title.id] = found
        }
    }
}
