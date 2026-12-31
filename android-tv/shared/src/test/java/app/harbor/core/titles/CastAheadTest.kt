package app.harbor.core.titles

import app.harbor.core.library.KidsGate
import app.harbor.core.library.Viewer
import app.harbor.tv.LibItem
import app.harbor.tv.Meta
import app.harbor.tv.TitleExtras
import app.harbor.tv.TvProfile
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

class CastAheadTest {
    @Test fun `what can be asked from the card is asked beside the details`() = runTest {
        val asked = CompletableDeferred<Unit>()
        var later = 0
        val film = Meta(id = "tt1", type = "movie", name = "Film", tmdb = 5)
        val source = object : TitleSource {
            // The details answer only once the cast has been asked for.
            override suspend fun meta(m: Meta): Meta { asked.await(); return m }
            override suspend fun place(m: Meta): LibItem? = null
            override suspend fun watched(m: Meta, place: LibItem?) = emptySet<String>() to false
            override suspend fun ahead(m: Meta): TitleExtras { asked.complete(Unit); return TitleExtras(emptyList(), emptyList(), rating = "PG") }
            override suspend fun extras(m: Meta): TitleExtras? { later++; return null }
        }
        val grown = Viewer.of(TvProfile("p", "P", null, "#888888", isPrimary = true))
        val model = TitleModel(backgroundScope, film, source, KidsGate(null, grown))
        model.load()
        assertEquals("PG", model.state.value.extras?.rating)
        assertEquals(0, later)
    }
}
