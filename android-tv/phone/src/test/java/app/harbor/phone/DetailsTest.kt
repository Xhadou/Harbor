package app.harbor.phone

import app.harbor.core.titles.FactLink
import app.harbor.core.titles.TitleFacts
import app.harbor.core.titles.TitleFacts.Credit
import app.harbor.core.titles.TitleFacts.Line
import app.harbor.core.titles.TitleFacts.Named
import app.harbor.core.titles.TitleFacts.Value
import app.harbor.phone.pages.title.CrewMember
import app.harbor.phone.pages.title.FactTile
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class DetailsTest {
    private fun credit(label: String, vararg people: Pair<Int, String>) = Credit(label, people.map { Named(it.first, it.second) })
    private fun studios(label: String, vararg names: String) = Line(label, Value.Links(names.mapIndexed { i, n -> FactLink(n, FactLink.Kind.studio, "$i") }))
    private fun countries(vararg all: Pair<String, String>) = Line("Country", Value.Links(all.map { FactLink(it.second, FactLink.Kind.country, it.first) }))
    private fun text(label: String, words: String) = Line(label, Value.Text(words))
    private val english = Line("Original language", Value.Links(listOf(FactLink("English", FactLink.Kind.language, "en"))))

    @Test fun `one who did two things stands once`() {
        val crew = CrewMember.all(listOf(credit("Director", 1 to "Ann"), credit("Writers", 2 to "Bo", 1 to "Ann")))
        assertEquals(listOf("Ann", "Bo"), crew.map { it.name })
        assertEquals(listOf(listOf("Director", "Writer"), listOf("Writer")), crew.map { it.roles })
    }

    @Test fun `those who made it come first and producers last`() {
        val crew = CrewMember.all(
            listOf(credit("Director", 1 to "Ann"), credit("Producers", 2 to "Bo"), credit("Cinematography", 3 to "Cy"), credit("Music", 4 to "Di"), credit("Editor", 5 to "Ed")),
        )
        assertEquals(listOf("Ann", "Cy", "Di", "Ed", "Bo"), crew.map { it.name })
        assertEquals(listOf("Director", "Camera", "Music", "Editor", "Producer"), crew.flatMap { it.roles })
    }

    @Test fun `names without a number are kept apart`() {
        assertEquals(listOf("Ann", "Bo"), CrewMember.all(listOf(credit("Directors", 0 to "Ann", 0 to "Bo"))).map { it.name })
    }

    @Test fun `a film shows studio, country, language and status`() {
        val lines = listOf(text("Status", "Released"), studios("Studio", "Syncopy", "Universal", "Atlas"), countries("GB" to "United Kingdom"), english, text("Budget", "$100M"))
        val tiles = FactTile.all(lines, film = true)
        assertEquals(listOf("Studio", "Country", "Language", "Status"), tiles.map { it.label })
        assertEquals("Syncopy +2", tiles[0].value)
        assertNull("of several, none is opened by itself", tiles[0].opens)
        assertEquals("United Kingdom", tiles[1].value)
        assertEquals("GB", tiles[1].opens?.id)
    }

    @Test fun `a show shows its network and seasons`() {
        val lines = listOf(text("Status", "Ended"), Line("Seasons", Value.Seasons(4, 40)), studios("Networks", "HBO"), studios("Studio", "A"), countries("US" to "United States of America"), english)
        val tiles = FactTile.all(lines, film = false)
        assertEquals(listOf("Network", "Seasons", "Language", "Status"), tiles.map { it.label })
        assertEquals("4 · 40 episodes", tiles[1].value)
    }

    @Test fun `what is missing makes room for the next`() {
        val lines = listOf(text("Status", "Ended"), studios("Studio", "A"), countries("US" to "United States of America"))
        assertEquals(listOf("Status", "Studio", "Country"), FactTile.all(lines, film = false).map { it.label })
    }

    @Test fun `several countries are all named, in short`() {
        val tile = FactTile.all(listOf(countries("US" to "United States of America", "GB" to "United Kingdom")), film = true).single()
        assertEquals("US · UK", tile.value)
        assertNull(tile.opens)
    }

    @Test fun `a country unknown to the phone keeps its name`() {
        assertEquals("Atlantis", FactTile.all(listOf(countries("QQ" to "Atlantis")), film = true).single().value)
    }
}
