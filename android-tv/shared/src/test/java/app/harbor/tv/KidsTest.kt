package app.harbor.tv

import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class KidsTest {
    private fun profile(id: String, kid: Boolean) = TvProfile(id, id, null, "#888888", isPrimary = !kid, kid = kid)
    private fun json(s: String) = Parser.parseToJsonElement(s).jsonObject

    @Test fun theParentPinHashIsTheMacs() {
        // profile-password.ts: hex SHA-256 of "harbor-profile-v1|<pin>".
        assertEquals("01518c38d87661a706edc3935059fcdef892261e32f8aec8cc7ac549b5d17284", pinHash("1234"))
    }

    @Test fun theVaultsParentPinIsReadAndARemovedOneIsNone() {
        assertEquals("abc", parentPinOf(json("""{"parentPin":{"t":5,"v":"abc"}}""")))
        assertNull(parentPinOf(json("""{"parentPin":{"t":9,"v":null}}""")))
        assertNull(parentPinOf(json("""{"signins":{}}""")))
        assertNull(parentPinOf(null))
    }

    @Test fun leavingAKidProfileWithAParentPinAsksForIt() {
        val kid = profile("nora", kid = true)
        val mum = profile("mum", kid = false)
        assertTrue(needsParentPin(from = kid, to = mum, hash = "abc"))
        assertFalse("staying", needsParentPin(from = kid, to = kid, hash = "abc"))
        assertFalse("no PIN set", needsParentPin(from = kid, to = mum, hash = null))
        assertFalse("a grown-up leaving", needsParentPin(from = mum, to = kid, hash = "abc"))
        assertFalse("nobody yet", needsParentPin(from = null, to = mum, hash = "abc"))
    }

    @Test fun theRosterCarriesTheDailyLimit() {
        val roster = parseRoster(json("""{"profiles":[{"syncId":"k","name":"Nora","kid":{"age":7,"curfewMinutes":60}},{"syncId":"m","name":"Mum","kid":null,"lockedTabs":{"anime":true,"movies":false}},{"syncId":"f","name":"Ria","kid":{"age":9,"curfewMinutes":null}}]}"""))
        assertEquals(listOf(true, false, true), roster.map { it.kid })
        assertEquals(listOf(60, null, null), roster.map { it.curfewMinutes })
        assertEquals(listOf(7, null, 9), roster.map { it.age })
        assertEquals(listOf(emptySet(), setOf("anime"), emptySet()), roster.map { it.lockedTabs })
        // The copy kept for offline launches keeps it too.
        assertEquals(roster, parseRoster(Parser.parseToJsonElement(encodeRoster(roster))))
    }

    @Test fun theDaysWatchingStartsOverEachDay() {
        val spent = CurfewRecord("2026-12-11", 3600, unlocked = true)
        assertEquals(spent, CurfewRecord.read(spent.write(), today = "2026-12-11"))
        assertEquals(CurfewRecord("2026-12-12", 0, false), CurfewRecord.read(spent.write(), today = "2026-12-12"))
        assertEquals(CurfewRecord("2026-12-12", 0, false), CurfewRecord.read(null, today = "2026-12-12"))
    }

    /** What a child reaches by setting the date back and forth: nothing. */
    @Test fun anotherDateGivesNoFreshHour() {
        var kept: String? = CurfewRecord("2026-12-30", 3600, false).write()
        fun watch(day: String, seconds: Int) { CurfewRecord.read(kept, day).let { kept = it.copy(seconds = it.seconds + seconds).write(kept) } }
        assertEquals(3600, CurfewRecord.read(kept, "2026-12-29").seconds)
        watch("2026-12-29", 60)
        assertEquals(3600, CurfewRecord.read(kept, "2026-12-30").seconds)
        assertEquals(3660, CurfewRecord.read(kept, "2026-12-29").seconds)
    }

    @Test fun anUnlockingEndsWhenTheDateChanges() {
        var kept: String? = CurfewRecord("2026-12-30", 3600, unlocked = true).write()
        assertTrue(CurfewRecord.read(kept, "2026-12-30").unlocked)
        val back = CurfewRecord.read(kept, "2026-12-29")
        assertFalse(back.unlocked)
        kept = back.copy(seconds = back.seconds + 1).write(kept)
        assertFalse(CurfewRecord.read(kept, "2026-12-30").unlocked)
    }

    /** As the released app stored it: one day, three parts. */
    @Test fun anOldRecordIsRead() {
        assertEquals(CurfewRecord("2026-12-30", 1200, true), CurfewRecord.read("2026-12-30|1200|true", "2026-12-30"))
        assertEquals(CurfewRecord("2026-12-31", 0, false), CurfewRecord.read("2026-12-30|1200|true", "2026-12-31"))
        assertEquals("2026-12-30|1200|false|0,2026-12-31|5|false|0", CurfewRecord("2026-12-31", 5, false).write("2026-12-30|1200|true"))
    }

    /** Ten by number: a clock set years ahead drops none of the days before it. */
    @Test fun theLastTenDaysCountedAreKept() {
        var kept: String? = null
        for (day in 1..12) kept = CurfewRecord("2026-12-$day", day, false).write(kept)
        assertEquals((3..12).map { "2026-12-$it" }, kept!!.split(',').map { it.substringBefore('|') })
        kept = CurfewRecord("2036-1-1", 60, true).write(kept)
        // Back again: the later day's time is today's, its unlocking isn't.
        val back = CurfewRecord.read(kept, "2026-12-12")
        assertEquals(CurfewRecord("2026-12-12", 72, false), back)
        kept = back.write(kept)
        assertEquals(72, CurfewRecord.read(kept, "2026-12-12").seconds)
        assertEquals(0, CurfewRecord.read(kept, "2026-12-13").seconds)
        // That day goes on from its own, and a grown-up is asked again.
        val later = CurfewRecord.read(kept, "2036-1-1")
        assertEquals(60, later.seconds)
        assertFalse(later.unlocked)
        // A day nothing was watched on takes no place.
        assertEquals(kept, CurfewRecord("2026-12-13", 0, false).write(kept))
    }

    @Test fun theLimitLocksUnlessAGrownUpUnlocked() {
        val day = "2026-12-11"
        assertFalse(curfewReached(30, CurfewRecord(day, 1799, false)))
        assertTrue(curfewReached(30, CurfewRecord(day, 1800, false)))
        assertFalse(curfewReached(30, CurfewRecord(day, 5000, true)))
        assertFalse(curfewReached(null, CurfewRecord(day, 99999, false)))
    }

    @Test fun withoutTmdbOnlyFamilyAndFunnyCartoonsShow() {
        fun m(id: String, vararg genres: String, year: String = "2020") = Meta(id = id, name = id, genres = genres.toList(), releaseInfo = year)
        val kept = kidCinemeta(
            listOf(
                m("family", "Family", "Comedy"),
                m("cartoon", "Animation", "Comedy"),
                m("anime-action", "Animation", "Action", "Family"),
                m("drama-cartoon", "Animation", "Drama"),
                m("comedy", "Comedy"),
                m("later", "Family", year = "2031"),
            ),
            yearNow = 2026,
        )
        assertEquals(listOf("family", "cartoon"), kept.map { it.id })
    }

    @Test fun adultAndUnreleasedTitlesAreLeftOut() {
        val today = "2026-12-11"
        assertTrue(kidSafeTmdb(json("""{"release_date":"2020-01-01","adult":false}"""), today))
        assertTrue(kidSafeTmdb(json("""{"first_air_date":"2026-12-11"}"""), today))
        assertFalse(kidSafeTmdb(json("""{"release_date":"2020-01-01","adult":true}"""), today))
        assertFalse(kidSafeTmdb(json("""{"release_date":"2027-03-01"}"""), today))
    }

    @Test fun theRowsAreTheMacsKidsRowsHeldToPg() {
        assertEquals(
            listOf("Trending for Kids", "Animated Movies", "G and PG Picks", "Kids TV", "Family TV Nights", "Adventures", "Sing-Along and Musicals"),
            kidRows(7).map { it.title },
        )
        kidRows(7).forEach { r ->
            assertTrue(r.title, "include_adult=false" in r.query && "without_genres=" in r.query && "27" in r.query)
            if (r.kind == "movie") assertTrue(r.title, "certification_country=US" in r.query && "certification.lte=PG" in r.query)
        }
    }

    @Test fun theYoungestGetOnlyWhatIsRatedForEveryone() {
        assertEquals(
            listOf("Trending for Kids", "Animated Movies", "Family Movies", "Kids TV", "Adventures", "Sing-Along and Musicals"),
            kidRows(5).map { it.title },
        )
        (kidRows(5).filter { it.kind == "movie" }.map { it.query } + kidHeroLists(5)).forEach { assertTrue(it, "certification.lte=G&" in it) }
        (kidRows(9).filter { it.kind == "movie" }.map { it.query } + kidHeroLists(null)).forEach { assertTrue(it, "certification.lte=PG&" in it) }
    }

    @Test fun belowTenAnAnimatedFilmIsAFamilyFilmToo() {
        fun animated(age: Int?) = kidRows(age).first { it.title == "Animated Movies" }.query
        assertTrue("with_genres=16,10751&" in animated(9))
        assertTrue("with_genres=16&" in animated(10))
        assertTrue("with_genres=16&" in animated(null))
        assertTrue(kidHeroLists(9).any { "with_genres=16,10751&" in it } && kidHeroLists(9).none { "with_genres=16&" in it })
    }

    @Test fun aTitleShowsOnceAndThinRowsAreDropped() {
        fun row(t: String, vararg ids: String) = Row(t, ids.map { Meta(id = it, name = it) })
        val rows = kidShelves(listOf(row("a", "1", "2", "3", "4", "5"), row("b", "5", "6", "7", "8"), row("c", "1", "9", "10", "11", "12")), shown = setOf("1"))
        assertEquals(listOf("a" to listOf("2", "3", "4", "5"), "c" to listOf("9", "10", "11", "12")), rows.map { r -> r.title to r.items.map { it.id } })
    }
}
