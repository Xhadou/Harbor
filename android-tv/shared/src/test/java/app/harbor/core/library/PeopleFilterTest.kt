package app.harbor.core.library

import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** The Mac's `theBarCutsAListDownAndNumbersItAgain`. */
class PeopleFilterTest {
    private fun one(id: Int, name: String, more: String) =
        RankedPerson.from(Json.parseToJsonElement("""{"id":$id,"name":"$name","rank":$id,$more}"""), id, PeopleDepartment.acting)!!

    @Test fun theBarCutsAListDownAndNumbersItAgain() {
        val all = listOf(
            one(1, "Ann", """"country":"NO","genreScores":{"Drama":0.2}"""), one(2, "Bo", """"genres":["Comedy"]"""),
            one(3, "Annika", """"country":"NO","genreScores":{"Drama":0.9,"War":0}"""),
        )
        assertEquals(all, PeopleFilter()(all))
        assertEquals(listOf(1, 3), PeopleFilter(text = " ANN")(all).map { it.id })
        assertEquals(listOf(3, 1), PeopleFilter(genre = "Drama")(all).map { it.id })
        assertEquals(listOf(1, 2), PeopleFilter(genre = "Drama")(all).map { it.rank })
        assertEquals(listOf(2), PeopleFilter(genre = "Comedy")(all).map { it.id })
        assertTrue(PeopleFilter(genre = "War")(all).isEmpty())
        assertEquals(2, PeopleFilter(country = "NO")(all).size)
        assertEquals(
            listOf(PeopleBand.ten, PeopleBand.ten, PeopleBand.twentyFive, PeopleBand.fifty, PeopleBand.hundred, PeopleBand.rest),
            listOf(1, 10, 11, 50, 100, 101).map { PeopleBand.of(it) },
        )
    }
}
