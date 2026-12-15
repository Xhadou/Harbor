package app.harbor.tv

import androidx.compose.runtime.Composable

/** Addons & sources: where titles and sources come from, and which sources come first. */
@Composable
internal fun AddonsPage(model: AppModel, at: SettingsStep?, nav: SettingsNav) {
    when (at?.key) {
        null -> SettingsNote(if (model.active == null && !model.harbor.signedIn) "Your addons come from your Stremio account." else "This profile's addons come from its Stremio account.")
        else -> GonePage(nav)
    }
}
