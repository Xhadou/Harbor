package app.harbor.phone

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import app.harbor.phone.base.LostRecovery
import app.harbor.phone.base.RecoveryKeys
import app.harbor.phone.look.Ask
import app.harbor.phone.look.Says
import app.harbor.phone.pages.settings.Avatars
import app.harbor.phone.pages.settings.Turned
import app.harbor.phone.pages.settings.Turns
import app.harbor.phone.pages.settings.approve
import app.harbor.phone.pages.settings.askToCrown
import app.harbor.phone.pages.settings.askToDelete
import app.harbor.phone.pages.settings.askToEnd
import app.harbor.phone.pages.settings.askToLeaveStremio
import app.harbor.phone.pages.settings.askToRemove
import app.harbor.phone.pages.settings.askToShare
import app.harbor.phone.pages.settings.askToSignOut
import app.harbor.phone.pages.settings.deletion
import app.harbor.phone.pages.settings.following
import app.harbor.phone.pages.settings.maskedAddress
import app.harbor.phone.pages.settings.recoloured
import app.harbor.phone.pages.settings.small
import app.harbor.phone.pages.settings.stillThere
import app.harbor.phone.pages.start.Holders
import app.harbor.phone.pages.start.ProfileForm
import app.harbor.phone.pages.start.SECRET
import app.harbor.phone.pages.start.SECRET_MS
import app.harbor.phone.pages.start.secretIsOver
import app.harbor.tv.PROFILE_COLOURS
import app.harbor.tv.ProfileActions
import app.harbor.tv.Tracker
import app.harbor.tv.TvProfile
import java.io.File
import java.io.IOException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.yield
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class AccountTest {
    @After fun quiet() = Says.close()

    @Test fun `what can't be taken back asks first, and does nothing when it is put away`() {
        var done = 0
        val deeds = mapOf<String, () -> Unit>(
            "delete" to { askToDelete("Ann") { done++ } }, "sign out" to { askToSignOut { done++ } }, "end one" to { askToEnd("Pixel") { done++ } },
            "end others" to { askToEnd(null) { done++ } }, "stremio" to { askToLeaveStremio { done++ } }, "addon" to { askToRemove("Cinemeta") { done++; true } },
            "crown" to { askToCrown { done++ } }, "share" to { askToShare("Ann") { done++ } },
        )
        for ((name, ask) in deeds) {
            done = 0; ask()
            val q = Says.question
            assertNotNull(name, q)
            assertEquals(name, name != "crown" && name != "share", q!!.danger)
            assertNotNull(name, q.action)
            Says.close()
            assertEquals(name, 0, done)
            ask(); runBlocking { Says.question!!.go() }
            assertEquals(name, 1, done)
            Says.close()
        }
    }

    @Test fun `the account goes only with its password, and stays with a wrong one`() = runBlocking {
        val sent = mutableListOf<String>()
        val ask = deletion("ann") { sent += it; if (it == "right") null else "Wrong password." }
        assertTrue(ask.danger && ask.secret)
        assertFalse(ask.ready); assertFalse(ask.send())
        assertTrue(sent.isEmpty())
        ask.type("wrong")
        assertFalse(ask.send())
        assertEquals("Wrong password.", ask.wrong)
        assertFalse(ask.busy)
        ask.type("right")
        assertNull(ask.wrong)
        assertTrue(ask.send())
        assertEquals(listOf("wrong", "right"), sent)
        // Nothing of it is left behind.
        assertEquals("", ask.typed)
    }

    @Test fun `what is typed is sent once`() = runBlocking {
        lateinit var ask: Ask
        var times = 0
        ask = Ask("t", null, "h", "name") { times++; assertFalse(ask.send()); null }
        assertTrue(ask.send())
        assertEquals(1, times)
    }

    @Test fun `a switch stands as it was turned until its change is through, and goes back where it wasn't`() = runBlocking {
        val turned = Turned()
        turned.turn("a", true) { assertEquals(true, turned["a"]); true }
        assertNull(turned["a"])
        assertNull(Says.now)
        for (fails in listOf<suspend () -> Boolean>({ false }, { throw IOException() })) {
            turned.turn("a", true, fails)
            assertNull(turned["a"])
            assertNotNull(Says.now)
            Says.close()
        }
    }

    @Test fun `one switch that couldn't be saved leaves the others as they were turned`() = runBlocking {
        val turned = Turned()
        val first = CompletableDeferred<Boolean>()
        val a = launch(start = CoroutineStart.UNDISPATCHED) { turned.turn("a", true) { first.await() } }
        val other = CompletableDeferred<Boolean>()
        val b = launch(start = CoroutineStart.UNDISPATCHED) { turned.turn("b", true) { other.await() } }
        first.complete(false); a.join()
        assertNull(turned["a"])
        assertEquals(true, turned["b"])
        // Turned back before the first was through: the last word stands.
        val back = CompletableDeferred<Boolean>()
        val c = launch(start = CoroutineStart.UNDISPATCHED) { turned.turn("b", false) { back.await() } }
        other.complete(true); b.join()
        assertEquals(false, turned["b"])
        back.complete(true); c.join()
        assertNull(turned["b"])
    }

    @Test fun `a second change waits for the first, and none is dropped`() = runBlocking {
        val turns = Turns()
        var working by mutableStateOf(true)
        val order = mutableListOf<String>()
        val gate = CompletableDeferred<Unit>()
        val first = launch(start = CoroutineStart.UNDISPATCHED) { turns.take({ working }) { order += "a"; gate.await(); order += "a done" } }
        val second = launch(start = CoroutineStart.UNDISPATCHED) { turns.take({ working }) { order += "b" } }
        // The model is still at something that was begun elsewhere.
        yield()
        assertEquals(emptyList<String>(), order)
        working = false
        Snapshot.sendApplyNotifications()
        withTimeout(5_000) { while (order.isEmpty()) yield() }
        yield()
        assertEquals(listOf("a"), order)
        gate.complete(Unit); first.join(); second.join()
        assertEquals(listOf("a", "a done", "b"), order)
    }

    @Test fun `a change that fails doesn't hold up the next`() = runBlocking {
        val turns = Turns()
        assertThrows(IOException::class.java) { runBlocking { turns.take<Unit>({ false }) { throw IOException() } } }
        assertEquals(1, withTimeout(5_000) { turns.take({ false }) { 1 } })
    }

    @Test fun `an account that is still there is never said to be deleted`() {
        assertNull(stillThere(signedIn = false, note = null))
        assertNotNull(stillThere(signedIn = true, note = null))
        assertNotNull(stillThere(signedIn = true, note = "why"))
    }

    @Test fun `an addon that couldn't be removed isn't said to be`() = runBlocking {
        askToRemove("Cinemeta") { false }
        Says.question!!.go()
        assertEquals("exclamationmark.triangle", Says.now!!.symbol)
    }

    @Test fun `a device's code is looked for a few times`() = runBlocking {
        var looks = 0; var pauses = 0
        assertNull(approve("ABCD", { pauses++ }) { if (++looks < 3) null else "Pixel" })
        assertEquals(3, looks); assertEquals(2, pauses)
        looks = 0
        assertNotNull(approve("ABCD", {}) { looks++; null })
        assertEquals(4, looks)
        assertNotNull(approve("ABCD", {}) { throw IOException() })
    }

    @Test fun `an account without a recovery key says so until the next one is saved`() {
        val notes = MemoryNotes(); var who: String? = "Ann"
        val gap = LostRecovery(notes, { who }) { null }
        assertFalse(gap.lost)
        gap.happened()
        assertTrue(gap.told)
        // Put off, it isn't forgotten, and a start doesn't make it so.
        gap.later()
        assertTrue(gap.lost); assertFalse(gap.told)
        assertTrue(LostRecovery(notes, { "ann" }) { null }.lost)
        // It is about that account alone.
        who = "ben"
        assertFalse(gap.lost)
        who = "ann"
        // The next one is before them: it counts once it is saved, and the app may end before that.
        gap.shows()
        assertTrue(LostRecovery(notes, { "ann" }) { null }.lost)
        gap.settled()
        assertFalse(gap.lost)
        assertFalse(LostRecovery(notes, { "ann" }) { null }.lost)
    }

    @Test fun `a recovery key is shown though the page that asked for it is gone`() = runBlocking {
        val app = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
        val notes = MemoryNotes(); var seal: String? = "old"
        val gap = LostRecovery(notes, { "ann" }) { seal }
        val keys = RecoveryKeys(app, gap)
        val answer = CompletableDeferred<Unit>(); var made = 0
        val work: suspend ((String) -> Unit) -> String? = { sends -> made++; sends("new"); answer.await(); seal = "new"; "KEY" }
        val page = launch(Dispatchers.Unconfined) { keys.make("none", work) }
        // Written down before the service has it: the app may end here.
        assertTrue(LostRecovery(notes, { "ann" }) { "new" }.unsaved)
        assertFalse("the old one still counts", gap.unsaved)
        page.cancelAndJoin()
        // Asked for again on the page opened anew, it is the same one.
        val again = launch(Dispatchers.Unconfined) { keys.make("none", work) }
        answer.complete(Unit)
        again.join()
        assertEquals("KEY", keys.fresh); assertEquals(1, made)
        assertTrue(gap.unsaved)
        assertFalse(notes.held.values.any { "KEY" in it.toString() })
        // One made on another device since is the good one, and nothing here talks anybody into replacing it.
        assertFalse(LostRecovery(notes, { "ann" }) { "theirs" }.unsaved)
        keys.saved()
        assertNull(keys.fresh); assertFalse(gap.unsaved)
        assertFalse(LostRecovery(notes, { "ann" }) { "new" }.unsaved)
        app.cancel()
    }

    @Test fun `a recovery key that couldn't be made is said, and never shown to another account`() = runBlocking {
        val app = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
        var who = "ann"
        val keys = RecoveryKeys(app, LostRecovery(MemoryNotes(), { who }) { "old" })
        keys.make("none") { null }
        assertEquals("none", Says.now!!.words)
        Says.close()
        keys.make(null) { throw IOException() }
        assertNotNull(Says.now)
        keys.make(null) { who = "ben"; "KEY" }
        assertNull(keys.fresh)
        app.cancel()
    }

    @Test fun `a copied key is taken back once its time is over, and nothing else is`() {
        assertFalse(secretIsOver(SECRET, 1_000, 1_000 + SECRET_MS - 1))
        assertTrue(secretIsOver(SECRET, 1_000, 1_000 + SECRET_MS))
        // Back in front hours later, or with the clock set back.
        assertTrue(secretIsOver(SECRET, 1_000, 90_000_000)); assertTrue(secretIsOver(SECRET, 90_000_000, 1_000))
        assertFalse(secretIsOver("a note", 1_000, 90_000_000)); assertFalse(secretIsOver(null, 1_000, 90_000_000))
    }

    @Test fun `a page stays hidden while the one before it fades out`() {
        val hiding = Holders<String>()
        assertTrue(hiding.take("window")); assertFalse(hiding.take("window"))
        assertFalse(hiding.drop("window")); assertTrue(hiding.drop("window"))
        assertFalse(hiding.drop("window")); assertTrue(hiding.take("window"))
    }

    @Test fun `one tracker lends its picture at a time`() {
        val on = mutableMapOf<String, Boolean>()
        fun turn(t: Tracker?) = following(t) { on[it] == true }.also { all -> all.forEach { (k, v) -> on[k] = v.content.toBoolean() } }
        assertEquals(setOf("useTraktAvatar"), turn(Tracker.Trakt).keys)
        assertEquals(setOf("useTraktAvatar", "useAnilistAvatar"), turn(Tracker.AniList).keys)
        assertEquals(listOf("useAnilistAvatar"), on.filterValues { it }.keys.toList())
        assertTrue("nothing is written over what is so", turn(Tracker.AniList).isEmpty())
        // Another picture is chosen: it follows none.
        turn(null)
        assertTrue(on.values.none { it })
    }

    @Test fun `an address is shown so its owner knows it`() {
        assertEquals("a•••••@example.org", maskedAddress("ann.other@example.org"))
        assertEquals("•••", maskedAddress("facebook-login"))
        assertEquals("•••", maskedAddress("@example.org"))
    }

    // -------------------------------------------------------- profiles

    @Test fun `another colour leaves the picture and what this app doesn't know`() {
        val value = Json.parseToJsonElement(
            """{"v":1,"new":{"x":1},"profiles":[{"syncId":"a","name":"Ann","color":"#111111","avatar":"https://example.org/a.png","odd":[1]},{"syncId":"b","name":"Ben","color":"#222222","avatar":null}]}""",
        ).jsonObject
        val next = recoloured(value, TvProfile("a", "Ann", null, "#111111", true), "#333333", 5)!!
        val (ann, ben) = next["profiles"]!!.jsonArray.map { it.jsonObject }
        assertEquals("\"#333333\"", ann["color"].toString())
        assertEquals("\"https://example.org/a.png\"", ann["avatar"].toString())
        assertEquals("[1]", ann["odd"].toString())
        assertEquals("\"#222222\"", ben["color"].toString())
        assertEquals("{\"x\":1}", next["new"].toString())
    }

    @Test fun `the form for a child is a child's`() {
        val first = PROFILE_COLOURS[0].first; val second = PROFILE_COLOURS[1].first
        val form = ProfileForm(listOf(first.lowercase()))
        assertEquals(second, form.draft.colour)
        assertFalse(form.ready)
        form.wear(ProfileActions.Picture.Bundled(Avatars.groups[0].items[0].first))
        form.pin = "1234"
        form.turnKid(true)
        assertNotNull(form.draft.kid)
        assertEquals(Avatars.kids.first(), form.draft.avatar)
        assertNull(form.pin)
        form.pin = "4321"; form.opens = false
        form.turnKid(true)
        assertEquals("4321", form.pin)
        form.turnKid(false)
        assertNull(form.draft.kid); assertNull(form.draft.avatar); assertNull(form.pin); assertTrue(form.opens)
        form.draft = form.draft.copy(name = "Kim")
        assertTrue(form.ready)
        form.busy = true
        assertFalse(form.ready)
    }

    @Test fun `every picture that is offered comes with the app`() {
        val assets = File("../shared/src/main/assets")
        val all = Avatars.groups.flatMap { it.items }.map { it.first } + Avatars.kids
        assertTrue(all.size > 50)
        for (a in all) assertTrue(a, File(assets, a).isFile)
        assertEquals(all.size, all.toSet().size)
    }

    @Test fun `a picture is read only as large as it is shown`() {
        assertEquals(427 to 320, small(8000, 6000, 320))
        assertEquals(320 to 569, small(1080, 1920, 320))
        assertEquals(320 to 320, small(40, 40, 320))
        // A strip would be read as large as it is long.
        assertThrows(IllegalArgumentException::class.java) { small(10_000, 100, 320) }
    }
}
