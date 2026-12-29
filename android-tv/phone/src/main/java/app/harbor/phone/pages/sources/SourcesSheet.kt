package app.harbor.phone.pages.sources

import androidx.compose.runtime.Composable
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.SourcesRequest
import app.harbor.phone.look.SheetHead

/** What stands in the sheet; the sheet itself is `MainTabs`'. */
@Composable
fun SourcesSheet(request: SourcesRequest) {
    val way = LocalWay.current
    SheetHead(request.title.name, { way.sources = null })
}
