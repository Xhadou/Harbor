package app.harbor.tv

import kotlinx.coroutines.async
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private fun addon(url: String, name: String, id: String = name) =
    doc("""{"transportUrl":"$url","manifest":{"id":"$id","name":"$name","resources":["stream"]},"flags":{"later":1}}""")

private class FakeShelf(override val id: String, var list: List<JsonObject>, override val stremio: Boolean = false) : AddonShelf {
    var away = false
    var refuses = false
    /** Held, so that a write waits for it. */
    var gate: kotlinx.coroutines.CompletableDeferred<Unit>? = null
    var writes = 0
    override suspend fun read(): List<JsonObject> { if (away) throw java.io.IOException("away"); return list }
    override suspend fun write(before: List<JsonObject>, next: List<JsonObject>) {
        gate?.await()
        if (away || refuses) throw java.io.IOException("refused")
        writes++
        list = next
    }
}

private class FakeWatchlist(vararg ids: String) : Watchlist {
    val ids = ids.toMutableList()
    override suspend fun saved() = ids.map { SavedTitle(Meta(id = it, type = "movie", name = it), listOf(it)) }
    override suspend fun set(m: Meta, on: Boolean) { if (on) ids += m.id else ids -= m.id }
    override suspend fun add(all: List<Meta>) { all.forEach { if (it.id !in ids) set(it, true) } }
}

/** What the profile forms do to the account, end to end but for the network. */
class ProfileActionsTest {
    private val service = FakeService()
    private val prefs = FakePrefs()
    private val vault = openVault(service, prefs)
    private var roster = doc("""{"later":1,"profiles":[{"syncId":"sam","name":"Sam","color":"#111","isPrimary":true},{"syncId":"nora","name":"Nora","color":"#222","shareStremioWith":"sam"}]}""")
    private val shelves = mutableMapOf("sam" to FakeShelf("sam", listOf(addon("https://a.example/manifest.json", "A"), addon("https://b.example/manifest.json", "B"))))
    private val lists = mutableMapOf("sam" to FakeWatchlist("tt1", "tt2"))
    private var who = "sam"
    private var offline = false

    private val home = object : Household {
        override val profiles get() = parseRoster(roster)
        override val active get() = profiles.firstOrNull { it.syncId == who }
        override fun allows(what: Capability) = Permissions.allows(active, SecondaryPrivileges.from(store.read(profiles.first { it.isPrimary }.syncId)), what)
        override suspend fun settled() = Unit
        override suspend fun editRoster(edit: (JsonObject, Long) -> JsonObject?): Boolean {
            if (offline) throw java.io.IOException("away")
            roster = edit(roster, 9) ?: return false
            return true
        }
        override fun shelf(holder: String) = shelves.getOrPut(holder) { FakeShelf(holder, emptyList()) }
        override fun watchlist(p: TvProfile) = lists.getOrPut(p.syncId) { FakeWatchlist() }
        override suspend fun inStremio(p: TvProfile, parts: Set<ProfileCopy.Part>) = emptyList<ProfileCopy.Edit>()
        override fun intoStremio(p: TvProfile) = Unit
        override fun changed(p: TvProfile) = Unit
    }
    private val store = VaultProfileSettings(vault, { "sam" })
    private val trackers = Trackers(prefs, "test", { home.profiles.firstOrNull { it.isPrimary }?.syncId })
    private val pins = ProfilePins(PinStore(prefs), PinGuard(prefs), vault)
    private val pictures = OwnPictures(kotlin.io.path.createTempDirectory("pictures").toFile())
    private val actions = ProfileActions(home, vault, { trackers }, { store }, SettingsWriter(vault, { store }, DeviceSettings(prefs)), pins, pictures, prefs)
    private fun profile(id: String) = home.profiles.first { it.syncId == id }

    @Test fun aNewProfileComesWithWhatWasTicked() = runBlocking {
        service.docs["sam:settings"] = 1L to doc("""{"subFontSize":50,"later":[1]}""")
        vault.ingest(service.state())
        assertTrue(vault.recordWatched("sam", "tt9", null, null))
        AddonSwitches.set("https://b.example/manifest.json", false, prefs, "sam")
        val bring = ProfileBring(ProfileCopy.Part.entries.toSet(), addons = setOf("https://b.example/manifest.json"))
        val made = actions.create(ProfileDraft("#333", "Bo", shares = false), byteArrayOf(1, 2), "1234", bring = bring)!!
        assertNull(actions.note)
        assertEquals("Bo", made.name)
        assertFalse("settings of its own, as they were copied", made.settingsLinked)
        assertEquals(service.docs["sam:settings"]!!.second, service.docs["${made.syncId}:settings"]!!.second)
        assertEquals(setOf("tt9"), vault.watchedMarks(made.syncId).movies)
        assertEquals(listOf("B"), shelves[made.syncId]!!.list.map(AddonManager::nameOf))
        assertEquals("switched off there, it comes switched off", setOf("https://b.example/manifest.json"), AddonSwitches.off(prefs, made.syncId))
        assertEquals(listOf("tt1", "tt2"), lists[made.syncId]!!.ids)
        assertEquals("own", trackers.source(made.syncId, "tmdbKey"))
        assertEquals(pinHash("1234"), vault.pin(made.syncId)?.hash)
        assertNotNull(pictures.file(made.syncId))
        assertFalse("the picture stays here", roster.toString().contains("png"))
        assertTrue("fields it doesn't know stay", "later" in roster)
    }

    @Test fun aPictureStaysUntilTheNextOneIsKept() = runBlocking {
        assertTrue(actions.wear(profile("nora"), ProfileActions.Picture.Own(byteArrayOf(1, 2))))
        offline = true
        assertFalse(actions.wear(profile("nora"), ProfileActions.Picture.Bundled("/avatars/one.png")))
        assertNotNull(actions.note)
        assertNotNull(pictures.file("nora"))
        assertFalse(actions.wear(profile("nora"), null))
        assertNotNull(pictures.file("nora"))
        offline = false
        assertTrue(actions.wear(profile("nora"), null))
        assertNull(pictures.file("nora"))
    }

    @Test fun aChildBringsNothingAndItsPinHoldsIt() = runBlocking {
        val made = actions.create(ProfileDraft("#333", "Cy", kid = ProfileDraft.Kid(7, 60), shares = false), pin = "1234", opens = true, bring = ProfileBring(setOf(ProfileCopy.Part.Watchlist)))!!
        assertTrue(made.kid && made.settingsLinked)
        assertEquals("sam", made.shareWith)
        assertNull(lists[made.syncId])
        assertEquals(pinHash("1234"), vault.sharedParentPin(made.syncId)?.hash)
        assertEquals(pinHash("1234"), vault.pin(made.syncId)?.hash)
        assertEquals("primary", trackers.source(made.syncId, "tmdbKey"))
    }

    @Test fun onlyThoseWhoMayMakeOne() = runBlocking {
        who = "nora"
        assertNull(actions.create(ProfileDraft("#333", "Bo")))
        assertEquals(2, home.profiles.size)
        assertFalse(actions.makePrimary(profile("nora")))
        assertFalse(actions.linkSettings(profile("sam"), false))
        assertTrue("its own it may change", actions.lockTabs(profile("nora"), setOf("movies")))
        assertEquals(setOf("movies"), profile("nora").lockedTabs)
    }

    @Test fun theRoleTakesTheKeysAndThePrivilegesAlong() = runBlocking {
        assertTrue(vault.writeSealedSetting("sam", "tmdbKey", "household"))
        assertTrue(vault.writeSealedSetting("sam", "rdKey", "sams"))
        assertTrue(vault.writeSealedSetting("nora", "rdKey", "noras"))
        trackers.setSource("nora", "rdKey", "own")
        assertTrue(store.write("sam", mapOf(SecondaryPrivileges.SETTING to doc("""{"canAddProfiles":true,"later":1}"""))))
        assertFalse("never to itself", actions.makePrimary(profile("sam")))
        assertTrue(actions.makePrimary(profile("nora")))
        assertEquals("nora", home.profiles.single { it.isPrimary }.syncId)
        assertEquals("household", vault.sealedSetting("nora", "tmdbKey"))
        assertEquals("noras", vault.sealedSetting("nora", "rdKey"))
        assertEquals(doc("""{"canAddProfiles":true,"later":1}"""), store.read("nora")!![SecondaryPrivileges.SETTING])
        val keys = ProfileKeys(vault, { trackers }, { home.profiles })
        assertEquals("household", keys.inUse("sam", "tmdbKey"))
        assertEquals("sams", keys.inUse("sam", "rdKey"))
    }

    @Test fun whatCouldNotBeSentChangesNothing() = runBlocking {
        offline = true
        assertNull(actions.create(ProfileDraft("#333", "Bo"), pin = "1234"))
        assertNotNull(actions.note)
        assertFalse(actions.makePrimary(profile("nora")))
        assertEquals("sam", home.profiles.single { it.isPrimary }.syncId)
        assertEquals("primary", trackers.source("nora", "tmdbKey"))
        assertFalse(actions.linkSettings(profile("nora"), false))
        assertFalse(actions.working)
    }

    @Test fun oneCopiesIntoAnotherThatIsThere() = runBlocking {
        val s = vault.writeStremio("nora", "made-up", doc("{}"))
        assertTrue(s)
        roster = withShare(roster, "nora", null, 3)!!
        shelves["nora"] = FakeShelf("nora", listOf(addon("https://a.example/manifest.json", "A"), addon("https://c.example/manifest.json", "C")), stremio = true)
        lists["nora"] = FakeWatchlist("tt2", "tt7")
        val b = ProfileBring(setOf(ProfileCopy.Part.Addons, ProfileCopy.Part.Watchlist), setOf("https://b.example/manifest.json", "https://a.example/manifest.json"), ProfileCopy.How.Replace, ProfileCopy.How.Replace)
        assertTrue(actions.bring(b, profile("sam"), profile("nora")))
        assertEquals(listOf("A", "B"), shelves["nora"]!!.list.map(AddonManager::nameOf))
        assertEquals(setOf("tt1", "tt2"), lists["nora"]!!.ids.toSet())
        // An empty answer from Stremio is not its list.
        shelves["nora"]!!.list = emptyList()
        assertFalse(actions.bring(b, profile("sam"), profile("nora")))
        assertTrue(shelves["nora"]!!.list.isEmpty())
        assertNotNull(actions.note)
    }

    @Test fun ticksOfTheForm() {
        val source = ProfileSource(listOf(addon("https://v3-cinemeta.strem.io/manifest.json", "Cinemeta"), addon("https://a.example/manifest.json", "A")))
        var b = ProfileBring().turned(ProfileCopy.Part.Addons, source)
        assertEquals(setOf("https://v3-cinemeta.strem.io/manifest.json"), b.addons)
        b = b.copy(addonsHow = ProfileCopy.How.Replace).turned("https://a.example/manifest.json")
        assertEquals(2, b.addons.size)
        assertEquals(ProfileCopy.How.Merge, b.addonsHow)
        assertTrue(b.turned(ProfileCopy.Part.Addons, source).isEmpty)
    }
}

/** The Addons pages' own list: what is installed where, on or off, in which order. */
class AddonDeskTest {
    private val prefs = FakePrefs()
    private val a = addon("https://a.example/manifest.json", "A")
    private val b = addon("https://b.example/manifest.json", "B")
    private val shelf = FakeShelf("cloud", listOf(a, b), stremio = true)
    private var on: FakeShelf = shelf
    private var used: List<JsonObject> = emptyList()
    private var adult = false
    private var who = "me"
    private val desk: AddonDesk = AddonDesk(prefs, { who }, { on }, { adult }, { url -> addon(url, "Asked", "Asked") }) { _, account -> used = inUse(account) }
    private fun inUse(account: List<JsonObject>?) = desk.inUse(on, account)
    private fun names(l: List<JsonObject>) = l.map(AddonManager::nameOf)

    @Test fun oneSwitchedOffStaysInTheAccountAndIsAskedNothing() = runBlocking {
        assertTrue(desk.read())
        desk.turn("https://a.example/manifest.json", false)
        assertFalse(desk.isOn("https://a.example/manifest.json"))
        assertEquals(listOf("B"), names(used))
        assertEquals(listOf("A", "B"), names(desk.installed))
        assertEquals(0, shelf.writes)
        desk.turn("https://a.example/manifest.json", true)
        assertEquals(listOf("A", "B"), names(used))
    }

    @Test fun oneTheAccountRefusesStaysOnThisDeviceUntilItIsMoved() = runBlocking {
        assertTrue(desk.read())
        val c = addon("https://c.example/manifest.json", "C")
        shelf.refuses = true
        assertEquals(AddonDesk.Kept.Here, desk.install(c))
        assertTrue(desk.isHere("https://c.example/manifest.json"))
        assertEquals(listOf("A", "B", "C"), names(used))
        assertEquals(listOf("A", "B"), names(shelf.list))
        shelf.refuses = false
        val moved = desk.moveToAccount()
        assertEquals(1, moved.count)
        assertTrue(desk.here.isEmpty())
        assertEquals("as it describes itself now", listOf("A", "B", "Asked"), names(shelf.list))
        assertEquals(1, desk.backups().size)
        // Installed there already: nothing is written twice.
        val writes = shelf.writes
        assertEquals(AddonDesk.Kept.Shelf, desk.install(c))
        assertEquals(writes, shelf.writes)
    }

    @Test fun harborsOwnListTakesThemByItselfOnceItCanBeWritten() = runBlocking {
        val own = FakeShelf("harbor:me", listOf(a))
        on = own
        own.refuses = true
        assertTrue(desk.read())
        assertEquals(AddonDesk.Kept.Here, desk.install(c))
        assertEquals(AddonDesk.Kept.Here, desk.install(d))
        assertEquals("a second time it isn't there twice", AddonDesk.Kept.Here, desk.install(c))
        assertEquals(listOf("A", "C", "D"), names(used))
        assertTrue(desk.read())
        assertEquals("still locked", listOf("C", "D"), names(desk.here))
        own.refuses = false
        // Another device has added one of them meanwhile, with other options.
        own.list = listOf(a, addon("https://c.example/key/manifest.json", "C"))
        desk.settle()
        assertEquals(listOf("https://a.example/manifest.json", "https://c.example/manifest.json", "https://d.example/manifest.json"), own.list.map(AddonManager::urlOf))
        assertTrue(desk.here.isEmpty() && kept("me").isEmpty())
        assertEquals(listOf("A", "C", "D"), names(used))
        val writes = own.writes
        desk.settle()
        assertEquals(writes, own.writes)
    }

    @Test fun oneOnThisDeviceNeverTakesAnothersPlace() = runBlocking {
        val own = FakeShelf("harbor:me", listOf(a))
        on = own
        DeviceAddons.set(listOf(addon("https://a.example/manifest.json?x=1", "Other", "Other")), prefs, "me")
        assertTrue(desk.read())
        assertEquals(listOf("A", "Other"), names(own.list))
        assertTrue(kept("me").isEmpty())
    }

    @Test fun aStremioAccountIsNotWrittenUnasked() = runBlocking {
        DeviceAddons.set(listOf(c), prefs, "me")
        assertTrue(desk.read())
        desk.settle()
        assertEquals(0, shelf.writes)
        assertEquals(listOf("C"), names(desk.here))
    }

    /** The TV's list of them. */
    @Test fun theTvKeepsWhatCantBeSavedToo() = runBlocking {
        val own = FakeShelf("harbor:me", listOf(a))
        on = own
        own.refuses = true
        val list = AddonCollection(this, "this TV", { on }, { desk }) { }
        list.load()
        kotlinx.coroutines.yield()
        assertTrue(desk.read())
        list.install(CatalogAddon("C", "C", "", AddonManager.urlOf(c)!!, false, false, false, c))
        while (list.working != null) kotlinx.coroutines.yield()
        assertEquals(listOf("A", "C"), names(list.all!!))
        assertEquals(listOf("C"), kept("me"))
        assertNull(list.failedAt)
        list.remove(AddonManager.urlOf(c)!!, "C")
        kotlinx.coroutines.yield()
        assertEquals(listOf("A"), names(list.all!!))
        coroutineContext.cancelChildren()
    }

    private val c = addon("https://c.example/manifest.json", "C")
    private val d = addon("https://d.example/manifest.json", "D")
    private fun kept(profile: String) = names(DeviceAddons.list(prefs, profile))

    /** Two changes for `me`, the second behind the first; `then` happens while both wait. */
    private fun whileOneWaits(second: suspend () -> Any?, then: () -> Unit): Any? = runBlocking {
        assertTrue(desk.read())
        val gate = kotlinx.coroutines.CompletableDeferred<Unit>()
        shelf.gate = gate
        val first = launch { desk.install(c) }
        val next = async { second() }
        kotlinx.coroutines.yield()
        then()
        desk.forget()
        gate.complete(Unit)
        first.join()
        next.await()
    }

    @Test fun aChangeThatWaitsStaysWithTheProfileThatAskedForIt() {
        val other = FakeShelf("others", listOf(a, b), stremio = true)
        assertEquals(AddonDesk.Kept.Shelf, whileOneWaits({ desk.install(d) }) { who = "other"; on = other })
        assertEquals(listOf("A", "B", "C", "D"), names(shelf.list))
        assertEquals("the profile that is on by then isn't touched", listOf("A", "B"), names(other.list))
        assertEquals(0, other.writes)
    }

    /** An address can hold its owner's keys. */
    @Test fun anAddressStillBeingReadIsNotInstalledForTheNextProfile() = runBlocking {
        val gate = kotlinx.coroutines.CompletableDeferred<Unit>()
        val other = FakeShelf("others", listOf(a), stremio = true)
        val url = AddonManager.urlOf(d)!!
        var reads = 0
        val slow = AddonDesk(prefs, { who }, { on }, { false }, { reads++; gate.await(); addon(it, "D", "D") }) { _, _ -> }
        val first = async { slow.add(url) }
        kotlinx.coroutines.yield()
        assertTrue("it can't be pressed again meanwhile", url in slow.busy)
        assertNull(slow.add(url))
        who = "other"; on = other
        gate.complete(Unit)
        assertNull(first.await())
        assertEquals(1, reads)
        assertEquals(listOf("A"), names(other.list)); assertEquals(listOf("A", "B"), names(shelf.list))
        assertTrue(kept("other").isEmpty()); assertTrue(slow.busy.isEmpty())
        who = "me"; on = shelf
        assertEquals(AddonDesk.Kept.Shelf, slow.add(url)!!.kept)
        assertEquals(listOf("A", "B", "D"), names(shelf.list))
    }

    @Test fun aRemovalThatWaitsTakesNothingFromTheNextProfile() {
        val other = FakeShelf("others", listOf(a, b), stremio = true)
        AddonSwitches.set("https://a.example/manifest.json", false, prefs, "me")
        AddonSwitches.set("https://a.example/manifest.json", false, prefs, "other")
        assertEquals(true, whileOneWaits({ desk.remove(a) }) { who = "other"; on = other })
        assertEquals(listOf("B", "C"), names(shelf.list))
        assertEquals(listOf("A", "B"), names(other.list))
        assertEquals(emptySet<String>(), AddonSwitches.off(prefs, "me"))
        assertEquals(setOf("https://a.example/manifest.json"), AddonSwitches.off(prefs, "other"))
    }

    @Test fun onASharedLoginWhatStaysOnThisDeviceIsTheAskersToo() {
        DeviceAddons.set(listOf(d), prefs, "other")
        assertEquals(AddonDesk.Kept.Here, whileOneWaits({ desk.install(addon("https://e.example/manifest.json", "E")) }) { shelf.refuses = true; who = "other" })
        assertEquals(listOf("C", "E"), kept("me"))
        assertEquals(listOf("D"), kept("other"))
    }

    @Test fun anOrderAndAMoveThatWaitStayWithTheirProfile() {
        val other = FakeShelf("others", listOf(a, b, c), stremio = true)
        whileOneWaits({ desk.saveOrder(listOf(a, b, c), listOf(c, b, a)) }) { who = "other"; on = other }
        assertEquals(listOf("C", "B", "A"), names(shelf.list))
        assertEquals(listOf("A", "B", "C"), names(other.list))
        assertEquals(1, AddonOrder.backups(prefs, "me").size)
        who = "me"; on = shelf; shelf.gate = null
        shelf.list = listOf(a, b)
        DeviceAddons.set(listOf(d), prefs, "me")
        DeviceAddons.set(listOf(d), prefs, "other")
        whileOneWaits({ desk.moveToAccount() }) { who = "other"; on = other }
        assertEquals(4, shelf.list.size)
        assertEquals(listOf("A", "B", "C"), names(other.list))
        assertTrue(kept("me").isEmpty())
        assertEquals(listOf("D"), kept("other"))
    }

    @Test fun newOptionsTakeTheOldOnesPlace() = runBlocking {
        assertTrue(desk.read())
        assertEquals(AddonDesk.Kept.Shelf, desk.install(addon("https://a.example/key/manifest.json", "A"), managed = "https://a.example/manifest.json"))
        assertEquals(listOf("https://a.example/key/manifest.json", "https://b.example/manifest.json"), shelf.list.map(AddonManager::urlOf))
        assertTrue(desk.remove(desk.own("B")!!))
        assertEquals(listOf("A"), names(shelf.list))
        assertEquals(listOf("A"), names(used))
        shelf.refuses = true
        assertFalse(desk.remove(desk.own("A")!!))
        assertEquals(listOf("A"), names(desk.all))
        assertTrue(desk.busy.isEmpty())
    }

    @Test fun theOrderIsSavedOnlyOverTheListItWasMadeFrom() = runBlocking {
        assertTrue(desk.read())
        desk.saveOrder(listOf(a, b), listOf(b, a))
        assertEquals(listOf("B", "A"), names(shelf.list))
        assertEquals(listOf("B", "A"), names(used))
        assertEquals(listOf("https://a.example/manifest.json", "https://b.example/manifest.json"), desk.backups().single().urls)
        shelf.list = listOf(b)
        val why = runCatching { desk.saveOrder(listOf(b, a), listOf(a, b)) }.exceptionOrNull() as AddonOrder.Failed
        assertEquals(AddonOrder.Failure.Changed, why.why)
        assertEquals(listOf("B"), names(shelf.list))
    }

    @Test fun adultAddonsAreShownOnlyWhereTheyWereAskedFor() = runBlocking {
        shelf.list = listOf(a, JsonObject(b + ("manifest" to doc("""{"id":"x","name":"X","resources":["stream"],"behaviorHints":{"adult":true}}"""))))
        assertTrue(desk.read())
        assertEquals(listOf("A"), names(desk.installed))
        adult = true
        assertEquals(listOf("A", "X"), names(desk.installed))
    }

    @Test fun anEmptyAnswerIsNotWrittenOver() = runBlocking {
        shelf.list = emptyList()
        assertEquals("kept here instead", AddonDesk.Kept.Here, desk.install(a))
        assertEquals(0, shelf.writes)
        // A profile Harbor keeps the addons of can have none.
        on = FakeShelf("harbor", emptyList())
        assertEquals(AddonDesk.Kept.Shelf, desk.install(a))
        assertEquals(listOf("A"), names(on.list))
    }
}

/** One profile's saved titles where several share a Stremio login. */
class ProfileWatchlistTest {
    private val service = FakeService()
    private val vault = openVault(service)
    private val cloud = object : CloudLibrary {
        val items = LinkedHashMap<String, LibItem>()
        override suspend fun read(key: String) = items.values.toList()
        override suspend fun set(key: String, id: String, type: String, name: String, poster: String?, on: Boolean) {
            items[id] = LibItem(_id = id, name = name, type = type, removed = !on)
        }
    }
    private val sam = TvProfile("sam", "Sam", null, "#111", isPrimary = true)
    private val nora = TvProfile("nora", "Nora", null, "#222", isPrimary = false, shareWith = "sam")
    private val both = listOf(sam, nora)
    private fun of(p: TvProfile, separate: Boolean = true, among: List<TvProfile> = both) = ProfileWatchlist(vault, among, p, separate, { null }, cloud)
    private fun film(id: String) = Meta(id = id, type = "movie", name = id)
    private suspend fun ids(w: Watchlist) = w.saved().flatMap { it.ids }.toSet()

    @Test fun oneWithoutStremioKeepsThemInHarbor() = runBlocking {
        of(nora.copy(shareWith = null), among = listOf(sam, nora.copy(shareWith = null))).add(listOf(film("tt1"), film("tt2")))
        assertEquals(setOf("tt1", "tt2"), vault.titles("nora").map { it.item._id }.toSet())
        assertTrue(cloud.items.isEmpty())
    }

    @Test fun onASharedLoginEachHasItsOwn() = runBlocking {
        assertTrue(vault.writeStremio("sam", "made-up", doc("{}")))
        cloud.set("", "tt1", "movie", "tt1", null, true)
        assertEquals("what is there is the holder's", setOf("tt1"), ids(of(sam)))
        assertTrue(ids(of(nora)).isEmpty())
        of(nora).add(listOf(film("tt1"), film("tt2")))
        assertEquals(setOf("tt1", "tt2"), ids(of(nora)))
        assertEquals("nothing taken from the holder, nor given to it", setOf("tt1"), ids(of(sam)))
        // Taken off here, it stays while the other has it.
        of(nora).set(film("tt1"), false)
        assertFalse(cloud.items["tt1"]!!.removed)
        assertEquals(setOf("tt2"), ids(of(nora)))
        of(nora).set(film("tt2"), false)
        assertTrue(cloud.items["tt2"]!!.removed)
        assertEquals("one library for both", setOf("tt1"), ids(of(nora, separate = false)))
    }
}
