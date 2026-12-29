package app.harbor.phone.pages.settings

import androidx.compose.runtime.Composable
import app.harbor.core.base.tr
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.SettingsOpening
import app.harbor.phone.look.SheetHead

/** What stands in the sheet; the sheet itself is `MainTabs`'. */
@Composable
fun SettingsSheet(opening: SettingsOpening) {
    val way = LocalWay.current
    SheetHead(tr("nav.settings"), { way.settings = null })
}
