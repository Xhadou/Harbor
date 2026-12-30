package app.harbor.tv

import android.app.Application
import androidx.lifecycle.viewModelScope
import java.util.concurrent.ConcurrentHashMap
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
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** A PIN nobody remembers, taken off with the Harbor password, against an account in memory. */
@OptIn(ExperimentalCoroutinesApi::class)
class ForgetPinTest {
    private val docs = ConcurrentHashMap<String, Pair<Long, JsonElement>>()
    @Volatile private var refuses = false
    private val prefs = FakePrefs().apply {
        map["harborUserId"] = "acct"; map["harborUser"] = "ann"; map["harborToken"] = "t"
        map["vaultKey.acct"] = VaultCrypto.toBase64(ByteArray(32) { it.toByte() })
    }
    private lateinit var model: AppModel
    private val before = Net.client
    private val child get() = model.profiles.first { it.kid }

    private fun answer(url: String, body: String): Pair<Int, String> = when {
        url.endsWith("/identity/api/login") -> if (refuses) 401 to """{"error":"invalid_credentials"}""" else 200 to """{"token":"t2","refresh":"r","user":{"id":"acct","username":"ann"}}"""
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
        docs["account:profiles"] = 1L to doc("""{"profiles":[{"syncId":"m","name":"Ann","isPrimary":true},{"syncId":"k","name":"Kim","kid":{"age":8}}]}""")
        Net.client = OkHttpClient.Builder().addInterceptor { chain ->
            val (code, said) = answer(chain.request().url.toString(), Buffer().also { chain.request().body?.writeTo(it) }.readUtf8())
            Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1).code(code).message("").body(said.toResponseBody("application/json".toMediaType())).build()
        }.build()
        model = AppModel(Application(), FakeHost(prefs = prefs))
        until { model.profiles.size == 2 && !model.rosterLoading }
    }

    @After fun end() {
        Net.client = OkHttpClient.Builder().addInterceptor { throw java.io.IOException("the test is over") }.build()
        runBlocking { withTimeout(10_000) { model.viewModelScope.coroutineContext.job.cancelAndJoin() } }
        Net.client = before
        Dispatchers.resetMain()
    }

    private fun until(what: () -> Boolean) = runBlocking { withTimeout(10_000) { while (!what()) delay(10) } }

    /** Set before a parent PIN existed: it opens the profile and holds the child in it. */
    @Test fun aChildsOnlyPinGoesBothWays() = runBlocking {
        model.pins.set("k", "1234")
        assertEquals("it holds the child too", pinHash("1234"), model.profilePins.parentHash(child))
        assertNull(model.forgetPin(Screen.Pin(child, PinAsk.Parent {}), "password"))
        assertFalse(model.pins.has("k"))
        assertNull(model.profilePins.parentHash(child))
        assertFalse(model.profilePins.hasAny(child))
        until { model.vault.pin("k") != null }
        assertNull("off on every device", model.vault.pin("k")?.hash)
    }

    @Test fun theWrongPasswordTakesNothingOff() = runBlocking {
        model.pins.set("k", "1234")
        refuses = true
        assertTrue(!model.forgetPin(Screen.Pin(child, PinAsk.Own {}), "password").isNullOrEmpty())
        assertTrue(model.pins.has("k"))
    }
}
