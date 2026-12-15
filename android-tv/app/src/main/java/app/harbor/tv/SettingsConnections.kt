package app.harbor.tv

import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import kotlinx.serialization.json.JsonPrimitive

/** Connections & keys: the services that keep track of what you watch, and the keys Harbor uses. */
@Composable
internal fun ConnectionsPage(model: AppModel, at: SettingsStep?, nav: SettingsNav) {
    val key = at?.key
    when {
        key == null -> ConnectionsTop(model, nav)
        key == "keys" -> KeysPage(model, nav)
        key == "ratings" -> RatingsPage(model)
        key.startsWith("anime:") -> animeTracker(key.removePrefix("anime:"))?.let { AnimePage(model, nav, it) } ?: GonePage(nav)
        key.startsWith("signin:") -> animeTracker(key.removePrefix("signin:"))?.let { AnimeSignIn(model, nav, it) } ?: GonePage(nav)
        key.startsWith("key:") -> KEYS.firstOrNull { it.field == key.removePrefix("key:") }?.let { KeyPage(model, nav, it) } ?: GonePage(nav)
        else -> GonePage(nav)
    }
    SaveNote(model)
}

private fun animeTracker(name: String) = Tracker.entries.firstOrNull { it.anime && it.name.lowercase() == name }

@Composable
private fun ConnectionsTop(model: AppModel, nav: SettingsNav) {
    val twice = rememberTwice()
    val primaryName = model.otherThanPrimary()
    Tracker.entries.forEach { t ->
        val s = model.trackerSession(t)
        // MyAnimeList and AniList sign in through a phone, on a page with their list settings.
        if (t.anime) {
            val value = when {
                primaryName != null && model.signinSource(t.key) == "primary" -> if (s != null) "$primaryName's" else "Not connected"
                s != null -> "Connected"
                else -> "Not connected"
            }
            PageRow(t.label, "Update your list as you watch", value, nav, SettingsStep("anime:${t.name.lowercase()}", t.label))
            return@forEach
        }
        // A profile other than the primary uses the primary's connection or its own (Trackers).
        if (primaryName != null && model.signinSource(t.key) == "primary") {
            val detail = if (s != null) "Using $primaryName's" + (s.username?.let { " ($it)" } ?: "") else "$primaryName hasn't connected it"
            SettingRow(t.label, detail, "Use my own") { model.setSigninSource(t.key, "own") }
            return@forEach
        }
        if (s == null) SettingRow(t.label, "Mark what you watch on ${t.label} as you watch it", "Connect") { model.connect(t) }
        else SettingRow(t.label, "Connected" + (s.username?.let { " as $it" } ?: ""), twice.label(t.name, "Disconnect")) { twice.press(t.name) { model.disconnect(t) } }
        if (primaryName != null && model.primaryHas(t)) {
            SettingRow("", "Or use $primaryName's ${t.label}", "Use $primaryName's", key = "${t.label}-primary") { model.setSigninSource(t.key, "primary") }
        }
    }
    SettingsHeading("Keys and ratings")
    val set = KEYS.count { model.hasKey(it.field) }
    PageRow("Keys", "For posters, ratings and skipping", if (set == 0) "None set" else "$set of ${KEYS.size} set", nav, SettingsStep("keys", "Keys"))
    PageRow(
        "Ratings on title pages", "Which scores a title's page shows",
        if (model.settingOn("showDetailRatings", true)) "On" else "Off", nav, SettingsStep("ratings", "Ratings on title pages"),
    )
}

@Composable
private fun AnimePage(model: AppModel, nav: SettingsNav, t: Tracker) {
    val twice = rememberTwice()
    val primaryName = model.otherThanPrimary()
    val s = model.trackerSession(t)
    val prefix = t.name.lowercase()
    when {
        primaryName != null && model.signinSource(t.key) == "primary" -> {
            val detail = if (s != null) "Using $primaryName's" + (s.username?.let { " ($it)" } ?: "") else "$primaryName hasn't connected it"
            SettingRow(t.label, detail, "Use my own", key = "account") { model.setSigninSource(t.key, "own") }
        }
        // A build without its MyAnimeList app can't hold a connection (MacSession).
        t == Tracker.Mal && BuildConfig.MAL_CLIENT_ID.isEmpty() ->
            SettingRow(t.label, "This version of Harbor TV can't connect to MyAnimeList", null, key = "account", onClick = null)
        s == null -> PageRow("Connect", "Sign in on your phone", null, nav, SettingsStep("signin:$prefix", "Connect ${t.label}"), key = "account")
        else -> SettingRow(t.label, "Connected" + (s.username?.let { " as $it" } ?: ""), twice.label(t.name, "Disconnect"), key = "account") {
            twice.press(t.name) { model.disconnect(t) }
        }
    }
    if (primaryName != null && model.signinSource(t.key) == "own" && model.primaryHas(t)) {
        SettingRow("", "Or use $primaryName's ${t.label}", "Use $primaryName's", key = "primary") { model.setSigninSource(t.key, "primary") }
    }
    SettingsHeading("Your list")
    ToggleRow("Update as you watch", "An episode counts once most of it is watched", model.settingOn("${prefix}AutoSync", true)) {
        model.setSetting("${prefix}AutoSync" to JsonPrimitive(it))
    }
    ToggleRow("Count rewatches", "A finished show watched again adds a rewatch", model.settingOn("${prefix}CountRewatches", true)) {
        model.setSetting("${prefix}CountRewatches" to JsonPrimitive(it))
    }
}

@Composable
private fun AnimeSignIn(model: AppModel, nav: SettingsNav, t: Tracker) {
    // Connected meanwhile (from the Mac, say): nothing left to ask.
    if (model.trackerSession(t) != null && model.signinSource(t.key) == "own") return GonePage(nav)
    val ask = remember(t) { SignInAsk("Connect ${t.label}", "Sign in to ${t.label} on your phone, and it connects here.", t.name.lowercase()) }
    AskPage(model, ask) { answer ->
        model.connectAnime(t, answer)
        nav.up()
    }
}

/** A key Harbor uses: its sealed settings field (the Mac's name), its name, and what it brings. */
private class KeyInfo(val field: String, val label: String, val detail: String, val site: String)

private val KEYS = listOf(
    KeyInfo("tmdbKey", "TMDB", "Posters, cast, Discover and more like this", "themoviedb.org"),
    KeyInfo("omdbKey", "OMDb", "Rotten Tomatoes and Metacritic scores", "omdbapi.com"),
    KeyInfo("mdblistKey", "MDBList", "Scores from Letterboxd, Trakt and others", "mdblist.com"),
    KeyInfo("theIntroDbKey", "TheIntroDB", "Where intros and credits start and end", "theintrodb.org"),
)

@Composable
private fun KeysPage(model: AppModel, nav: SettingsNav) {
    if (!keysReady(model)) return
    val primaryName = model.otherThanPrimary()
    KEYS.forEach { k ->
        // A profile other than the primary uses the primary's key or its own (profile-keys.ts).
        if (primaryName != null && model.signinSource(k.field) == "primary") {
            val detail = if (model.primaryHasKey(k.field)) "Using $primaryName's" else "$primaryName hasn't set one"
            SettingRow(k.label, detail, "Use my own", key = k.field) { model.setSigninSource(k.field, "own") }
        } else {
            PageRow(k.label, k.detail, if (model.hasKey(k.field)) "Set" else "Not set", nav, SettingsStep("key:${k.field}", "${k.label} key"), key = k.field)
        }
    }
}

/** Keys travel sealed with the Harbor account: without its vault open here, there is nowhere to keep one. */
@Composable
private fun keysReady(model: AppModel): Boolean {
    when (model.vaultStatus) {
        VaultStatus.Ready -> return true
        VaultStatus.Locked -> {
            SettingsNote("Keys are kept sealed with your Harbor account. Unlock it on this TV to set them here.")
            SettingRow("Unlock", "With a code from another device, or your recovery key", "›") { model.push(Screen.Unlock) }
        }
        VaultStatus.Off -> SettingsNote(
            if (model.harbor.signedIn) "Keys are kept sealed with your Harbor account, which isn't set up for that yet."
            else "Keys are kept with a Harbor account. Sign in to one to set them here.",
        )
    }
    return false
}

@Composable
private fun KeyPage(model: AppModel, nav: SettingsNav, k: KeyInfo) {
    if (!keysReady(model)) return
    val twice = rememberTwice()
    val primaryName = model.otherThanPrimary()
    val ask = remember(k) {
        TextAsk(
            "${k.label} key", "Paste your ${k.label} key on your phone, or type it here.",
            listOf(AskField("key", "${k.label} key", secret = true)), help = "Get one free at ${k.site}",
        )
    }
    Column {
        AskPage(model, ask) { answer ->
            model.setKey(k.field, answer["key"])
            nav.up()
        }
        if (model.hasKey(k.field) && (primaryName == null || model.signinSource(k.field) == "own")) {
            SettingRow("Remove the key", "", twice.label(k.field, "Remove"), key = "remove") {
                twice.press(k.field) { model.setKey(k.field, null); nav.up() }
            }
        }
        if (primaryName != null && model.primaryHasKey(k.field)) {
            SettingRow("", "Or use $primaryName's key", "Use $primaryName's", key = "primary") {
                model.setSigninSource(k.field, "primary")
                nav.up()
            }
        }
    }
}

/** The scores a title's page can show beside IMDb's, by the Mac's fields (ratingShown reads them). */
private val RATINGS = listOf(
    "showRtDetail" to "Rotten Tomatoes",
    "showRtAudienceDetail" to "Rotten Tomatoes audience",
    "showLetterboxdDetail" to "Letterboxd",
    "showMetacriticDetail" to "Metacritic",
    "showTraktDetail" to "Trakt",
)

@Composable
private fun RatingsPage(model: AppModel) {
    val on = model.settingOn("showDetailRatings", true)
    ToggleRow("Ratings on title pages", "Scores from other sites beside IMDb's", on) { model.setSetting("showDetailRatings" to JsonPrimitive(it)) }
    // Each score only means something while the scores are shown.
    SoftSwap(on) { shown ->
        if (shown) Column {
            RATINGS.forEach { (field, label) ->
                ToggleRow(label, "", model.settingOn(field, true)) { model.setSetting(field to JsonPrimitive(it)) }
            }
            if (!model.hasKey("omdbKey") && !model.hasKey("mdblistKey")) SettingsNote("Scores need an OMDb or MDBList key, under Keys.")
        }
    }
}
