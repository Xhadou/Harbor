package app.harbor.tv

import android.app.Application
import androidx.lifecycle.viewModelScope
import java.util.concurrent.ConcurrentHashMap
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
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.Buffer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** What a phone answers a [SetupAsk] with, against the accounts of two people kept in memory: "bob" by default. */
@OptIn(ExperimentalCoroutinesApi::class)
class SetUpFromPhoneTest {
    private val raw = ByteArray(32) { it.toByte() }
    private val docs = ConcurrentHashMap<String, Pair<Long, JsonElement>>()
    /** Every request, with the session it came with. */
    private val asked = CopyOnWriteArrayList<Pair<String, String?>>()
    @Volatile private var offline = false
    @Volatile private var refuses = false
    private val prefs = FakePrefs()
    private lateinit var model: AppModel
    private val before = Net.client

    private fun answer(url: String, body: String): Pair<Int, String> = when {
        url.endsWith("/identity/api/login") ->
            if (refuses) 401 to """{"error":"bad_credentials"}""" else 200 to """{"token":"typed","refresh":"r","user":{"id":"bob","username":"Bob"}}"""
        url.endsWith("/sync/v1/state") -> 200 to buildJsonObject {
            put("docs", JsonArray(docs.map { (k, v) -> buildJsonObject { put("key", k); put("rev", v.first); put("value", v.second) } }))
        }.toString()
        url.endsWith("/sync/v1/push") -> {
            val w = Parser.parseToJsonElement(body).jsonObject["writes"]!!.jsonArray.first().jsonObject
            docs.compute(w["key"]!!.jsonPrimitive.content) { _, held -> (held?.first ?: 0L) + 1 to w["value"]!! }
            200 to """{"results":[{"ok":true}]}"""
        }
        else -> 404 to "{}"
    }

    @Before fun begin() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
        docs["account:profiles"] = 1L to doc("""{"profiles":[{"syncId":"m","name":"Bob","isPrimary":true}]}""")
        docs["account:vaultkeys"] = 1L to vaultKeysDoc(raw, ByteArray(32) { 1 }, "bob", VaultCrypto.randomCode(VaultCrypto.RECOVERY_CODE_LENGTH))
        Net.client = OkHttpClient.Builder().addInterceptor { chain ->
            if (offline) throw java.net.ConnectException("offline")
            val r = chain.request()
            asked += r.url.encodedPath to r.header("Authorization")
            val (code, said) = answer(r.url.toString(), Buffer().also { r.body?.writeTo(it) }.readUtf8())
            Response.Builder().request(r).protocol(Protocol.HTTP_1_1).code(code).message("").body(said.toResponseBody("application/json".toMediaType())).build()
        }.build()
    }

    @After fun end() {
        Net.client = OkHttpClient.Builder().addInterceptor { throw java.io.IOException("the test is over") }.build()
        runBlocking { withTimeout(10_000) { model.viewModelScope.coroutineContext.job.cancelAndJoin() } }
        Net.client = before
        Dispatchers.resetMain()
    }

    private fun start() { model = AppModel(Application(), FakeHost(prefs = prefs)) }
    private fun until(what: () -> Boolean) = runBlocking { withTimeout(10_000) { while (!what()) delay(10) } }
    private fun setUp(answer: Map<String, String>) { model.setUpFromPhone(answer); until { !model.busy } }
    private fun session(vault: String = VaultCrypto.toBase64(raw)) =
        mapOf("kind" to "session", "token" to "own", "refresh" to "sid.secret", "id" to "bob", "username" to "Bob", "vault" to vault)

    private fun assertRefused(answer: Map<String, String>) {
        setUp(answer)
        assertNotNull("$answer", model.error)
        assertFalse("$answer", model.harbor.signedIn)
        assertEquals("$answer", Screen.HarborLogin, model.screen)
    }

    @Test fun aSessionSignsTheTvInAndOpensTheVault() {
        start()
        setUp(session())
        assertNull(model.error)
        assertEquals(Screen.Who, model.screen)
        assertEquals("Bob" to "bob", model.harbor.username to model.harbor.accountId)
        assertEquals("sid.secret", prefs.map["harborRefresh"])
        assertEquals(listOf("Bob"), model.profiles.map { it.name })
        assertEquals(VaultStatus.Ready, model.vaultStatus)
        assertFalse("no password was asked for", asked.any { it.first.endsWith("/login") })
        assertTrue(asked.any { it == "/sync/v1/state" to "Bearer own" })
        assertFalse("nothing is left waiting", prefs.map.keys.any { it.startsWith("offeredKey") })
    }

    @Test fun withoutTheAccountsKeyTheTvAsksForItAsAnyOther() {
        for (vault in listOf(VaultCrypto.toBase64(ByteArray(32) { 9 }), "", "!!", VaultCrypto.toBase64(ByteArray(5)))) {
            prefs.map.clear()
            start()
            setUp(session(vault))
            assertNull(vault, model.error)
            assertEquals(vault, Screen.Who, model.screen)
            assertEquals(vault, VaultStatus.Locked, model.vaultStatus)
            assertNull(vault, prefs.map["vaultKey.bob"])
        }
    }

    /** Sealing with a key the account doesn't have would lock its other devices out. */
    @Test fun anAccountWithoutAVaultTakesNoKey() {
        docs.remove("account:vaultkeys")
        start()
        setUp(session())
        assertEquals(VaultStatus.Off, model.vaultStatus)
        assertNull(prefs.map["vaultKey.bob"])
    }

    @Test fun anotherAccountsThingsArePutAwayFirst() {
        prefs.map["accountOwner"] = "ann"; prefs.map["authKey"] = "ann's"; prefs.map["vaultKey.ann"] = "hers"
        prefs.map["harborUserId"] = "ann"; prefs.map["harborUser"] = "Ann"; prefs.map["harborToken"] = "old"; prefs.map["harborEnded"] = true
        prefs.map["roster"] = """[{"syncId":"a","name":"Ann","isPrimary":true}]"""
        start()
        until { !model.rosterLoading }
        setUp(session())
        assertEquals("bob", prefs.map["accountOwner"])
        assertNull(prefs.map["authKey"])
        assertEquals("ann's", prefs.map["away.ann.authKey"])
        assertNull(prefs.map["vaultKey.ann"])
        assertFalse(model.harborEnded)
        assertEquals(listOf("Bob"), model.profiles.map { it.name })
        assertEquals(VaultStatus.Ready, model.vaultStatus)
    }

    @Test fun aPasswordFromThePageCountsAsTypedHere() {
        start()
        setUp(mapOf("kind" to "password", "username" to " Bob ", "password" to "correct horse"))
        assertNull(model.error)
        assertEquals(Screen.Who, model.screen)
        assertEquals("typed", prefs.map["harborToken"])
        assertNotNull(prefs.map["passwordKey.bob"])
    }

    @Test fun aRefusedPasswordSaysSo() {
        refuses = true
        start()
        assertRefused(mapOf("kind" to "password", "username" to "Bob", "password" to "wrong"))
        assertEquals("That username and password don't match. Check both and try again.", model.error)
        refuses = false
        setUp(session())
        assertNull(model.error)
        assertEquals(Screen.Who, model.screen)
    }

    @Test fun whatIsMalformedIsRefused() {
        start()
        for (part in listOf("token", "refresh", "id", "username")) {
            assertRefused(session() - part)
            assertRefused(session() + (part to " "))
        }
        assertRefused(session() + ("token" to "own\nX-Other: 1"))
        assertRefused(session() + ("kind" to "later"))
        assertRefused(emptyMap())
        assertRefused(mapOf("kind" to "password", "username" to "Bob"))
        assertTrue("nothing was sent", asked.none { it.second != null || it.first.startsWith("/identity") })
    }

    /** As with a typed sign-in: it says why, and what came is there for the next try or launch. */
    @Test fun aConnectionLostHalfWaySaysSoAndKeepsTheKeyForThePull() {
        offline = true
        start()
        setUp(session())
        assertEquals("Couldn't reach Harbor. Check your connection and try again.", model.error)
        assertEquals(Screen.HarborLogin, model.screen)
        assertTrue(model.harbor.signedIn)
        offline = false
        runBlocking { model.viewModelScope.coroutineContext.job.cancelAndJoin() }
        start()
        assertEquals(Screen.Who, model.screen)
        until { model.vaultStatus == VaultStatus.Ready }
        assertEquals("Ready only with the account's own key", VaultCrypto.toBase64(raw), prefs.map["vaultKey.bob"])
    }
}
