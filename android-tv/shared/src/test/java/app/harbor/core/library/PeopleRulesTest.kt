package app.harbor.core.library

import app.harbor.tv.Meta
import org.junit.Assert.assertEquals
import org.junit.Test

class PeopleRulesTest {
    private fun credit(n: Int, score: Double, votes: Int, kind: String = "movie") =
        PersonCredit(BrowseTitle(Meta(id = "tmdb:$kind:$n", name = "T$n"), kind, n, votes = votes, score = score))

    @Test fun theVoteFloorLeavesOutThinlyVotedTitles() {
        assertEquals(listOf(2), listOf(credit(1, 9.9, 10), credit(2, 7.0, 5000)).best(12).map { it.title.number })
    }

    @Test fun sortingByRatingKeepsEveryCredit() {
        assertEquals(listOf(2, 1), listOf(credit(1, 9.9, 10), credit(2, 7.0, 5000)).sorted(FilmographySort.rating).map { it.title.number })
    }

    private fun title(key: String, vararg ids: Int) = TitlePeople(key, ids.mapIndexed { i, id -> TitlePeople.Member(id, "P$id", order = i) })

    @Test fun nobodyIsTheirOwnCollaboratorAndOneSharedTitleIsNotEnough() {
        val out = Collaborator.ranked(listOf(title("movie:1", 1, 2, 3), title("movie:2", 1, 2), title("movie:2", 1, 2, 3)), 1)
        assertEquals(listOf(2), out.map { it.id })
    }

    @Test fun aTitleStandsOnceWithAllTheyDidOnIt() {
        val film = credit(1, 7.4, 100).copy(character = "The keeper")
        val credits = Credits.of(listOf(film, credit(2, 0.0, 0), film.copy(character = null, job = "Director"), film))
        assertEquals(listOf("tmdb:movie:1", "tmdb:movie:2"), credits.items.map { it.id })
        assertEquals("The keeper, Director", credits.roles["tmdb:movie:1"])
        assertEquals("", credits.roles["tmdb:movie:2"])
    }

    @Test fun imdbsScoreStandsBeforeTmdbsAndThePart() {
        val page = PersonPage(id = 1, name = "P", cast = listOf(credit(1, 7.4, 5000).copy(character = "The keeper"), credit(2, 8.1, 5000), credit(3, 6.0, 5000)))
        val best = PersonState(page = page, scores = mapOf("tmdb:movie:1" to 8.0)).best
        assertEquals(listOf("IMDb 8.0 · The keeper", "TMDB 8.1"), listOf(1, 2).map { best.roles["tmdb:movie:$it"] })
    }
}
