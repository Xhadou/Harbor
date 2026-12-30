package app.harbor.phone

import android.app.Application
import android.content.Context
import android.content.SharedPreferences
import android.content.res.AssetManager
import androidx.compose.runtime.snapshots.Snapshot
import androidx.lifecycle.viewModelScope
import app.harbor.core.downloads.DownloadItem
import app.harbor.core.downloads.DownloadPlace
import app.harbor.core.downloads.DownloadSource
import app.harbor.phone.base.PhoneParts
import app.harbor.phone.base.Way
import app.harbor.phone.downloads.PhoneDownloads
import app.harbor.tv.AppHost
import app.harbor.tv.AppModel
import app.harbor.tv.LibItem
import app.harbor.tv.Meta
import app.harbor.tv.Net
import app.harbor.tv.ReleaseChannel
import app.harbor.tv.SecretStore
import app.harbor.tv.TvProfile
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.job
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import kotlinx.coroutines.withTimeout
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** The phone's parts put together as the app does, on a phone that is only a folder. */
@OptIn(ExperimentalCoroutinesApi::class)
class AppBrowseTest {
    @get:Rule val tmp = TemporaryFolder()

    private inner class Phone : Application() {
        private val notes = HashMap<String, SharedPreferences>()
        override fun getSharedPreferences(name: String, mode: Int) = notes.getOrPut(name) { MemoryNotes() }
        override fun getApplicationContext(): Context = this
        override fun getFilesDir(): File = tmp.root
        override fun getNoBackupFilesDir(): File = tmp.root
        // Nothing can be read from it: the lists that come with the app are not there.
        override fun getAssets(): AssetManager = AssetManager::class.java.getDeclaredConstructor().apply { isAccessible = true }.newInstance()
        override fun getCacheDir(): File = File(tmp.root, "cache")
    }

    private class Host : AppHost {
        override val appName = "Harbor Test"
        override val deviceName = "Test"
        override val thisDevice = "this device"
        override val releases: ReleaseChannel? = null
        override val hasIntro = false
        override val storage = SecretStore { MemoryNotes() }
        override fun publishContinue(items: List<LibItem>) {}
    }

    private val a = TvProfile("a", "A", null, "#888888", isPrimary = true)
    private val b = TvProfile("b", "B", null, "#888888", isPrimary = false)
    private val asked = CopyOnWriteArrayList<String>()
    private val phone by lazy { Phone() }
    private lateinit var app: AppModel
    private lateinit var parts: PhoneParts

    @Before fun begin() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
        Net.client = OkHttpClient.Builder().addInterceptor { chain ->
            asked += chain.request().url.toString()
            Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1).code(404).message("").body("{}".toResponseBody("application/json".toMediaType())).build()
        }.build()
        app = AppModel(phone, Host())
    }

    @After fun end() {
        Net.client = OkHttpClient.Builder().addInterceptor { throw java.io.IOException("the test is over") }.build()
        runBlocking {
            withTimeout(10_000) {
                listOfNotNull(app.viewModelScope, if (::parts.isInitialized) parts.scope else null, PhoneDownloads.get(phone).scope).forEach { it.coroutineContext.job.cancelAndJoin() }
            }
        }
        // One for the whole process, which all tests share.
        PhoneDownloads::class.java.getDeclaredField("one").apply { isAccessible = true }.set(null, null)
        Dispatchers.resetMain()
    }

    private fun until(what: () -> Boolean) = runBlocking { withTimeout(10_000) { while (!what()) { Snapshot.sendApplyNotifications(); delay(10) } } }

    private fun enter(p: TvProfile) {
        app.active = p
        if (!::parts.isInitialized) parts = PhoneParts(app, Way(), phone)
        until { parts.mine?.profile?.syncId == p.syncId }
    }

    @Test fun `each profile has a desk and collections of its own`() {
        enter(a)
        val one = parts.mine!!.browse
        one.collections.create("Mine")
        until { one.desk.browsing != null }
        assertEquals(listOf("Mine"), one.collections.all.map { it.name })
        enter(b)
        val other = parts.mine!!.browse
        assertTrue(other.collections.all.isEmpty())
        // What the last one's pages still ask for finds nothing of the new one's.
        assertTrue(one.going(null).isEmpty())
        assertFalse(one.filmSeen("tt1"))
        enter(a)
        assertEquals(listOf("Mine"), parts.mine!!.browse.collections.all.map { it.name })
    }

    @Test fun `a card's menu puts a title in a collection and takes it out`() {
        enter(a)
        val browse = parts.mine!!.browse
        val film = Meta(id = "tt1", type = "movie", name = "Film")
        val id = browse.collections.create("Mine")
        val cards = parts.mine!!.cards
        cards.put(film, id, true)
        assertEquals(listOf("Mine" to true), cards.collections(film).map { it.name to it.has })
        cards.put(film, id, false)
        assertEquals(listOf("Mine" to false), cards.collections(film).map { it.name to it.has })
    }

    @Test fun `an account that is deleted leaves no saved film behind`() {
        val place = DownloadPlace(File(tmp.root, "downloads"))
        fun saved(id: String, owner: String) = File(place.folder.apply { mkdirs() }, "$id.mkv").apply { writeText("film") }.let {
            DownloadItem(id = id, owner = owner, titleId = "tt$id", videoId = "tt$id", type = "movie", name = id, path = it.path, status = DownloadItem.Status.done, source = DownloadSource(url = "https://h.example/$id.mkv"), startedAt = 1)
        }
        val gone = saved("1", "a"); val stays = saved("2", "b")
        place.keep(listOf(gone, stays))
        app.profiles = listOf(a, b)
        enter(a)
        assertNotNull(PhoneDownloads.get(phone).center["1"])
        app.active = null
        // As the account's deletion ends: nobody is in, and nobody else comes.
        app.forgetProfiles(setOf("a"))
        // The file goes first, its line in the list a moment later.
        until { !File(gone.path).exists() && PhoneDownloads.get(phone).center.all.value.map { it.id } == listOf("2") }
        assertTrue(File(stays.path).exists())
    }

    @Test fun `a deletion cut short is finished at the next start`() {
        val place = DownloadPlace(File(tmp.root, "downloads"))
        val film = File(place.folder.apply { mkdirs() }, "1.mkv").apply { writeText("film") }
        place.keep(listOf(DownloadItem(id = "1", owner = "a", titleId = "tt1", videoId = "tt1", type = "movie", name = "1", path = film.path, status = DownloadItem.Status.done, source = DownloadSource(url = "https://h.example/1.mkv"), startedAt = 1)))
        val before = PhoneDownloads.get(phone)
        before.willForget(setOf("a"))
        assertTrue(film.exists())
        runBlocking { before.scope.coroutineContext.job.cancelAndJoin() }
        PhoneDownloads::class.java.getDeclaredField("one").apply { isAccessible = true }.set(null, null)
        PhoneDownloads.get(phone)
        until { !film.exists() }
    }

    @Test fun `signing in with an empty field says what is missing and asks nobody`() {
        for ((name, password) in listOf("" to "", " " to "secret", "ann" to "")) {
            app.error = null
            app.signInHarbor(name, password)
            assertEquals("Enter your username and password.", app.error)
            assertFalse(app.busy)
        }
        assertTrue(asked.none { "sign" in it || "login" in it || "session" in it })
    }
}
