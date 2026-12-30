package app.harbor.tv

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

internal fun doc(json: String): JsonObject = Parser.parseToJsonElement(json).jsonObject

/** A new profile in one change, and the primary role handed on (primary-handover.ts); the Mac's PrimaryTests. */
class PrimaryTest {
    private val roster = doc("""{"more":2,"profiles":[{"syncId":"a","name":"Ann","color":"#7dd3fc","isPrimary":true,"secret":1}]}""")
    private fun of(name: String, kid: Boolean = false) = ProfileDraft("#60a5fa", name, kid = if (kid) ProfileDraft.Kid() else null)

    @Test fun aProfileIsMadeWholeInOneChange() {
        var d = ProfileDraft("#a78bfa", "  Bo  ", "/avatars/harbor_cat_01.webp", lockedTabs = setOf("movies"), shares = false, settingsLinked = false)
        val made = addProfile(roster, "b", d, 5)!!
        val b = parseRoster(made).first { it.syncId == "b" }
        assertEquals("Bo", b.name)
        assertEquals(d.avatar, b.avatar)
        assertEquals(d.colour, b.color)
        assertFalse(b.isPrimary)
        assertEquals(setOf("movies"), b.lockedTabs.toSet())
        assertNull(b.shareWith)
        assertFalse(b.settingsLinked)
        assertEquals("1", made["profiles"]!!.jsonArray[0].jsonObject["secret"]!!.jsonPrimitive.content)
        assertEquals("2", made["more"]!!.jsonPrimitive.content)

        // A child: its age and limit, and no locks or login of its own.
        d = d.copy(kid = ProfileDraft.Kid(9, 60))
        val kid = parseRoster(addProfile(roster, "c", d, 5)!!).last()
        assertTrue(kid.kid && kid.settingsLinked && kid.lockedTabs.isEmpty())
        assertEquals(9, kid.age)
        assertEquals(60, kid.curfewMinutes)
        assertEquals("a", kid.shareWith)
        assertFalse(d.copy(name = " ").ready)
        assertNull(addProfile(roster, "d", d.copy(name = " "), 5))
    }

    @Test fun theRoleGoesToOneOtherGrownUp() {
        var v = addProfile(roster, "b", of("Bo"), 5)!!
        v = addProfile(v, "c", of("Cy", kid = true), 5)!!
        assertNull(setPrimary(v, "a", 6))
        assertNull(setPrimary(v, "c", 6))
        assertNull(setPrimary(v, "nobody", 6))
        val next = setPrimary(v, "b", 6)!!
        val list = parseRoster(next)
        assertEquals(listOf("b"), list.filter { it.isPrimary }.map { it.syncId })
        // Whose Stremio login it is stays as it was.
        assertEquals("a", list.first { it.syncId == "b" }.shareWith)
        assertEquals("a", loginHolder(list, "a"))
        assertEquals(listOf("6", "6", "5"), next["profiles"]!!.jsonArray.map { it.jsonObject["updatedAt"]!!.jsonPrimitive.contentOrNull })
    }

    @Test fun keysAreTheHouseholdsUnlessItHadItsOwn() {
        val theirs = mapOf("tmdbKey" to "old", "rpdbKey" to "same", "rdKey" to "debrid")
        val own = mapOf("tmdbKey" to "mine", "rpdbKey" to "same", "rdKey" to "unused")
        val h = KeyHandover(listOf("tmdbKey", "rpdbKey", "rdKey", "omdbKey"), { it == "rdKey" }, theirs::get, own::get)
        // Its own stays; the one it took from the primary becomes its own in place of the one lying unused.
        assertEquals(mapOf("rdKey" to "debrid"), h.write)
        assertEquals(setOf("tmdbKey"), h.differ)
    }

    @Test fun theLinkAndTheLocksGoIntoTheRoster() {
        val d = doc("""{"profiles":[{"syncId":"a","name":"A","extra":1},{"syncId":"b","name":"B","settingsLinked":false}],"more":2}""")
        assertEquals(listOf(true, false), parseRoster(d).map { it.settingsLinked })
        val alone = setSettingsLinked(d, "a", false, 5)!!
        assertEquals("false", alone["profiles"]!!.jsonArray[0].jsonObject["settingsLinked"]!!.jsonPrimitive.content)
        assertEquals("1", alone["profiles"]!!.jsonArray[0].jsonObject["extra"]!!.jsonPrimitive.content)
        assertEquals("2", alone["more"]!!.jsonPrimitive.content)
        val tabs = setLockedTabs(d, "a", setOf("movies"), 5)!!["profiles"]!!.jsonArray[0].jsonObject["lockedTabs"]!!.jsonObject
        assertEquals(lockableTabs.size, tabs.size)
        assertEquals("true", tabs["movies"]!!.jsonPrimitive.content)
        assertEquals("false", tabs["shows"]!!.jsonPrimitive.content)
        val open = setLockedTabs(d, "a", emptySet(), 6)!!
        assertEquals("null", open["profiles"]!!.jsonArray[0].jsonObject["lockedTabs"].toString())
    }

    @Test fun signInsMoveWithTheRoleAndAreNeverCopied() {
        val prefs = FakePrefs()
        var main = "sam"
        val t = Trackers(prefs, "test", { main })
        val far = 2_000_000_000_000
        t.save("sam", Tracker.Trakt, TrackerSession("acc", "ref", far, "sam"))
        t.save("sam", Tracker.Simkl, TrackerSession("s1", "r1", far, "sam"))
        t.setSource("nora", Tracker.Simkl.key, "own")
        t.save("nora", Tracker.Simkl, TrackerSession("s2", "r2", far, "nora"))
        main = "nora"
        t.handOver("sam", "nora", emptySet())
        // Trakt was the household's: hers now, and Sam goes on with it through her.
        assertNull(t.entries("sam")[Tracker.Trakt.key]?.v)
        assertEquals("sam", t.session("nora", Tracker.Trakt)?.username)
        assertEquals("sam", t.session("sam", Tracker.Trakt)?.username)
        // Simkl each had of their own, and each keeps it.
        assertEquals("nora", t.session("nora", Tracker.Simkl)?.username)
        assertEquals("sam", t.session("sam", Tracker.Simkl)?.username)
        assertEquals("primary", t.source("sam", "tmdbKey"))
    }

    @Test fun aFreshProfileStartsOnItsOwnUnlessItSaidOtherwise() {
        val t = Trackers(FakePrefs(), "test", { "main" })
        t.startFresh("new", kid = false)
        t.startFresh("child", kid = true)
        assertEquals("own", t.source("new", "tmdbKey"))
        assertEquals("own", t.source("new", Tracker.Trakt.key))
        assertEquals("primary", t.source("child", "tmdbKey"))
        assertEquals("own", t.source("child", Tracker.Trakt.key))
        // The oldest possible choice: one made on another device wins.
        t.merge("new", emptyMap(), mapOf("tmdbKey" to SigninEntry(3, "primary")))
        assertEquals("primary", t.source("new", "tmdbKey"))
    }
}

/** What one profile's data brings to another, sealed as the Mac seals it. */
class ProfileCopyTest {
    private val service = FakeService()
    private val vault = openVault(service)

    @Test fun anImportAddsAndNeverTakesAway() = runBlocking {
        assertTrue(vault.recordWatched("sam", "tt1", null, null))
        assertTrue(vault.recordWatched("sam", "tt2", 1, 2))
        assertTrue(vault.recordWatched("nora", "tt3", null, null))
        assertTrue(vault.copy("sam", "nora", setOf(ProfileCopy.Part.Watched)))
        val marks = vault.watchedMarks("nora")
        assertEquals(setOf("tt1", "tt3"), marks.movies)
        assertEquals(vault.watchedMarks("sam").episodes, marks.episodes)
        assertTrue(marks.episodes.isNotEmpty())
        assertEquals(setOf("tt1"), vault.watchedMarks("sam").movies)
        assertTrue(vault.copy("sam", "nora", setOf(ProfileCopy.Part.Watchlist)))
    }

    @Test fun whatIsTickedThereIsNoLongerUntickedHere() = runBlocking {
        assertTrue(vault.recordUnwatched("nora", "tt2", 1, 2))
        assertTrue(vault.recordUnwatched("sam", "tt2", 1, 1))
        assertTrue(vault.recordWatched("nora", "tt2", 1, 1))
        assertTrue(vault.recordWatched("sam", "tt2", 1, 2))
        assertTrue(vault.copy("sam", "nora", setOf(ProfileCopy.Part.Watched)))
        val marks = vault.watchedMarks("nora")
        assertEquals("its own tick stays, the other comes", 2, marks.episodes.size)
        assertTrue(marks.unwatched.isEmpty())
    }

    /** A profile with a Stremio login has its marks and places there, not in its vault. */
    @Test fun whatStremioKeepsIsCopiedToo() = runBlocking {
        val day = "2026-12-01T10:00:00.000Z"
        val videos = (1..3).map { Video(id = "tt2:1:$it", season = 1, episode = it, released = "2020-01-0${it}T00:00:00.000Z") }
        val library = listOf(
            LibItem(_id = "tt1", name = "Film", type = "movie", removed = true, state = LibState(flaggedWatched = 1, lastWatched = day)),
            LibItem(_id = "tt2", name = "Show", type = "series", state = LibState(timeOffset = 600_000, duration = 3_000_000, video_id = "tt2:1:3", watched = WatchedBits.encode(setOf("1:1", "1:2"), videos), lastWatched = day)),
            LibItem(_id = "tt3", name = "Never", type = "movie", _mtime = day, state = LibState()),
            LibItem(_id = "tt4", name = "No list", type = "series", state = LibState(watched = "tt4:1:1:1:eJxjAAAAAQAB", lastWatched = day)),
        )
        assertEquals(listOf("tt2", "tt4"), ProfileCopy.ticked(library).map { it._id })
        val both = setOf(ProfileCopy.Part.Watched, ProfileCopy.Part.Places)
        assertTrue(vault.copy("sam", "nora", both, ProfileCopy.history(library, both, mapOf("tt2" to videos)) { null }))
        val marks = vault.watchedMarks("nora")
        assertEquals(setOf("tt1"), marks.movies)
        assertEquals(setOf("tt2|1|1", "tt2|1|2"), marks.episodes)
        val left = vault.privateContinue("nora") { null }.single()
        assertEquals("tt2", left._id)
        assertEquals(600_000L, left.state?.timeOffset)
        assertTrue(vault.watchedMarks("sam").movies.isEmpty())
        assertTrue(ProfileCopy.history(library, setOf(ProfileCopy.Part.Settings), emptyMap()) { null }.isEmpty())
    }

    @Test fun theArrangedSectionsGoOverWhole() = runBlocking {
        service.docs["sam:home"] = 1L to doc("""{"rows":[1,2],"new":true}""")
        service.docs["nora:home"] = 4L to doc("""{"rows":[3]}""")
        service.docs["nora:nav"] = 1L to doc("""{"tabs":["x"]}""")
        assertTrue(vault.copy("sam", "nora", setOf(ProfileCopy.Part.Settings)))
        assertEquals(service.docs["sam:home"]!!.second, service.docs["nora:home"]!!.second)
        assertEquals(5L, service.docs["nora:home"]!!.first)
        assertEquals("one it doesn't have takes nothing away", 1L, service.docs["nora:nav"]!!.first)
    }

    @Test fun addonsAreMergedOrReplaced() {
        fun addon(url: String, name: String) = doc("""{"transportUrl":"$url","manifest":{"id":"$name","name":"$name"}}""")
        val cinemeta = addon("https://v3-cinemeta.strem.io/manifest.json", "Cinemeta")
        val a = addon("https://a.example/manifest.json", "A")
        val b = addon("https://b.example/manifest.json", "B")
        assertEquals(setOf("https://v3-cinemeta.strem.io/manifest.json"), ProfileCopy.usual(listOf(a, cinemeta)))
        val picked = setOf("https://a.example/manifest.json", "https://v3-cinemeta.strem.io/manifest.json")
        assertEquals(listOf(b, cinemeta, a), ProfileCopy.addons(listOf(cinemeta, a), picked, listOf(b), ProfileCopy.How.Merge))
        // Nothing in common: there is nothing to replace.
        assertEquals(listOf(b, cinemeta, a), ProfileCopy.addons(listOf(cinemeta, a), picked, listOf(b), ProfileCopy.How.Replace))
        assertEquals(1, ProfileCopy.overlap(picked, listOf(b, a)))
        assertEquals(listOf(cinemeta, a), ProfileCopy.addons(listOf(cinemeta, a), picked, listOf(b, a), ProfileCopy.How.Replace))
        assertEquals(listOf(b, a, cinemeta), ProfileCopy.addons(listOf(cinemeta, a), picked, listOf(b, a), ProfileCopy.How.Merge))
    }
}

/** A vault that is open, on [service]. */
internal fun openVault(service: SyncDocs, prefs: FakePrefs = FakePrefs(), api: String = "http://127.0.0.1:9"): Vault {
    prefs.map["harborUserId"] = "acct"
    prefs.map["vaultKey.acct"] = VaultCrypto.toBase64(ByteArray(32) { it.toByte() })
    return Vault(prefs, HarborAccount(prefs, api), service)
}
