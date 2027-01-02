package app.harbor.core.titles

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Test

class TitleFactsTest {
    private fun facts(raw: String, kind: String) = TitleFacts.from(Json.parseToJsonElement(raw) as JsonObject, kind, "US")

    @Test fun theCrewComeWithTheirPhotos() {
        val f = facts(
            """{"created_by":[{"id":9,"name":"Max","profile_path":"/max.jpg"}],"credits":{"crew":[
                {"id":1,"name":"Ann","job":"Director","profile_path":"/ann.jpg"},{"id":2,"name":"Bo","job":"Editor","profile_path":null}]}}""", "tv",
        )
        assertEquals(
            listOf(listOf(tmdbImage("/ann.jpg", "w185")), listOf(tmdbImage("/max.jpg", "w185")), listOf(null)),
            f.credits.map { c -> c.people.map { it.photo } },
        )
    }
}
