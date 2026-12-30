package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class DirectoryCopiesTest {
    @Test fun pagesGoAndTheStarsOfEarlierDaysStay() {
        val store = FakePrefs()
        store.map["/api/addons?page=1"] = """{"at":1,"body":{"addons":[]}}"""
        store.map["/api/categories"] = "{}"
        store.map["stars"] = """[{"at":1}]"""
        val size = DirectoryCopies.size(store)
        // As the file has it: `    <string name="KEY">{&quot;at&quot;:1,…}</string>`.
        assertEquals(31L * 2 + 18 + 15 + 29 + 6 * 5 + 2, size)
        assertTrue(DirectoryCopies.clear(store))
        assertEquals(setOf("stars"), store.map.keys)
        assertEquals(0L, DirectoryCopies.size(store))
    }
}
