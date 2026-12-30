package app.harbor.core.browse

import app.harbor.tv.Meta
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

/** Rows that come to a page from elsewhere, and one made of what the others hold. */
@OptIn(ExperimentalCoroutinesApi::class)
class FeedRowsTest {
    private fun titles(vararg ids: Int) = ids.map { Meta(id = "tt$it", type = "movie", name = "T$it", poster = "p") }
    private fun row(key: String, vararg ids: Int) = BrowseRow(key, key, items = titles(*ids))
    private fun spec(key: String, vararg ids: Int, wait: CompletableDeferred<Unit>? = null) = RowSpec(key, key) { wait?.await(); titles(*ids) }
    private fun TestScope.page(vararg specs: RowSpec) = FeedModel(RowsLoader(specs.toList()), backgroundScope)
    private val FeedModel.keys get() = state.value.rows.map { it.key }

    @Test fun theyStandOverThePagesOwnWheneverTheyCome() = runTest(UnconfinedTestDispatcher()) {
        val early = page(spec("a", 1, 2, 3, 4))
        early.lead(listOf(row("mine", 9)))
        assertEquals("nothing before the page has something", emptyList<String>(), early.keys)
        early.start()
        advanceUntilIdle()
        assertEquals(listOf("mine", "a"), early.keys)
        early.lead(listOf(row("other", 8)))
        assertEquals("others take their place", listOf("other", "a"), early.keys)
        early.lead(emptyList())
        assertEquals(listOf("a"), early.keys)
        early.lead(listOf(row("mine", 9)))
        early.renew(RowsLoader(listOf(spec("b", 5, 6, 7, 8))))
        assertEquals("and stay as the page is pulled down", listOf("mine", "b"), early.keys)
    }

    @Test fun aPageWithNothingOfItsOwnShowsThem() = runTest(UnconfinedTestDispatcher()) {
        val page = page(RowSpec("a", "A") { throw BrowseFailure.Unreachable })
        page.start()
        advanceUntilIdle()
        page.lead(listOf(row("mine", 9)))
        assertEquals(BrowsePage.State.Ready, page.state.value.state)
        assertEquals(listOf("mine"), page.keys)
    }

    @Test fun aRowIsMadeOfTheOthersAndGrowsAtItsEnd() = runTest(UnconfinedTestDispatcher()) {
        val late = CompletableDeferred<Unit>()
        val page = page(spec("listA", 1, 2, 3, 4), spec("b", 5, 6, 7, 8), spec("c", 10, 11, 12, 13), spec("d", 20, 21, 22, 24, wait = late))
        page.made = FeedModel.Made(BrowseRow("even", "Even", items = emptyList()), "list") { l ->
            l.held { it != "b" }.filter { it.id.removePrefix("tt").toInt() % 2 == 0 }.reversed()
        }
        page.start()
        testScheduler.advanceTimeBy(4_000)
        late.complete(Unit)
        advanceUntilIdle()
        assertEquals(listOf("listA", "even", "b", "c", "d"), page.keys)
        assertEquals(listOf("tt24", "tt22", "tt20", "tt12", "tt10", "tt4", "tt2"), page.state.value.rows[1].row.items.map { it.id })
    }
}
