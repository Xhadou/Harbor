package app.harbor.phone

import app.harbor.core.library.LibraryAccount
import app.harbor.core.library.LibraryMarks
import app.harbor.core.library.LibraryModel
import app.harbor.core.library.TitleCollection
import app.harbor.core.library.TitleLibrary
import app.harbor.phone.pages.library.CollectionKeeper
import app.harbor.phone.pages.library.LibraryInputs
import app.harbor.phone.pages.library.LibraryInputs.Change
import app.harbor.tv.LibItem
import app.harbor.tv.Meta
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class LibraryFollowsTest {
    private fun settings(vararg pairs: Pair<String, String>) = JsonObject(pairs.associate { it.first to JsonPrimitive(it.second) })

    @Test fun eachChangeIsToldForWhatItTouches() {
        val was = LibraryInputs()
        assertEquals(emptySet<Change>(), was.since(was))
        assertEquals(setOf(Change.rules, Change.calendar), was.copy(key = "k").since(was))
        assertEquals(setOf(Change.source), was.copy(settings = settings("calendarSource" to "all")).since(was))
        assertEquals(setOf(Change.titles), was.copy(titles = listOf("tt1")).since(was))
        assertEquals(setOf(Change.calendar), was.copy(signins = listOf("trakt")).since(was))
    }

    /** A login whose library is what [answers] gives, one asking after another. */
    private class Account(val answers: ArrayDeque<suspend () -> List<LibItem>>) : LibraryAccount {
        override suspend fun stremioKey() = "key"
        override suspend fun share() = null
        override fun watchesApart() = false
        override suspend fun privatePlaces() = emptyList<LibItem>()
        override suspend fun watchedMarks() = LibraryMarks()
        override suspend fun titles() = emptyList<app.harbor.core.library.KeptTitle>()
        override suspend fun recordTitle(meta: Meta, forms: List<String>, on: Boolean) = true
        override suspend fun recordOwnership(profile: String, ids: List<String>, on: Boolean, t: Long) = true
        override suspend fun library(key: String) = answers.removeFirst()()
        override suspend fun setInLibrary(key: String, id: String, type: String, name: String, poster: String?, on: Boolean) {}
        override suspend fun clearHistory(key: String, id: String) {}
    }

    private fun item(id: String, temp: Boolean = false) = LibItem(_id = id, name = id, type = "movie", temp = temp)

    @Test fun aLateAnswerDoesNotTakeTheNewerOnesPlace() = runTest {
        val late = CompletableDeferred<Unit>()
        val account = Account(ArrayDeque(listOf(suspend { withContext(NonCancellable) { late.await() }; listOf(item("old")) }, suspend { listOf(item("new")) })))
        val model = LibraryModel(this, TitleLibrary(account, { null }))
        model.load(); advanceUntilIdle()
        model.reload(); advanceUntilIdle()
        late.complete(Unit); advanceUntilIdle()
        assertEquals(listOf("new"), model.state.value.library.saved.map { it.id })
    }

    @Test fun aSettingCountsAtTheNextReading() = runTest {
        var now = settings()
        val both = listOf(item("saved"), item("begun", temp = true))
        val library = TitleLibrary(Account(ArrayDeque(listOf(suspend { both }, suspend { both }))), { now })
        assertEquals(1, library.load().saved.size)
        now = JsonObject(mapOf("libraryBookmarkedOnly" to JsonPrimitive(false)))
        assertEquals(2, library.load().saved.size)
    }

    @Test fun collectionsHaveOneKeeperWhichHomeFollows() {
        var told = 0
        val keeper = CollectionKeeper(Memory(), "p") { told++ }
        val id = keeper.collections.create("Mine", listOf(TitleCollection.Item("tt1", "movie", "One")))
        keeper.changed()
        assertEquals(1, keeper.version)
        assertEquals(1, told)
        assertEquals("Mine", keeper.collections.collection(id)!!.name)
    }
}
