package app.harbor.core.browse

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Test

class CatalogueListTest {
    private fun addon(id: String, name: String, vararg c: Triple<String, String, String>) = Json.parseToJsonElement(
        """{"transportUrl":"https://$id.example/key/manifest.json","manifest":{"id":"$id","name":"$name","catalogs":[${
            c.joinToString(",") { """{"type":"${it.first}","id":"${it.second}","name":"${it.third}"}""" }
        }]}}""",
    ).jsonObject

    private val all = AddonCatalogue.of(
        listOf(
            addon("a", "Alpha", Triple("movie", "top", "Popular"), Triple("series", "top", "Popular"), Triple("movie", "new", "New")),
            addon("b", "Beta", Triple("anime", "season", "This season"), Triple("movie", "top", "Best")),
        ),
    )

    @Test fun pinnedFirstHiddenGoneTheRestUnderTheirAddon() {
        val l = CatalogueList(all, pinned = listOf("b-movie-top", "gone-movie-x", "a-movie-new"), hidden = setOf("a-series-top"))
        assertEquals(listOf("b-movie-top", "a-movie-new"), l.pinned.map { it.key })
        assertEquals(listOf(listOf("a-movie-top"), listOf("b-anime-season")), l.shown.map { s -> s.catalogues.map { it.key } })
        assertEquals(listOf("movie", "series", "anime"), l.types)
        assertEquals(listOf("a", "c", "b"), CatalogueList.move(listOf("a", "b", "c"), "b", 1))
        assertEquals(listOf("a"), CatalogueList.flip(listOf("a", "b"), "b"))
    }

    @Test fun anAddonInstalledTwiceOrACatalogueNamedTwiceStandsOnce() {
        val twice = addon("a", "Alpha", Triple("movie", "top", "Popular"), Triple("movie", "top", "Popular again"), Triple("series", "top", "Popular"))
        assertEquals(listOf("a-movie-top" to "Popular", "a-series-top" to "Popular"), AddonCatalogue.of(listOf(twice, twice)).map { it.key to it.name })
    }
}
