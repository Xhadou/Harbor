package app.harbor.tv

import androidx.compose.runtime.Composable

/** Account & profiles: the profile, the Harbor account, and the Stremio login each profile uses. */
@Composable
internal fun AccountPage(model: AppModel, at: SettingsStep?, nav: SettingsNav) {
    when (at?.key) {
        null -> AccountTop(model)
        else -> GonePage(nav)
    }
}

@Composable
private fun AccountTop(model: AppModel) {
    val twice = rememberTwice()
    model.active?.let { p -> SettingRow("Profile", p.name, "Switch profile") { model.switchProfile() } }
    if (model.harbor.signedIn) SettingRow("Harbor account", "Profiles, library and progress, kept in step on every device", twice.label("harbor", "Sign out of Harbor")) {
        twice.press("harbor") { model.signOutHarbor() }
    }
    // A TV signed in to Stremio alone otherwise has no way back to its Harbor profiles.
    else SettingRow("Harbor account", "Bring your profiles, library and progress", "Sign in") { model.push(Screen.HarborLogin) }
    // A profile other than the primary uses the primary's Stremio login or its own, as on the Mac.
    val stremioChoice = model.stremioSource()
    val mainName = model.otherThanPrimary()
    if (stremioChoice == "primary") {
        SettingRow("Stremio", model.shareNote ?: "Using $mainName's account", "Use my own") { model.useOwnStremio() }
    } else {
        if (!model.vaultLogin) SettingRow("Stremio", "Signed in on this TV", twice.label("stremio", "Sign out")) { twice.press("stremio") { model.signOut() } }
        // Sharing hides this profile's own library and addons until it switches back: asked twice.
        if (stremioChoice == "own") SettingRow(
            if (model.vaultLogin) "Stremio" else "", model.shareNote ?: "Or use $mainName's. This profile's own library stays, hidden",
            twice.label("share", "Use $mainName's"), key = "stremio-share",
        ) { twice.press("share") { model.usePrimaryStremio() } }
    }
}
