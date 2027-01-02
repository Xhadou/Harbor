package app.harbor.phone.base

import app.harbor.phone.pages.settings.recentStore
import app.harbor.phone.pages.settings.keepChanges
import app.harbor.phone.pages.settings.SettingsCatalog
import app.harbor.phone.pages.settings.RecentChanges
import app.harbor.phone.pages.settings.AppFacts
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.SystemClock
import androidx.compose.runtime.Composable
import androidx.compose.runtime.ProvidedValue
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.staticCompositionLocalOf
import app.harbor.core.downloads.DownloadItem
import app.harbor.core.base.folder
import app.harbor.core.base.tr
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
import app.harbor.phone.look.Question
import app.harbor.phone.look.Says
import app.harbor.phone.pages.discover.LocalBrowseDesk
import app.harbor.phone.pages.home.AppBrowse
import app.harbor.phone.pages.library.AppLibraryDesk
import app.harbor.phone.pages.library.LocalLibraryDesk
import app.harbor.phone.pages.player.LocalFilmHost
import app.harbor.phone.pages.search.AppSearchDesk
import app.harbor.phone.pages.search.LocalSearchDesk
import app.harbor.phone.pages.settings.DirectoryDesk
import app.harbor.phone.pages.settings.OrderDesk
import app.harbor.phone.pages.start.Gate
import app.harbor.phone.pages.title.AppTitleDesk
import app.harbor.phone.pages.title.LocalTitles
import app.harbor.phone.pages.title.quietly
import app.harbor.phone.pages.trailers.TrailerStage
import app.harbor.phone.player.AppFilmHost
import app.harbor.phone.player.FilmKeeper
import app.harbor.phone.player.KeptSubtitles
import app.harbor.phone.player.SubtitleSources
import app.harbor.phone.sources.AppSourceHost
import app.harbor.phone.sources.LocalSources
import app.harbor.phone.sources.PreferencesStore
import app.harbor.phone.sources.SourceCenter
import app.harbor.phone.sources.SourceOpener
import app.harbor.phone.sources.SourceFilmHost
import app.harbor.phone.sources.SourceSaves
import app.harbor.phone.usage.StorageDesk
import app.harbor.phone.usage.UsageDesk
import app.harbor.tv.Addon
import app.harbor.tv.AddonManager
import app.harbor.tv.AppModel
import app.harbor.tv.Capability
import app.harbor.tv.Meta
import app.harbor.tv.Net
import app.harbor.tv.PinAsk
import app.harbor.tv.Screen
import app.harbor.tv.Stremio
import app.harbor.tv.TvProfile
import app.harbor.tv.TvSetup
import app.harbor.tv.VaultStatus
import app.harbor.tv.addonBase
import app.harbor.tv.recoverySeal
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import okhttp3.OkHttpClient
import java.io.File

/** The stores a removed profile's things are taken out of. */
internal val PROFILE_STORES = listOf("library", "search", RecentChanges.STORE)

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
    val debrid = DebridCenter(scope, { app.active?.syncId }, app::keyInUse, debridHttp)
    /** How long the subscriptions run, by the profile's status addon; null without one or before it was asked. */
    var health by mutableStateOf<ServiceHealth?>(null)
        private set

    /** The profile's addons that are on, this phone's own among them, manifests and all; empty until they are read. */
    val collection: List<JsonObject> get() = app.addonDesk.run { all.filter { isOn(AddonManager.urlOf(it).orEmpty()) } }
    val addons: List<Addon> get() = collection.mapNotNull(Stremio::addonOf)
    /** What is watched here told to the trackers. */
    val telling = Telling(app, Secrets.preferences(app.getApplication()))
    val subtitles = SubtitleSearching({ app.settingsNow ?: JsonObject(emptyMap()) }, app::keyInUse, { addons })

    /** What belongs to the profile that is on; null while nobody is in. */
    var mine by mutableStateOf<ProfileParts?>(null)
        private set

    /** A finger in place of a PIN on the way into a profile. */
    val finger = FingerDoor(FingerKeystore(context.getSharedPreferences("finger", Context.MODE_PRIVATE)), object : DoorPins {
        // Asked whether there is one first: a page that shows the answer hears of a change by that.
        override fun entry(id: String) = if (app.pins.has(id)) app.pins.entry(id) else null
        override fun waitMs(id: String) = app.pinGuard.waitMs(id, parent = false)
        override fun forgetTries(id: String) = app.pinGuard.forget(id, parent = false)
    }, context.getSharedPreferences("finger", Context.MODE_PRIVATE))

    /** Recovery keys nobody has saved. The vault isn't watched; a pull is. */
    val lostRecovery = LostRecovery(context.getSharedPreferences("recovery", Context.MODE_PRIVATE), { app.harbor.username }) { app.rosterLoading; app.vault.recoverySeal }
    val recoveryKeys = RecoveryKeys(scope, lostRecovery)
    /** What lies on this phone, and what of it goes by itself. */
    val storage = StorageDesk(this)

    /** Signing in here, so that the account's key is asked for once if this phone hasn't got it. */
    var signsIn by mutableStateOf(false)
    private var gate: Gate? = null
    /** Signed in, but what opens the account's sign-ins is still to come. */
    val asksKey: Boolean get() = signsIn && app.stack.firstOrNull() == Screen.Who && app.vaultStatus == VaultStatus.Locked
    /** What the sign-in page is at, till somebody is in. A phone that had an account is asked for that one. */
    fun gate(): Gate = gate?.takeIf { !app.harborEnded || it.ended } ?: Gate(app, app.harbor.username != null, lostRecovery::settled).also { gate = it }
    /** Nobody has gone in since the start or the sign-in: with one profile without a PIN there is nobody to ask for. */
    var fresh by mutableStateOf(true)

    /** What is opened from outside while a film is up. */
    val afterFilm = AfterFilm(scope) { way.film != null || app.screen is Screen.Play }

    /** Setting up a TV from this phone. */
    val tvs = TvDesk(
        scope, TvSetup(app.vault), ::tvPlace, { app.harbor.signedIn && !app.harbor.ended },
        page = { runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(it)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } },
        refuse = { Says.ask(Question(tr("Set up a TV"), if (it == TvPlace.Child) tr("A child's profile can't set up a TV.") else tr("Loaf master cloud account management is restricted to the primary profile."))) },
        aside = { way.settings = null }, SystemClock::elapsedRealtime,
    )

    private fun tvPlace(): TvPlace {
        val keys = signsIn && app.vaultStatus == VaultStatus.Locked || recoveryKeys.fresh != null || lostRecovery.told
        return when {
            app.harborEnded || app.stack.firstOrNull() == Screen.HarborLogin -> TvPlace.SignedOut
            keys || app.rosterLoading -> TvPlace.Busy
            !app.onTabs -> TvPlace.Who
            app.active?.kid == true -> TvPlace.Child
            !app.accountEdits.allows(Capability.HarborAccount) -> TvPlace.Barred
            else -> TvPlace.In
        }
    }

    fun close() { way.film = null; scope.cancel() }

    /** A tapped reminder's way in. */
    val reminderDoor = ReminderDoor(
        scope, locked = { app.pins.has(it) },
        over = { show -> mine?.let { it.profile.kid && !it.library.mayReach(show, "series") } ?: true },
        ask = { who, then -> app.profiles.firstOrNull { it.syncId == who }?.let { p -> app.push(Screen.Pin(p, PinAsk.Own(then))) } },
        open = { show ->
            val name = mine?.library?.reminders?.state?.value?.all?.get(show)?.name.orEmpty()
            // A film that is playing is left alone.
            if (!way.covered) way.open(Meta(id = show, type = "series", name = name), null)
        },
    )

    /** The profile that is in, on its pages. */
    val on: String? get() = app.active?.syncId?.takeIf { app.onTabs }

    /** Joins the profile that came in, puts away what was the last one's. */
    fun enter(profile: TvProfile?) {
        // One made a child, or given another age, is joined anew: other titles may be seen.
        if (mine?.profile.let { listOf(it?.syncId, it?.kid, it?.age) } == listOf(profile?.syncId, profile?.kid, profile?.age)) return
        mine?.close()
        health = null
        mine = profile?.let { ProfileParts(this, it) }
        if (mine == null) AlarmNotices(context).empty()
    }

    /** A removed profile leaves nothing here, once it is out: its Home, collections, searches, reminders and downloads. */
    private fun forget(ids: Set<String>) {
        PhoneDownloads.get(context).willForget(ids)
        UsageDesk.get(context).forget(ids)
        scope.launch {
            snapshotFlow { mine?.profile?.syncId }.first { it !in ids }
            for (folder in listOf("kept", "titles")) PhoneStore.forget(File(context.filesDir, folder), ids)
            storage.forget(ids)
            for (name in PROFILE_STORES) PrefsStore(context, name).forget(ids)
            AlarmNotices(context).let { if (it.whose()?.first in ids) it.empty() }
            // One that is playing can't be deleted.
            snapshotFlow { way.film == null }.first { it }
            PhoneDownloads.get(context).run { playing = null; forgetGone() }
        }
    }

    /** Reads the profile's addons again, and what its status addon says. */
    suspend fun readAddons() {
        if (app.active == null) return
        app.addonDesk.read()
        readHealth()
    }

    suspend fun readHealth() {
        val who = app.active?.syncId
        val found = collection.firstNotNullOfOrNull { a -> a.described()?.takeIf(AddonRanking::isStatusOnly)?.let { statusAddon(a, it) } }
        val read = quietly { ServiceHealth.read(found, debridHttp) }
        if (app.active?.syncId == who) health = read
    }

    // Last: from here on everything above is there.
    init {
        way.filmGone = FilmKeeper::close
        app.forgotten = ::forget
        val catalog by lazy { SettingsCatalog(app.phoneSettings, AppFacts(this)) }
        keepChanges(app.phoneSettings, recentStore(context), { app.active?.syncId }) { catalog }
        scope.launch {
            snapshotFlow { Triple(app.active?.let { listOf(it.syncId, it.kid, it.age) }, app.onTabs, app.stack.firstOrNull() == Screen.HarborLogin) to asksKey }.collect { (now, asksKey) ->
                val (_, on, out) = now
                if (out) { signsIn = true; fresh = true }
                else if (!asksKey) gate = null
                if (on) { signsIn = false; fresh = false }
                enter(app.active)
                // What one had open is never another's, and whoever comes back starts at Home.
                if (!on) way.startOver() else TrailerStage.forget()
                reminderDoor.came(this@PhoneParts.on)
            }
        }
        scope.launch { snapshotFlow { app.active?.let { app.settingsNow }?.said("uiLanguage") }.collect { if (it != null) Speech.speak(it) } }
        scope.launch {
            snapshotFlow { Triple(app.profiles, app.profiles.map { finger.stamp(it) }, app.stack.firstOrNull() == Screen.HarborLogin) }
                .collect { (profiles, _, out) -> finger.settle(profiles, app.harbor.signedIn, out) }
        }
        val downloads = PhoneDownloads.get(context)
        val saves = SourceSaves { owner -> mine?.takeIf { it.profile.syncId == owner }?.sources }
        scope.launch {
            snapshotFlow { Triple(app.stack.firstOrNull() != Screen.HarborLogin, app.active?.let { it.syncId to it.kid }, app.profiles.mapTo(HashSet()) { it.syncId }) }.collect { (signedIn, who, roster) ->
                // While it is asked who is watching, the last one's go on.
                if (!signedIn || who != null) downloads.follow(saves, who?.first?.takeIf { !who.second }, signedIn, roster)
            }
        }
        scope.launch { snapshotFlow { way.film == null }.collect { if (it) downloads.playing = null } }
        // On the way in, after a film, and now and then: a day or a week may be over.
        scope.launch { snapshotFlow { mine to (way.film == null) }.collectLatest { (_, none) -> while (none) { delay(5_000); storage.sweep(); delay(SWEEP_MS) } } }
        scope.launch { snapshotFlow { app.accountEdits.recoveryLost }.collect { if (it) lostRecovery.happened() } }
        scope.launch { snapshotFlow { app.accountEdits.recovery }.collect { if (!it.isNullOrEmpty()) lostRecovery.shows() } }
        // A child has no settings: whatever leads there, they close before they are up.
        scope.launch { snapshotFlow { way.settings != null && !app.active.hasSettings }.collect { if (it) way.settings = null } }
    }

    private fun statusAddon(a: JsonObject, d: AddonDescriptor) = StatusAddon(
        d.manifestName ?: AddonManager.nameOf(a), addonBase(d.transportUrl),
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

    /** The addons were asked for, whatever came of it: until then "none" isn't known to be so. */
    var addonsRead by mutableStateOf(false)
        private set

    // Home:
    // Discover:
    val trackers = AppTrackers(this)
    val browse = AppBrowse(this)
    // Titles:
    val titles = AppTitleDesk(this)
    // Search and Library:
    val library = AppLibraryDesk(this)
    val search = AppSearchDesk(this, library)
    // Sources:
    val sources = SourceCenter(
        AppSourceHost(this), all.scope, OkHttpHTTP(all.net), PreferencesStore(all.context.getSharedPreferences("sources", Context.MODE_PRIVATE)), all.context.filesDir.resolve("anime"),
    ) { PlayableHere.fromDevice() }
    // Player:
    val films: AppFilmHost = SourceFilmHost(app, sources, all.way, SubtitleSources(all.subtitles, KeptSubtitles(all.context, profile.syncId)))
    // Downloads:
    // Settings:
    val directory = DirectoryDesk(app.addonDirectory, scope) { app.phoneSettings.showAdultAddons.value }
    val addonOrder = OrderDesk(scope, { app.addonDesk.account }, { from, to -> app.addonDesk.saveOrder(from, to) }) {
        Says.say(tr("Couldn't save the change. Try again."), "exclamationmark.triangle")
    }

    init {
        // Playback goes to the trackers with their retry, and only those the profile says to tell.
        films.telling = all.telling
        films.usage = UsageDesk.get(all.context)
        // Continue Watching's Downloads source is what this phone holds.
        app.downloadedTitle = { id -> PhoneDownloads.get(all.context).center.items().any { it.titleId == id && it.status == DownloadItem.Status.done } }
        // Where those were left is kept beside them, for a start without a connection.
        scope.launch {
            PhoneDownloads.get(all.context).center.all.map { l -> l.filter { it.status == DownloadItem.Status.done }.mapTo(HashSet()) { it.titleId } }.distinctUntilChanged().collect { app.keepPlacesHere() }
        }
        // A change made in Settings is in use at once.
        scope.launch { snapshotFlow { app.addonCollection.list }.collectLatest { all.readAddons(); addonsRead = true } }
        scope.launch { snapshotFlow { app.addonDesk.account to app.addonDesk.off }.drop(1).collectLatest { all.readHealth() } }
        all.way.launches = { sources.launch(it, all.way) }
        titles.looksAhead = sources::lookAhead
        titles.reads = sources::keep
        PhoneDownloads.get(all.context).run {
            play = sources.host::play
            leftAt = { d -> SourceOpener.saved(d, center.offlineMeta(d)).let { films.toldPlace(it, films.placeOf(it)) ?: 0 } }
        }
    }

    val provides: Array<ProvidedValue<*>> get() = arrayOf(
        LocalCardDesk provides cards,
        // Home and Discover:
        LocalBrowseDesk provides browse.desk,
        // Titles:
        LocalTitles provides titles,
        // Search and Library:
        LocalLibraryDesk provides library,
        LocalSearchDesk provides search,
        // Sources:
        LocalSources provides sources,
        // Player:
        LocalFilmHost provides films,
        // Downloads:
        // Settings:
    )

    internal fun close() {
        browse.close()
        scope.cancel()
    }
}

private const val SWEEP_MS = 30 * 60_000L

/** Null only in the gallery. */
val LocalApp = staticCompositionLocalOf<PhoneParts?> { null }

/** For what is to be done whatever becomes of the page it was asked for on: a page's own scope ends with it. */
@Composable
fun lastingScope(): CoroutineScope { val page = rememberCoroutineScope(); return LocalApp.current?.scope ?: page }

private fun JsonObject.said(k: String) = (this[k] as? JsonPrimitive)?.contentOrNull

private fun JsonObject.described(): AddonDescriptor? {
    val m = this["manifest"] as? JsonObject
    return AddonDescriptor(
        m?.said("id"), m?.said("name"),
        (m?.get("resources") as? JsonArray).orEmpty().mapNotNull { r -> (r as? JsonPrimitive)?.contentOrNull ?: (r as? JsonObject)?.said("name") },
        AddonManager.urlOf(this) ?: return null,
    )
}

/** The settings of the profile that is on, or the primary's where it has none of its own yet. */
val AppModel.settingsNow: JsonObject? get() = settingsOf(active?.syncId)

/** The same of a profile that need not be the one that is on any more. */
fun AppModel.settingsOf(profile: String?): JsonObject? =
    profile?.let { profileSettings.read(it) } ?: profiles.firstOrNull { it.isPrimary }?.let { profileSettings.read(it.syncId) }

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
