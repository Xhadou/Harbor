package app.harbor.phone.sources

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.snapshotFlow
import app.harbor.core.base.tr
import app.harbor.core.debrid.DebridCenter
import app.harbor.core.downloads.DownloadCenter
import app.harbor.core.downloads.DownloadItem
import app.harbor.core.picker.Addon
import app.harbor.core.picker.OkHttpHTTP
import app.harbor.core.picker.PlayableHere
import app.harbor.core.picker.Store
import app.harbor.phone.base.Way
import app.harbor.phone.player.PlaybackRequest
import app.harbor.tv.AddonManager
import app.harbor.tv.AppModel
import app.harbor.tv.Meta
import app.harbor.tv.Net
import app.harbor.tv.Stremio
import java.net.URLEncoder
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/** The app's sources: one for as long as it runs, whichever profile is on. */
fun sourceCenter(context: Context, model: AppModel, way: Way, scope: CoroutineScope, debrids: DebridCenter, downloads: () -> DownloadCenter?) = SourceCenter(
    AppSourceHost(model, way, debrids, downloads), scope, OkHttpHTTP(Net.client), PreferencesStore(context.getSharedPreferences("sources", Context.MODE_PRIVATE)),
    context.filesDir.resolve("anime"), PlayableHere.fromDevice(),
)

/** The shared model's profile, settings and addons, and the phone's own pages. */
open class AppSourceHost(private val model: AppModel, private val way: Way, override val debrids: DebridCenter, private val center: () -> DownloadCenter?) : SourceHost() {
    override val settings: JsonObject? get() = model.macSettings()
    override val profile: String? get() = model.active?.syncId
    override val kid: Boolean get() = model.kid
    override val downloads: DownloadCenter? get() = center()

    private var read: Pair<List<JsonObject>, List<Addon>>? = null
    /** Whose collection was last asked for: until this profile's is, there are none, rather than another's. */
    private var asked: String? = null
    override val addons: List<Addon> get() {
        val list = model.addonCollection.list?.takeIf { asked == profile } ?: return emptyList()
        read?.takeIf { it.first === list }?.let { return it.second }
        return list.mapNotNull(Addon::of).also { read = list to it }
    }

    override suspend fun addonsKnown() {
        if (model.active == null) return
        asked = profile
        val c = model.addonCollection
        c.load()
        withTimeoutOrNull(10_000) { snapshotFlow { c.list != null || c.unreadable }.first { it } }
    }

    private val ofTitles get() = model.addonCollection.list?.takeIf { asked == profile }.orEmpty().mapNotNull(Stremio::addonOf)
    override suspend fun meta(title: Meta): Meta? = Stremio.meta(ofTitles, title.type, title.id, title.name)
    override suspend fun search(type: String, words: String): List<Meta> =
        Stremio.catalog(Stremio.CINEMETA, type, "top/search=" + URLEncoder.encode(words, "UTF-8").replace("+", "%20"))

    override fun change(field: String, value: JsonElement) = model.setSetting(field to value)

    override val addonsRefused: String? get() =
        if (model.active?.shareWith == null) null else tr("Stremio account credentials, install links, and synced addons are restricted to the primary profile.")

    override suspend fun addSource(link: String): Added {
        val url = AddonManager.normalise(link) ?: return Added(false, tr("Paste a stremio:// link or an https://…/manifest.json URL."))
        addonsKnown()
        val c = model.addonCollection
        fun there() = c.list?.firstOrNull { AddonManager.urlOf(it) == url }
        if (there() == null) {
            c.install(url)
            withTimeoutOrNull(40_000) { snapshotFlow { c.working }.first { it == null } }
        }
        val new = there()?.let(Addon::of)
        return when {
            new == null && c.failedAt == url && c.notice?.startsWith("Nothing at that address") == true -> Added(false, tr("Couldn't read that addon URL."))
            new == null -> Added(false, tr("Install failed."))
            !new.givesStreams -> Added(true, tr("{name} was added, but it does not find streams. Add one that does.", "name" to new.name))
            else -> Added(true, null)
        }
    }

    override fun switchProfile() { way.startOver(); model.switchProfile() }
    override fun play(r: PlaybackRequest) { way.film = r }
    override fun play(saved: DownloadItem) { downloads?.let { play(SourceOpener.saved(saved, it.offlineMeta(saved))) } }
}

/** What outlives the app in a file of small values. */
class PreferencesStore(private val prefs: SharedPreferences) : Store {
    override fun string(key: String): String? = prefs.getString(key, null)
    override fun set(key: String, value: String) = prefs.edit().putString(key, value).apply()
    override fun remove(key: String) = prefs.edit().remove(key).apply()
}
