package app.harbor.phone.base

import android.content.Context
import androidx.compose.runtime.ProvidedValue
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.staticCompositionLocalOf
import app.harbor.core.base.folder
import app.harbor.core.data.BundledFiles
import app.harbor.core.data.BundledLists
import app.harbor.core.debrid.DebridCenter
import app.harbor.core.debrid.DebridHttp
import app.harbor.core.debrid.ServiceHealth
import app.harbor.core.debrid.StatusAddon
import app.harbor.core.picker.OkHttpHTTP
import app.harbor.core.picker.PlayableHere
import app.harbor.core.streams.AddonDescriptor
import app.harbor.core.streams.AddonRanking
import app.harbor.core.subtitles.SubtitleSearching
import app.harbor.phone.downloads.PhoneDownloads
import app.harbor.phone.pages.player.LocalFilmHost
import app.harbor.phone.pages.start.Gate
import app.harbor.phone.pages.trailers.TrailerStage
import app.harbor.phone.player.AppFilmHost
import app.harbor.phone.sources.AppSourceHost
import app.harbor.phone.sources.LocalSources
import app.harbor.phone.sources.PreferencesStore
import app.harbor.phone.sources.SourceCenter
import app.harbor.phone.sources.SourceFilmHost
import app.harbor.tv.Addon
import app.harbor.tv.AddonManager
import app.harbor.tv.AddonShelf
import app.harbor.tv.AppModel
import app.harbor.tv.HarborShelf
import app.harbor.tv.Net
import app.harbor.tv.Screen
import app.harbor.tv.Stremio
import app.harbor.tv.StremioShelf
import app.harbor.tv.TvProfile
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import okhttp3.OkHttpClient

/**
 * What the whole app stands on, made once beside the model. A page finds it in [LocalApp], and what belongs to the
 * profile that is on in [mine]. Everything here is used on the main thread.
 */
class PhoneParts(val app: AppModel, val way: Way, val context: Context) {
    /** Lasts as long as the app, supervised: what was begun here goes on when its page is closed. */
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    val net: OkHttpClient get() = Net.client
    /** The kept lists, prizes and brands. */
    val lists = BundledLists(BundledFiles(context.assets.folder("Lists")))

    private val debridHttp = DebridHttp(Net.client)
    /** The profile's debrid services. */
    val debrid = DebridCenter(scope, { app.active?.syncId }, { app.keyInUse(it) }, debridHttp)
    /** How long the subscriptions run, by the profile's status addon; null without one or before it was asked. */
    var health by mutableStateOf<ServiceHealth?>(null)
        private set

    /** The profile's addons as its collection holds them, manifests and all; empty until they are read. */
    var collection by mutableStateOf<List<JsonObject>>(emptyList())
        private set
    /** They were asked for, whether they came or not. */
    var addonsRead by mutableStateOf(false)
        private set
    val addons: List<Addon> get() = collection.mapNotNull(Stremio::addonOf)
    val subtitles = SubtitleSearching({ app.settingsNow ?: JsonObject(emptyMap()) }, { app.keyInUse(it) }, { addons })

    /** What belongs to the profile that is on; null while nobody is in. */
    var mine by mutableStateOf<ProfileParts?>(null)
        private set

    /** Signing in here, so that the account's key is asked for once if this phone hasn't got it. */
    var signsIn by mutableStateOf(false)
    private var gate: Gate? = null
    /** What the sign-in page is at, till somebody is in. A phone that had an account is asked for that one. */
    fun gate(): Gate = gate ?: Gate(app, app.harbor.username != null).also { gate = it }
    /** Nobody has gone in since the start or the sign-in: with one profile without a PIN there is nobody to ask for. */
    var fresh by mutableStateOf(true)

    fun close() = scope.cancel()

    /** Joins the profile that came in, puts away what was the last one's. */
    fun enter(profile: TvProfile?) {
        if (mine?.profile?.syncId == profile?.syncId) return
        mine?.close()
        collection = emptyList(); addonsRead = false; health = null
        mine = profile?.let { ProfileParts(this, it) }
    }

    /** Reads the profile's addons again, and what its status addon says. */
    suspend fun readAddons() {
        val who = app.active?.syncId ?: return
        val read = withContext(Dispatchers.Default) { runCatching { shelf(who).read() }.getOrNull() }
        if (app.active?.syncId != who) return
        if (read != null) collection = read
        addonsRead = true
        if (read == null) return
        readHealth()
    }

    suspend fun readHealth() {
        val who = app.active?.syncId
        val found = collection.firstNotNullOfOrNull { a -> a.described()?.takeIf(AddonRanking::isStatusOnly)?.let { statusAddon(a, it) } }
        val read = runCatching { ServiceHealth.read(found, debridHttp) }.getOrNull()
        if (app.active?.syncId == who) health = read
    }

    /** Where the profile's addons are kept: with its Stremio login, or with Harbor. */
    private fun shelf(who: String): AddonShelf {
        val holder = app.loginOf(who)
        return app.vault.stremioKey(holder)?.let { StremioShelf(it) } ?: HarborShelf(app.vault, holder)
    }

    // Last: from here on everything above is there.
    init {
        scope.launch {
            snapshotFlow { Triple(app.active?.syncId, app.onTabs, app.stack.firstOrNull() == Screen.HarborLogin) }.collect { (_, on, out) ->
                if (out) { signsIn = true; fresh = true }
                else gate = null
                if (on) { signsIn = false; fresh = false }
                enter(app.active)
                // What one had open is never another's, and whoever comes back starts at Home.
                if (!on) way.startOver() else TrailerStage.forget()
            }
        }
        scope.launch { snapshotFlow { app.active?.let { app.settingsNow }?.said("uiLanguage") }.collect { if (it != null) Speech.speak(it) } }
        // Stremio is an offer in Settings here, not a page on the way in.
        scope.launch { snapshotFlow { app.stack.firstOrNull() == Screen.Login }.collect { if (it) app.continueWithoutStremio() } }
    }

    private fun statusAddon(a: JsonObject, d: AddonDescriptor) = StatusAddon(
        d.manifestName ?: AddonManager.nameOf(a), d.transportUrl.removeSuffix("/manifest.json"),
        ((a["manifest"] as? JsonObject)?.get("catalogs") as? JsonArray).orEmpty().mapNotNull { c ->
            val o = c as? JsonObject ?: return@mapNotNull null
            StatusAddon.Catalog(o.said("type") ?: return@mapNotNull null, o.said("id") ?: return@mapNotNull null)
        },
    )
}

/**
 * What belongs to one profile, from the moment it comes in until another does. Every page's own model is made here
 * once, beside the others, and handed to its page by a line in [provides].
 */
class ProfileParts(val all: PhoneParts, val profile: TvProfile) {
    val app: AppModel get() = all.app
    /** Ends when another profile comes in. */
    val scope = CoroutineScope(SupervisorJob(all.scope.coroutineContext[Job]) + Dispatchers.Main.immediate)
    val cards = AppCardDesk(this)

    // Home:
    // Discover:
    // Titles:
    // Search and Library:
    // Sources:
    val sources = SourceCenter(
        AppSourceHost(all), all.scope, OkHttpHTTP(all.net), PreferencesStore(all.context.getSharedPreferences("sources", Context.MODE_PRIVATE)), all.context.filesDir.resolve("anime"),
    ) { PlayableHere.fromDevice() }
    // Player:
    val films: AppFilmHost = SourceFilmHost(app, sources, all.way)
    // Downloads:
    // Settings:

    init {
        // A change made in Settings is in use at once.
        scope.launch { snapshotFlow { app.addonCollection.list }.collectLatest { all.readAddons() } }
        all.way.launches = { sources.launch(it, all.way) }
        PhoneDownloads.get(all.context).play = sources.host::play
    }

    val provides: Array<ProvidedValue<*>> get() = arrayOf(
        LocalCardDesk provides cards,
        // Home and Discover:
        // Titles:
        // Search and Library:
        // Sources:
        LocalSources provides sources,
        // Player:
        LocalFilmHost provides films,
        // Downloads:
        // Settings:
    )

    internal fun close() = scope.cancel()
}

/** Null only in the gallery. */
val LocalApp = staticCompositionLocalOf<PhoneParts?> { null }

private fun JsonObject.said(k: String) = (this[k] as? JsonPrimitive)?.contentOrNull

private fun JsonObject.described(): AddonDescriptor? {
    val m = this["manifest"] as? JsonObject
    return AddonDescriptor(
        m?.said("id"), m?.said("name"),
        (m?.get("resources") as? JsonArray).orEmpty().mapNotNull { r -> (r as? JsonPrimitive)?.contentOrNull ?: (r as? JsonObject)?.said("name") },
        AddonManager.urlOf(this) ?: return null,
    )
}

/** The key or sign-in the profile that is on uses, by the setting it is in: its own, or the primary's where it takes that. */
fun AppModel.keyInUse(field: String): String? {
    // Read so that a page showing it follows a change.
    hasKey(field)
    val main = profiles.firstOrNull { it.isPrimary }?.syncId ?: return profiles.firstNotNullOfOrNull { vault.sealedSetting(it.syncId, field) }
    val on = active?.syncId
    return vault.sealedSetting(if (on == null || trackers.source(on, field) == "primary") main else on, field)
}

/** The settings of the profile that is on, or the primary's where it has none of its own yet. */
val AppModel.settingsNow: JsonObject?
    get() = active?.let { profileSettings.read(it.syncId) } ?: profiles.firstOrNull { it.isPrimary }?.let { profileSettings.read(it.syncId) }

/** The profile whose Stremio login this one uses: its own, or the one its link leads to (`loginHolder` in Profiles.kt). */
fun AppModel.loginOf(id: String): String {
    val seen = ArrayList<String>()
    var at = id
    while (at !in seen) {
        seen += at
        val next = profiles.firstOrNull { it.syncId == at }?.shareWith ?: return at
        if (next == at || profiles.none { it.syncId == next }) return at
        at = next
    }
    val circle = seen.drop(seen.indexOf(at))
    return circle.firstOrNull { x -> profiles.any { it.syncId == x && it.isPrimary } } ?: circle.min()
}
