package app.harbor.phone.pages.settings

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.runtime.*
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.phone.base.LocalApp
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.PhoneParts
import app.harbor.phone.base.SettingsOpening
import app.harbor.phone.base.Speech
import app.harbor.phone.base.loginOf
import app.harbor.phone.look.*
import app.harbor.phone.pages.start.PinPad
import app.harbor.tv.AppModel
import app.harbor.tv.PinAsk
import app.harbor.tv.Region
import app.harbor.tv.Screen
import app.harbor.tv.SettingsTopic
import app.harbor.tv.Stremio
import app.harbor.tv.Tracker
import kotlinx.coroutines.delay

/** The catalogue's questions, answered by the app. */
internal class AppFacts(private val parts: PhoneParts) : SettingsFacts {
    private val app: AppModel get() = parts.app
    private val me get() = app.active?.syncId
    override val language: String get() = Words.language
    override val hasTmdb: Boolean get() = app.hasKey("tmdbKey")
    override val isMain: Boolean get() = app.active?.isPrimary ?: true
    override val sharesStremio: Boolean get() = me?.let { id -> app.loginOf(id).let { login -> app.profiles.count { app.loginOf(it.syncId) == login } > 1 } } == true
    override val hasStremioLogin: Boolean get() = me?.let { app.vault.stremioKey(app.loginOf(it)) } != null
    override val hasMetaAddon: Boolean get() = parts.addons.any { it.base != Stremio.CINEMETA && it.has("meta") }
    override fun connected(t: Tracker): Boolean = app.trackerSession(t) != null
    override fun offers(t: Tracker): Boolean = parts.mine?.trackers?.settings?.offers(t) ?: true
    override val publicMetaConnected: Boolean get() = me?.let { app.publicMeta.session(it) } != null
    override val letterboxdConnected: Boolean get() = parts.mine?.trackers?.settings?.letterboxdConnected() == true
    override fun speak(code: String) = Speech.speak(code)
    override fun offerLanguages(languages: Region.Languages, native: String) = Says.ask(
        Question(tr("Switch Loaf to {language}?", "language" to native), tr("This sets the interface, metadata, subtitle, and audio languages to match."),
            tr("Apply {language}", "language" to native), dismiss = tr("Just change region")) { speak(languages.app); app.phoneSettings.use(languages) },
    )
}

/** What the profile may not see of Settings, by page. */
private fun refused(app: AppModel): Set<String> = if (seesStremio(app)) emptySet() else setOf("addons")

/** A profile with a Stremio login of its own does; one on the primary's only where the primary lets it. */
private fun seesStremio(app: AppModel): Boolean = app.accountEdits.topicShown(SettingsTopic.Addons)

/** What stands on the page; the page itself is [SettingsCover]. */
@Composable
fun SettingsSheet(opening: SettingsOpening) {
    val way = LocalWay.current
    val parts = LocalApp.current
    val me = parts?.app?.active
    // The gallery has no app; a child's profile has no Settings, whatever asked for them.
    if (parts == null || me == null) return SheetHead(tr("nav.settings"), { way.settings = null }, Modifier.statusBarsPadding())
    if (me.kid) return LaunchedEffect(Unit) { way.settings = null }
    val app = parts.app
    // The profile's locked tabs hold Settings too, till its PIN is typed.
    if (app.settingsLocked) {
        val ask = remember(me.syncId) { Screen.Pin(me, PinAsk.Own { app.unlockSettings() }) }
        return Box(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()) { PinPad(app, ask) { way.settings = null } }
    }

    val nav = remember(me.syncId) { SettingsNav() }
    val catalog = remember(me.syncId) { SettingsCatalog(app.phoneSettings, AppFacts(parts)) }
    LaunchedEffect(opening.id) { nav.go(SettingsCatalog.way(opening.page)) }
    LaunchedEffect(nav.found) { if (nav.found != null) { delay(2_000); nav.found = null } }
    val note = app.settingsNote
    LaunchedEffect(note) { if (note != null) Says.say(tr("Couldn't save the change. Try again."), "exclamationmark.triangle") }
    BackHandler(nav.path.isNotEmpty()) { nav.back() }

    val focus = LocalFocusManager.current
    LaunchedEffect(nav.path) { focus.clearFocus() }
    val kept = rememberSaveableStateHolder()
    val spec = Motion.quick.here<Float>()
    val turns = if (LocalLayoutDirection.current == LayoutDirection.Rtl) -1 else 1
    CompositionLocalProvider(LocalSettingsNav provides nav) {
        AnimatedContent(
            nav.path.size to nav.path.lastOrNull(), Modifier.fillMaxSize(),
            {
                val way2 = if (nav.forward) turns else -turns
                (fadeIn(spec) + slideInHorizontally(Motion.quick.spec()) { way2 * it / 6 }) togetherWith (fadeOut(spec) + slideOutHorizontally(Motion.quick.spec()) { -way2 * it / 6 })
            }, label = "settings",
        ) { (depth, stop) ->
            kept.SaveableStateProvider("$depth ${stop?.key}") {
                CompositionLocalProvider(LocalStop provides stop) {
                    // The first page draws up to the screen's edge itself. Every other one stays clear of the bars, framed by SetPage or not.
                    val clear = if (stop == null) Modifier else Modifier.statusBarsPadding().navigationBarsPadding()
                    Box(Modifier.fillMaxSize().then(clear)) { if (stop == null) RootPage(catalog, app) else StopPage(catalog, app, stop) }
                }
            }
        }
    }
}

@Composable
private fun RootPage(catalog: SettingsCatalog, app: AppModel) {
    var query by rememberSaveable { mutableStateOf("") }
    var searching by rememberSaveable { mutableStateOf(false) }
    val scroll = rememberScrollState()
    val keys = LocalFocusManager.current
    // The words stay until the page is gone with them; the next search begins without.
    fun leave() { keys.clearFocus(); searching = false }
    BackHandler(searching) { leave() }
    val fade = Motion.quick.here<Float>(); val opens = Motion.open.here<Float>()
    val end = TransformOrigin(if (LocalLayoutDirection.current == LayoutDirection.Rtl) 0f else 1f, 0.5f)
    val reduced = LocalReduced.current
    AnimatedContent(searching, Modifier.fillMaxSize(), { fadeIn(fade) togetherWith fadeOut(fade) }, label = "search") { on ->
        if (!on) HubPage(catalog, app, seesStremio(app) || app.active?.shareWith != null, scroll) { query = ""; searching = true }
        else {
            // Opened by the search button, so the keyboard is wanted at once; not again on the way back from a result.
            val field = remember { FocusRequester() }
            LaunchedEffect(Unit) { if (query.isEmpty()) field.requestFocus() }
            SetPage(tr("nav.settings"), head = {
                // Out of the button that asked for it, and back into it.
                val grows = if (reduced) Modifier else Modifier.animateEnterExit(scaleIn(opens, 0.12f, end), scaleOut(opens, 0.12f, end))
                Row(grows.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 6.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                    Field(query, { query = it }, tr("Search settings"), Modifier.weight(1f), focus = field, shape = pill)
                    WordButton(tr("common.cancel")) { leave() }
                }
            }) {
                if (query.isNotEmpty()) Found(catalog, app, query)
                else {
                    val nav = LocalSettingsNav.current
                    val focus = LocalFocusManager.current
                    BeforeSearch(catalog, app, refused(app), { query = it }) { h -> focus.clearFocus(); open(nav, h) }
                }
            }
        }
    }
}

/** To what a search found, lit there for a moment. */
private fun open(nav: SettingsNav, h: SettingsCatalog.Hit) {
    nav.go(SettingsCatalog.way(h.page.id))
    nav.found = h.row.id
}

/** What a search finds, under the page it is on. */
@Composable
private fun ColumnScope.Found(catalog: SettingsCatalog, app: AppModel, query: String) {
    val nav = LocalSettingsNav.current
    val focus = LocalFocusManager.current
    val hits = catalog.search(catalog.hits(refused(app)), query).take(40)
    if (hits.isEmpty()) return SetUnfound(query)
    SetGroup {
        hits.forEachIndexed { i, h ->
            if (i > 0) SetBetween()
            val page = tr(h.page.label)
            SetLine(tr(h.row.label), page.takeIf { it != tr(h.row.label) }) {
                focus.clearFocus()
                open(nav, h)
            }
        }
    }
}

/** The page a stop stands for. */
@Composable
private fun StopPage(catalog: SettingsCatalog, app: AppModel, stop: Stop) {
    if (stop is Stop.Page && stop.id in refused(app)) return RestrictedPage(app, tr("Addons"), tr("Addons and their install links are restricted to the primary profile."))
    when (stop) {
        is Stop.Page -> when (stop.id) {
            "profiles" -> ProfilesPage()
            "harbor" -> HarborAccountPage()
            "stremio" -> StremioPage()
            "addons" -> AddonsPage()
            "trackers" -> TrackersPage()
            "storage" -> StoragePage()
            "usage" -> UsagePage()
            "about" -> AboutPage()
            "home.rows" -> HomeRowsPage()
            else -> catalog.page(stop.id)?.let { CatalogPageView(it) }
        }
        is Stop.Profile -> ProfilePage(stop.id)
        is Stop.Pick -> catalog.row(stop.row)?.let { row ->
            val nav = LocalSettingsNav.current
            val c = row.control as Control.Pick
            PickList(tr(row.label), c.options(), c.get()) { c.set(it); nav.back() }
        }
        is Stop.Order -> catalog.row(stop.row)?.let { OrderPage(catalog, it) }
        Stop.HomeLanguages -> HomeLanguagesPage()
        Stop.Adult -> AdultPage()
        is Stop.Key -> SettingsCatalog.keyRow(stop.field)?.let { KeyPage(it) }
        is Stop.Guide -> GuidePage(stop.field)
        Stop.Credits -> CreditsPage()
        is Stop.Licence -> LicencePage(stop.file)
        is Stop.Own -> stop.content()
    }
}

/** A page of the catalogue, its sections one under another. */
@Composable
private fun CatalogPageView(page: CatalogPage) = SetPage(tr(page.label)) {
    if (page.id.startsWith("trackers.")) TrackerTop(page.id.substringAfter('.'))
    for (section in page.sections) SetSection(section)
    if (page.id == "playback") TrailerLines()
}

/** A page's whole content where the profile may not see it. */
@Composable
private fun RestrictedPage(app: AppModel, title: String, text: String) {
    val way = LocalWay.current
    SetPage(title) {
        SetGroup(tr("Accessible for primary profile"), text) { SetLine(tr("Switch profile")) { way.settings = null; app.switchProfile() } }
    }
}
