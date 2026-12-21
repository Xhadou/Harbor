package app.harbor.tv

import androidx.compose.runtime.Composable

/** This TV: how Harbor looks and moves here, its updates, and what it's made of. */
@Composable
internal fun ThisTvPage(model: AppModel, at: SettingsStep?, nav: SettingsNav) {
    when (at?.key) {
        null -> ThisTvTop(model)
        else -> GonePage(nav)
    }
}

@Composable
private fun ThisTvTop(model: AppModel) {
    val context = androidx.compose.ui.platform.LocalContext.current
    val chosen = Device.chosen
    SettingRow(
        "Look", if (chosen == null) "Auto picks ${tierName(Device.auto)} for this TV" else "Lighter looks move more smoothly on older TVs",
        chosen?.let(::tierName) ?: "Auto",
    ) {
        // Auto, then each look from the lightest.
        Device.choose(context, if (chosen == null) Tier.LITE else Tier.entries.getOrNull(chosen.ordinal + 1))
    }
    val release = model.update
    val status = model.updateStatus
    SettingRow(
        "Updates",
        when {
            status is UpdateStatus.Downloading -> "Downloading Harbor TV ${release?.version.orEmpty()}…"
            status is UpdateStatus.Installing -> "Installing…"
            status is UpdateStatus.Failed -> status.message
            status is UpdateStatus.NeedsPermission -> needsPermission(status)
            release != null -> "Harbor TV ${release.version} is ready"
            model.updateChecking -> "Looking for a newer version…"
            model.updateChecked -> "Harbor TV ${model.version} is the newest"
            else -> "Harbor TV ${model.version}"
        },
        if (release == null) "Check now" else if ((status as? UpdateStatus.Failed)?.byHand == true) "Open browser" else "Update",
    ) { if (release != null) model.updatePressed() else model.checkUpdateNow() }
    SettingRow("Licences", "Open-source software in Harbor TV and its source", "Open") { model.push(Screen.Licences) }
}

internal fun tierName(t: Tier) = t.name.lowercase().replaceFirstChar { it.uppercase() }
