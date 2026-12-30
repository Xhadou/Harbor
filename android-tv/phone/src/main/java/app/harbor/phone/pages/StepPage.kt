package app.harbor.phone.pages

import androidx.compose.runtime.Composable
import app.harbor.phone.base.Page
import app.harbor.phone.look.Nothing
import app.harbor.phone.pages.discover.AwardPage
import app.harbor.phone.pages.discover.BrandsPage
import app.harbor.phone.pages.discover.CataloguesPage
import app.harbor.phone.pages.discover.CuratedPage
import app.harbor.phone.pages.discover.FeedPage
import app.harbor.phone.pages.discover.FolderPage
import app.harbor.phone.pages.discover.ServicePage
import app.harbor.phone.pages.library.AddonCollectionPage
import app.harbor.phone.pages.library.CalendarPage
import app.harbor.phone.pages.library.CollectionPage
import app.harbor.phone.pages.library.CollectionsPage
import app.harbor.phone.pages.library.DownloadsPage
import app.harbor.phone.pages.library.EntryList
import app.harbor.phone.pages.lists.GridPage
import app.harbor.phone.pages.lists.PeoplePage
import app.harbor.phone.pages.lists.PersonPage
import app.harbor.phone.pages.lists.SagaPage
import app.harbor.phone.pages.search.KindPage
import app.harbor.phone.pages.title.EpisodePage
import app.harbor.phone.pages.title.TitlePage

/** The page a step stands for. */
@Composable
fun StepPage(page: Page) = when (page) {
    is Page.Title -> TitlePage(page.title, page.resume)
    is Page.Episode -> EpisodePage(page.title, page.video, page.meta)
    is Page.Grid -> GridPage(page.list)
    is Page.Person -> PersonPage(page.person)
    is Page.People -> PeoplePage(page.trade)
    is Page.Saga -> SagaPage(page.saga)
    is Page.Collection -> CollectionPage(page.id)
    is Page.AddonCollection -> AddonCollectionPage(page.title)
    is Page.Curated -> CuratedPage(page.name)
    is Page.Prize -> AwardPage(page.award)
    is Page.Brands -> BrandsPage(page.kind)
    is Page.Service -> ServicePage(page.service)
    is Page.Folder -> FolderPage(page.row, page.folder, page.list)
    is Page.OfFeed -> FeedPage(page.feed)
    Page.Catalogues -> CataloguesPage()
    Page.Collections -> CollectionsPage()
    Page.Downloads -> DownloadsPage()
    Page.Calendar -> CalendarPage()
    is Page.Entries -> EntryList(page.tab)
    is Page.Kind -> KindPage(page.list)
}

/** Where a page isn't built yet. */
@Composable
fun Placeholder(title: String) = PageFrame(title) { item { Nothing("square.stack", title) } }
