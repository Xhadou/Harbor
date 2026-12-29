package app.harbor.tv

import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** What a search finds, from several places at once. */
class TitleSearchTest {
    private fun film(id: String, name: String, year: String? = null) = Meta(id = id, type = "movie", name = name, releaseInfo = year)
    private fun show(id: String, name: String, year: String? = null) = Meta(id = id, type = "series", name = name, releaseInfo = year)
    private fun of(kind: SearchSource.Kind) = SearchSource(kind) { emptyList() }
    private fun rows(vararg asked: Pair<SearchSource.Kind, List<Meta>>) = searchRows(asked.map { of(it.first) }, asked.map { it.second })
    private fun ids(rows: List<Row>) = rows.associate { r -> r.title to r.items.map { it.id } }

    @Test fun aTitleOnlyOnePlaceKnowsIsFound() {
        val r = rows(
            SearchSource.Kind.TMDB to listOf(film("tmdb:movie:1", "A regional film")),
            SearchSource.Kind.ADDON to listOf(show("own:7", "Only in the addon")),
            SearchSource.Kind.ANIME to listOf(show("kitsu:9", "Only an anime")),
            SearchSource.Kind.CINEMETA to listOf(film("tt1", "Known everywhere")),
        )
        assertEquals(mapOf("Films" to listOf("tmdb:movie:1", "tt1"), "Series" to listOf("own:7"), "Anime and more" to listOf("kitsu:9")), ids(r))
    }

    @Test fun aTitleShowsOnceByItsImdbIdInTheBestPlace() {
        val r = rows(
            SearchSource.Kind.TMDB to listOf(film("tmdb:movie:1", "Dune: Part Two", "2024"), film("tmdb:movie:2", "Dune", "1984")),
            SearchSource.Kind.CINEMETA to listOf(film("tt9", "Dune", "2021"), film("tt1", "Dune Part Two", "2024")),
        )
        assertEquals(listOf("tt1", "tmdb:movie:2", "tt9"), r.single().items.map { it.id })
    }

    @Test fun anAnimeAmongTheSeriesIsNotListedTwice() {
        val r = rows(
            SearchSource.Kind.ANIME to listOf(show("kitsu:1", "Frieren", "2023"), show("kitsu:2", "Frieren Shorts", "2023")),
            SearchSource.Kind.CINEMETA to listOf(show("tt5", "Frieren", "2023–")),
        )
        assertEquals(mapOf("Series" to listOf("tt5"), "Anime and more" to listOf("kitsu:2")), ids(r))
    }

    @Test fun eachAddonGetsItsTurnAndChannelsAreLeftOut() {
        val r = rows(
            SearchSource.Kind.ADDON to List(3) { film("a$it", "A $it") },
            SearchSource.Kind.ADDON to listOf(film("b0", "B 0"), Meta(id = "c", type = "channel", name = "A channel")),
        )
        assertEquals(mapOf("Films" to listOf("a0", "b0", "a1", "a2")), ids(r))
    }

    @Test fun whatComesLateIsAddedAtTheEnds() {
        val shown = listOf(Row("Films", listOf(film("tt1", "One"), film("tt2", "Two"))))
        val now = listOf(Row("Films", listOf(film("own:0", "Zero"), film("tt1", "One"), film("tt2", "Two"))), Row("Series", listOf(show("tt3", "Three"))))
        assertEquals(mapOf("Films" to listOf("tt1", "tt2", "own:0"), "Series" to listOf("tt3")), ids(extended(shown, now)))
    }

    @Test fun aSlowPlaceDoesNotHoldTheOthersBack() = runBlocking {
        val sources = listOf(
            SearchSource(SearchSource.Kind.CINEMETA) { listOf(film("tt1", "One")) },
            SearchSource(SearchSource.Kind.ADDON) { delay(300); listOf(film("own:2", "Two")) },
            SearchSource(SearchSource.Kind.ADDON) { error("down") },
        )
        var shown = 0
        var found: Found? = null
        var first: List<String> = emptyList()
        search(this, sources, patienceMs = 60, giveUpMs = 3_000) { shown++; found = it; first = it.rows.flatMap { r -> r.items }.map { m -> m.id } }
        assertEquals(listOf("tt1"), first)
        assertEquals(1, shown)
        assertEquals(listOf("tt1", "own:2"), found!!.rows.single().items.map { it.id })
    }

    @Test fun theMainPlacesAreShownWithoutWaitingLongForAnime() = runBlocking {
        val sources = listOf(
            SearchSource(SearchSource.Kind.CINEMETA) { listOf(film("tt1", "One")) },
            SearchSource(SearchSource.Kind.ANIME) { delay(1_500); listOf(show("kitsu:2", "Two")) },
        )
        val start = System.nanoTime()
        var shownAfter = 0L
        var found: Found? = null
        search(this, sources) { found = it; shownAfter = (System.nanoTime() - start) / 1_000_000 }
        assertTrue("shown after $shownAfter ms", shownAfter < 1_200)
        assertEquals(listOf("Films", "Anime and more"), found!!.rows.map { it.title })
    }

    @Test fun nothingFoundIsSaidBeforeTheSlowestAnswersAndTakenBackIfItFindsSomething() = runBlocking {
        val sources = listOf(
            SearchSource(SearchSource.Kind.CINEMETA) { emptyList() },
            SearchSource(SearchSource.Kind.ANIME) { delay(1_500); listOf(show("kitsu:2", "Two")) },
        )
        val shown = mutableListOf<Int>()
        search(this, sources, sayMs = 600) { shown += it.rows.size }
        assertEquals(listOf(0, 1), shown)
    }

    @Test fun seriesComeFirstWhenTheBestMatchIsOne() {
        val cinemeta = SearchSource.Kind.CINEMETA to listOf(film("tt1", "Frieren"), show("tt2", "Frieren: Beyond"))
        assertEquals(listOf("Films", "Series"), rows(cinemeta).map { it.title })
        assertEquals(listOf("Series", "Films"), rows(SearchSource.Kind.TMDB to listOf(show("tmdb:tv:2", "Frieren: Beyond")), cinemeta).map { it.title })
    }

    @Test fun nothingFoundAndNobodyAnsweringAreTwoThings() = runBlocking {
        var found: Found? = null
        search(this, listOf(SearchSource(SearchSource.Kind.CINEMETA) { emptyList() }, SearchSource(SearchSource.Kind.TMDB) { error("down") })) { found = it }
        assertFalse(found!!.failed)
        search(this, listOf(SearchSource(SearchSource.Kind.CINEMETA) { error("down") }, SearchSource(SearchSource.Kind.TMDB) { error("down") })) { found = it }
        assertTrue(found!!.failed)
    }

    @Test fun onlySearchableCatalogsOfTitlesAreAsked() {
        val addon = Stremio.addonOf(Parser.parseToJsonElement("""{"transportUrl":"https://a.example/manifest.json","manifest":{"id":"a","name":"A","resources":["catalog"],"types":["movie"],
            "catalogs":[{"type":"movie","id":"s","extra":[{"name":"search","isRequired":true}]},{"type":"series","id":"old","extraSupported":["search"]},
            {"type":"movie","id":"plain"},{"type":"tv","id":"live","extra":[{"name":"search"}]}]}}""").jsonObject)!!
        assertEquals(listOf(true, true, false, true), addon.catalogs.map { it.searchable })
        val asked = searchSources("the office", listOf(addon), tmdbKey = null, anime = true)
        assertEquals(mapOf(SearchSource.Kind.ADDON to 2, SearchSource.Kind.ANIME to 1, SearchSource.Kind.CINEMETA to 2), asked.groupingBy { it.kind }.eachCount())
        assertEquals("the%20office", urlPart(" the office "))
    }

    @Test fun kitsusAnswerIsReadAndAdultTitlesAreLeftOut() {
        val page = Parser.parseToJsonElement("""{"data":[{"id":"1","attributes":{"canonicalTitle":"Shingeki","titles":{"en":"Attack"},"subtype":"TV","startDate":"2013-04-07","averageRating":"84.6"}},
            {"id":"2","attributes":{"canonicalTitle":"A film","subtype":"movie"}},{"id":"3","attributes":{"canonicalTitle":"No","ageRating":"R18"}},{"id":"4"}]}""").jsonObject
        assertEquals(listOf("kitsu:1/series/Attack/2013/8.5", "kitsu:2/movie/A film/null/null"), kitsuTitles(page).map { "${it.id}/${it.type}/${it.name}/${it.releaseInfo}/${it.imdbRating}" })
    }
}
