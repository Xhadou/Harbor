package app.harbor.tv

import androidx.compose.runtime.Composable

/** Connections & keys: the services that keep track of what you watch, and the keys Harbor uses. */
@Composable
internal fun ConnectionsPage(model: AppModel, at: SettingsStep?, nav: SettingsNav) {
    when (at?.key) {
        null -> ConnectionsTop(model)
        else -> GonePage(nav)
    }
}

@Composable
private fun ConnectionsTop(model: AppModel) {
    val twice = rememberTwice()
    val primaryName = model.otherThanPrimary()
    Tracker.entries.forEach { t ->
        val s = model.trackerSession(t)
        // A profile other than the primary uses the primary's connection or its own (Trackers).
        if (primaryName != null && model.signinSource(t.key) == "primary") {
            val detail = if (s != null) "Using $primaryName's" + (s.username?.let { " ($it)" } ?: "") else "$primaryName hasn't connected it"
            SettingRow(t.label, detail, "Use my own") { model.setSigninSource(t.key, "own") }
            return@forEach
        }
        // MyAnimeList and AniList sign in only on the Mac: no code to type here.
        if (s == null && t.anime) SettingRow(t.label, "Connect it in Harbor on your Mac to update your list as you watch", null, onClick = null)
        else if (s == null) SettingRow(t.label, "Mark what you watch on ${t.label} as you watch it", "Connect") { model.connect(t) }
        else SettingRow(t.label, "Connected" + (s.username?.let { " as $it" } ?: ""), twice.label(t.name, "Disconnect")) { twice.press(t.name) { model.disconnect(t) } }
        if (primaryName != null && model.primaryHas(t)) {
            SettingRow("", "Or use $primaryName's ${t.label}", "Use $primaryName's", key = "${t.label}-primary") { model.setSigninSource(t.key, "primary") }
        }
    }
}
