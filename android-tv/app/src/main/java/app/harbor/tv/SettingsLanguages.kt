package app.harbor.tv

import androidx.compose.runtime.Composable

/** Languages & subtitles: the languages Harbor looks for, and how subtitles look. */
@Composable
internal fun LanguagesPage(model: AppModel, at: SettingsStep?, nav: SettingsNav) {
    when (at?.key) {
        null -> SettingRow("Subtitle size", "For every video on this TV", model.tvSettings.subSize.label) { model.tvSettings.nextSubSize() }
        else -> GonePage(nav)
    }
}
