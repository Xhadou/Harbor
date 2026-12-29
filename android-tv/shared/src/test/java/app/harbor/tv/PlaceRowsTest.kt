package app.harbor.tv

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Movies' and Shows' rows: which addon catalogs they are, and how they come onto the page. */
@OptIn(ExperimentalCoroutinesApi::class)
class PlaceRowsTest {
    private fun catalog(id: String, name: String = id, type: String = "movie", browsable: Boolean = true) = Catalog(type, id, name, emptyList(), browsable)
    private fun addon(name: String, vararg c: Catalog) = Addon("https://$name.test", name, emptyList(), c.toList())

    // ---- which rows

    @Test fun everyAddonHasItsFirstCatalogBeforeAnyHasASecond() {
        val big = addon("Big", *(1..30).map { catalog("b$it") }.toTypedArray())
        val rows = addonRows(listOf(big, addon("Small", catalog("s1"), catalog("s2")), addon("One", catalog("o1"))), "movie", emptyList(), max = 6)
        assertEquals(listOf("b1", "b2", "b3", "s1", "s2", "o1"), rows.map { it.id })
    }

    @Test fun noAddonIsLeftOutHoweverManyThereAre() {
        val many = (1..40).map { addon("A$it", catalog("x$it"), catalog("y$it")) }
        assertEquals((1..40).map { "A$it" }, addonRows(many, "movie", emptyList()).map { it.addon })
    }

    @Test fun aNameThatIsThereAlreadyGetsItsAddonsName() {
        val rows = addonRows(listOf(addon("One", catalog("a", "Popular"), catalog("b", "New"), catalog("e", "Only")), addon("Two", catalog("c", "new"), catalog("d", ""))), "movie", listOf("Popular", "Action"))
        assertEquals(listOf("Popular · One", "New · One", "Only", "new · Two", "Two"), rows.map { it.title })
    }

    @Test fun twoOfANameFromOneAddonAreStillTwoRows() {
        val rows = addonRows(listOf(addon("One", catalog("a", "New"), catalog("b", "New")), addon("One", catalog("c", "New")).copy(base = "https://other.test")), "movie", emptyList())
        assertEquals(listOf("New · One", "New · One 2", "New · One 3"), rows.map { it.title })
    }

    @Test fun searchesOtherTypesAndCinemetaAreNoRows() {
        val rows = addonRows(listOf(addon("One", catalog("s", browsable = false), catalog("t", type = "series")), addon("x", catalog("top")).copy(base = "https://v3-cinemeta.strem.io")), "movie", emptyList())
        assertTrue(rows.isEmpty())
    }

    // ---- landing

    private suspend fun TestScope.landed(vararg takes: Long): List<Pair<Long, List<Int>>> {
        val out = ArrayList<Pair<Long, List<Int>>>()
        landing(takes.map { t -> async { delay(t); t } }, 2_000) { l -> out += currentTime to l.map { it.first } }
        return out
    }

    @Test fun rowsLandInThePagesOrder() = runTest {
        assertEquals(listOf(300L to listOf(0, 1), 500L to listOf(2)), landed(300, 100, 500))
    }

    @Test fun aSlowOneHoldsTheOthersBackForAMomentOnlyAndComesAfterThem() = runTest {
        assertEquals(listOf(100L to listOf(0), 2_150L to listOf(2, 3), 9_000L to listOf(1)), landed(100, 9_000, 200, 150))
    }

    @Test fun whatIsThereAlreadyLandsAtOnce() = runTest {
        var at = -1L
        landing(listOf(CompletableDeferred(1), CompletableDeferred(2)), 2_000) { at = currentTime }
        assertEquals(0L, at)
        landing(emptyList<CompletableDeferred<Int>>(), 2_000) { error("nothing to land") }
    }

    // ---- the page

    private fun row(id: String) = CatalogRow(id, "https://$id.test", id, id)
    private fun titles(id: String) = listOf(Meta("$id-1", "movie", id))

    private class Page { var rows = emptyList<String>(); var busy = false; var failed = false; val asked = ArrayList<String>() }
    private fun TestScope.page(p: Page, ask: suspend (String) -> List<Meta>) = PlaceRows(
        backgroundScope, StandardTestDispatcher(testScheduler), { p.asked += it.id; ask(it.id) },
    ) { rows, busy, failed -> p.rows = rows.map { it.title }; p.busy = busy; p.failed = failed }

    @Test fun aRowThatFailedIsAskedForAgainAndOnlyThat() = runTest {
        val p = Page(); var down = true
        val rows = page(p) { if (it == "b" && down) error("offline") else titles(it) }
        val plan = listOf(row("a"), row("b"), row("c"))
        rows.follow(plan, onScreen = false); runCurrent()
        assertEquals(listOf("a", "c"), p.rows); assertTrue(p.failed); assertFalse(p.busy)
        down = false; p.asked.clear()
        assertFalse(rows.follow(plan, onScreen = false)); runCurrent()
        assertEquals(listOf("b"), p.asked)
        // The ones on the page stay where they are.
        assertEquals(listOf("a", "c", "b"), p.rows); assertFalse(p.failed)
        p.asked.clear()
        rows.follow(plan, onScreen = false); runCurrent()
        assertTrue(p.asked.isEmpty())
    }

    @Test fun whenAllFailThePageSaysSo() = runTest {
        val p = Page()
        page(p) { error("offline") }.follow(listOf(row("a"), row("b")), onScreen = false); runCurrent()
        assertTrue(p.rows.isEmpty()); assertTrue(p.failed); assertFalse(p.busy)
    }

    @Test fun addonsArrivingWhileThePageIsSeenJoinAtTheEnd() = runTest {
        val p = Page()
        val rows = page(p) { titles(it) }
        rows.follow(listOf(row("a"), row("z")), onScreen = false); runCurrent()
        p.asked.clear()
        rows.follow(listOf(row("a"), row("m"), row("z")), onScreen = true); runCurrent()
        assertEquals(listOf("a", "z", "m"), p.rows)
        assertEquals(listOf("m"), p.asked)
    }

    @Test fun openedAnewThePageIsInOrderAndARemovedAddonIsGone() = runTest {
        val p = Page()
        val rows = page(p) { titles(it) }
        rows.follow(listOf(row("a"), row("old"), row("z")), onScreen = false); runCurrent()
        p.asked.clear()
        assertTrue(rows.follow(listOf(row("a"), row("m"), row("z")), onScreen = false)); runCurrent()
        assertEquals(listOf("a", "m", "z"), p.rows)
        assertEquals(listOf("m"), p.asked)
    }

    @Test fun aRequestUnderWayIsNotMadeTwice() = runTest {
        val p = Page()
        val rows = page(p) { delay(500); titles(it) }
        rows.follow(listOf(row("a")), onScreen = false); runCurrent()
        rows.follow(listOf(row("a"), row("b")), onScreen = true); advanceUntilIdle(); delay(5_000)
        assertEquals(listOf("a", "b"), p.asked)
        assertEquals(listOf("a", "b"), p.rows)
    }

    @Test fun anotherProfileStartsWithNothing() = runTest {
        val p = Page()
        val rows = page(p) { delay(500); titles(it) }
        rows.follow(listOf(row("a")), onScreen = false); runCurrent()
        rows.forget(); delay(5_000)
        assertTrue(p.rows.isEmpty())
        rows.follow(listOf(row("a")), onScreen = false); delay(5_000)
        assertEquals(listOf("a"), p.rows)
    }

    @Test fun anEmptyCatalogIsNoRowAndNoFailure() = runTest {
        val p = Page()
        page(p) { if (it == "a") emptyList() else titles(it) }.follow(listOf(row("a"), row("b")), onScreen = false); runCurrent()
        assertEquals(listOf("b"), p.rows); assertFalse(p.failed)
    }
}
