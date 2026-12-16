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

/*
 * A row whose press changes what it says (Connect, then Disconnect; Use my own, then Connect) is one
 * SettingRow with its words worked out first: a row that changed into another would drop the focus.
 * The "Or use the primary's" row goes away when pressed, so it hands the focus to the row above first.
 */

@Composable
private fun ConnectionsTop(model: AppModel, nav: SettingsNav) {
    val twice = rememberTwice()
    val primaryName = model.otherThanPrimary()
    val rows = LocalSettingsRows.current
    Tracker.entries.forEach { t ->
        val s = model.trackerSession(t)
        val usesPrimary = primaryName != null && model.signinSource(t.key) == "primary"
        // MyAnimeList and AniList sign in through a phone, on a page with their list settings.
        if (t.anime) {
            val value = when {
                usesPrimary -> if (s != null) "$primaryName's" else "Not connected"
                s != null -> "Connected"
                else -> "Not connected"
            }
            PageRow(t.label, "Update your list as you watch", value, nav, SettingsStep("anime:${t.name.lowercase()}", t.label))
            return@forEach
        }
        // A profile other than the primary uses the primary's connection or its own (Trackers).
        val detail = when {
            usesPrimary -> if (s != null) "Using $primaryName's" + (s.username?.let { " ($it)" } ?: "") else "$primaryName hasn't connected it"
            s == null -> "Mark what you watch on ${t.label} as you watch it"
            else -> "Connected" + (s.username?.let { " as $it" } ?: "")
        }
        val value = when {
            usesPrimary -> "Use my own"
            s == null -> "Connect"
            else -> twice.label(t.name, "Disconnect")
        }
        SettingRow(t.label, detail, value) {
            when {
                usesPrimary -> model.setSigninSource(t.key, "own")
                s == null -> model.connect(t)
                else -> twice.press(t.name) { model.disconnect(t) }
            }
        }
        if (!usesPrimary && primaryName != null && model.primaryHas(t)) {
            SettingRow("", "Or use $primaryName's ${t.label}", "Use $primaryName's", key = "${t.label}-primary") {
                rows?.focus(t.label)
                model.setSigninSource(t.key, "primary")
            }
        }
    }
    SettingsHeading("Keys and ratings")
    val set = KEYS.count { model.hasKey(it.field) }
    // Keys live sealed in the Harbor account: without one, the row says so and opens nothing.
    val keysNote = when (model.vaultStatus) {
        VaultStatus.Off -> if (model.harbor.signedIn) "Kept sealed with your Harbor account, which isn't set up for that yet" else "Kept with a Harbor account; sign in to one to set them"
        else -> null
    }
    SettingRow(
        "Keys", keysNote ?: "For posters, ratings and skipping",
        if (keysNote != null) null else listOf(if (set == 0) "None set" else "$set of ${KEYS.size} set", "›").joinToString("  "),
        onClick = if (keysNote != null) null else ({ nav.open(SettingsStep("keys", "Keys"), from = "Keys") }),
    )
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
    val rows = LocalSettingsRows.current
    val usesPrimary = primaryName != null && model.signinSource(t.key) == "primary"
    // A build without its MyAnimeList app can't hold a connection (MacSession).
    val noApp = t == Tracker.Mal && BuildConfig.MAL_CLIENT_ID.isEmpty()
    val title = when {
        usesPrimary || noApp || s != null -> t.label
        else -> "Connect"
    }
    val detail = when {
        usesPrimary -> if (s != null) "Using $primaryName's" + (s.username?.let { " ($it)" } ?: "") else "$primaryName hasn't connected it"
        noApp -> "This version of Harbor TV can't connect to MyAnimeList"
        s == null -> "Sign in on your phone"
        else -> "Connected" + (s.username?.let { " as $it" } ?: "")
    }
    val value = when {
        usesPrimary -> "Use my own"
        noApp -> null
        s == null -> "›"
        else -> twice.label(t.name, "Disconnect")
    }
    val act: (() -> Unit)? = when {
        usesPrimary -> ({ model.setSigninSource(t.key, "own") })
        noApp -> null
        s == null -> ({ nav.open(SettingsStep("signin:$prefix", "Connect ${t.label}"), from = "account") })
        else -> ({ twice.press(t.name) { model.disconnect(t) } })
    }
    SettingRow(title, detail, value, key = "account", onClick = act)
    if (!usesPrimary && primaryName != null && model.primaryHas(t)) {
        SettingRow("", "Or use $primaryName's ${t.label}", "Use $primaryName's", key = "primary") {
            rows?.focus("account")
            model.setSigninSource(t.key, "primary")
        }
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
        val usesPrimary = primaryName != null && model.signinSource(k.field) == "primary"
        SettingRow(
            k.label,
            if (usesPrimary) (if (model.primaryHasKey(k.field)) "Using $primaryName's" else "$primaryName hasn't set one") else k.detail,
            if (usesPrimary) "Use my own" else (if (model.hasKey(k.field)) "Set  ›" else "Not set  ›"),
            key = k.field,
        ) {
            if (usesPrimary) model.setSigninSource(k.field, "own")
            else nav.open(SettingsStep("key:${k.field}", "${k.label} key"), from = k.field)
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
    "showMalDetail" to "MyAnimeList",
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
