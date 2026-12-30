package app.harbor.phone.pages.library

import androidx.compose.runtime.Composable
import app.harbor.phone.base.LibraryTab
import app.harbor.phone.base.LocalApp
import app.harbor.phone.pages.Placeholder

@Composable
fun EntryList(tab: LibraryTab) {
    LocalApp.current?.mine?.trackers?.list(tab)?.let { return TrackerListPage(it) }
    Placeholder(tab.name)
}
