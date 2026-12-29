package app.harbor.phone.pages.library

import androidx.compose.runtime.Composable
import app.harbor.core.base.tr
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.CollectionDraft
import app.harbor.phone.look.SheetHead

/** What stands in the sheet; the sheet itself is `MainTabs`'. */
@Composable
fun CollectionEditor(draft: CollectionDraft) {
    val way = LocalWay.current
    SheetHead(tr("New collection"), { way.editing = null })
}
