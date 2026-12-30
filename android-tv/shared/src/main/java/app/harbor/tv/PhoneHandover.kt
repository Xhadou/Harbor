package app.harbor.tv

import java.io.IOException
import java.security.PrivateKey
import java.security.interfaces.ECPublicKey
import java.util.concurrent.TimeUnit
import javax.crypto.KeyAgreement
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

/**
 * The phone's way in to [AskPage], through Harbor's service (service/src/handover.ts). The TV keeps
 * a P-256 key and shows a short code; the phone page (service/src/handover-page.ts) seals its
 * answer to both, as a Mac answers this TV's link request. The code travels only in the address's
 * fragment, which a browser never sends, so the service passes the answer on without reading it.
 * A MyAnimeList sign-in is the exception: its token endpoint answers only a server, so the service
 * holds the tokens while it hands them to the phone, and keeps nothing.
 */
class HarborHandover(
    private val http: OkHttpClient,
    private val base: String,
    private val pollMs: Long = 2_000,
) : Handover {
    private val json = "application/json".toMediaType()
    /** Someone is watching an empty place for the code: a service this slow is as good as gone. */
    private val asking = http.newBuilder().callTimeout(6, TimeUnit.SECONDS).build()

    override suspend fun open(ask: Ask): HandoverSession? = withContext(Dispatchers.IO) {
        val code = VaultCrypto.randomCode(HandoverCrypto.CODE_LENGTH)
        val pair = VaultCrypto.newEcdh()
        val pub = VaultCrypto.exportPub(pair.public as ECPublicKey)
        val askText = HandoverCrypto.askJson(ask)
        val body = buildJsonObject {
            put("pub", pub)
            put("ask", askText)
            put("mac", HandoverCrypto.askMac(pub, askText, code))
        }.toString()
        val req = Request.Builder().url("$base/tv/handover").post(body.toRequestBody(json)).build()
        val made = (
            try {
                asking.newCall(req).execute().use { r -> if (r.isSuccessful) Json.parseToJsonElement(r.body!!.string()).jsonObject else null }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                // Unreachable, refused or limited: the page offers the remote instead.
                null
            }
        ) ?: return@withContext null
        val id = made.text("id") ?: return@withContext null
        val key = made.text("key") ?: return@withContext null
        // The session's length, counted on this TV's clock: a TV's own clock can be far off.
        val ttl = made["ttl"]?.jsonPrimitive?.longOrNull ?: 600_000L
        Session(id, key, code, pair.private, pub, System.currentTimeMillis() + ttl)
    }

    private inner class Session(
        private val id: String,
        private val key: String,
        private val rawCode: String,
        private val privateKey: PrivateKey,
        private val pub: String,
        private val deadline: Long,
    ) : HandoverSession {
        override val code = rawCode.chunked(4).joinToString("-")
        override val url = "$base/tv#$id.$rawCode"
        private val stopped = CompletableDeferred<Unit>()

        override suspend fun await(): Map<String, String>? {
            while (!stopped.isCompleted && System.currentTimeMillis() < deadline) {
                when (val got = poll()) {
                    Poll.Gone -> return null
                    is Poll.Answered -> {
                        // An answer this TV can't open (a mistyped code) is passed over; the phone can send again.
                        val opened = HandoverCrypto.open(privateKey, pub, rawCode, id, got.answer)
                        if (opened != null && !stopped.isCompleted) {
                            end()
                            return opened
                        }
                    }
                    Poll.Waiting -> Unit
                }
                if (withTimeoutOrNull(pollMs) { stopped.await() } != null) return null
            }
            return null
        }

        override suspend fun cancel() = end()

        private suspend fun end() {
            if (stopped.complete(Unit)) withContext(Dispatchers.IO) {
                val req = Request.Builder().url("$base/tv/handover/$id").delete().header("Authorization", "Bearer $key").build()
                runCatching { http.newCall(req).execute().close() }
            }
        }

        private suspend fun poll(): Poll = withContext(Dispatchers.IO) {
            try {
                http.newCall(Request.Builder().url("$base/tv/handover/$id").build()).execute().use { r ->
                    when {
                        r.code == 404 -> Poll.Gone
                        !r.isSuccessful -> Poll.Waiting
                        else -> (Json.parseToJsonElement(r.body!!.string()).jsonObject["answer"] as? JsonObject)?.let(Poll::Answered) ?: Poll.Waiting
                    }
                }
            } catch (e: IOException) {
                // A dropped connection is not the end: the session is still there to come back to.
                Poll.Waiting
            } catch (e: IllegalArgumentException) {
                Poll.Waiting
            }
        }
    }

    private sealed interface Poll {
        data object Waiting : Poll
        data object Gone : Poll
        class Answered(val answer: JsonObject) : Poll
    }

    private fun JsonObject.text(k: String) = this[k]?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() }
}

/**
 * The handover's sealing, with [VaultCrypto]'s primitives and the phone page's labels: the ask is
 * signed with a key from the code, so the phone shows only what this TV asked; the answer is sealed
 * with ECDH between the TV's key and the phone's, and the code mixed into the derived key.
 */
internal object HandoverCrypto {
    /** 40 bits, read off the screen once: a session lives ten minutes and no answer is opened without it. */
    const val CODE_LENGTH = 8

    /**
     * The ask's mac is read by whoever holds the session's id, the service included, and a code
     * found from it would let them sign an ask with a key of their own. Stretched, trying every
     * code takes far longer than the ten minutes a session lives. 100,000 is the phone page's too.
     */
    const val ROUNDS = 100_000

    /** The code as the mac's key starts from, salted with this session's own public key: the id comes later. */
    fun stretch(code: String, pub: String): ByteArray = VaultCrypto.pbkdf2(code.toByteArray(), pub.toByteArray(), ROUNDS)

    /** What the phone page shows. Prefilled values stay on the TV: they can be keys. */
    fun askJson(ask: Ask): String = buildJsonObject {
        when (ask) {
            is TextAsk -> {
                put("kind", "text")
                put("title", ask.title)
                put("hint", ask.hint)
                putJsonArray("fields") {
                    ask.fields.forEach { f -> addJsonObject { put("key", f.key); put("label", f.label); put("secret", f.secret) } }
                }
                ask.help?.let { put("help", it) }
            }
            is SignInAsk -> {
                put("kind", "signin")
                put("title", ask.title)
                put("hint", ask.hint)
                put("service", ask.service)
            }
            is SetupAsk -> {
                put("kind", "setup")
                put("title", ask.title)
                put("hint", ask.hint)
                put("device", ask.device)
            }
        }
    }.toString()

    private fun macKey(pub: String, code: String) = VaultCrypto.hkdf(stretch(code, pub), pub.toByteArray(), "harbor-handover-mac")

    fun askMac(pub: String, ask: String, code: String): String =
        VaultCrypto.toBase64(VaultCrypto.hmac(macKey(pub, code), "ask|$pub|$ask".toByteArray()))

    fun askMatches(pub: String, ask: String, mac: String, code: String): Boolean = runCatching {
        java.security.MessageDigest.isEqual(VaultCrypto.fromBase64(askMac(pub, ask, code)), VaultCrypto.fromBase64(mac))
    }.getOrDefault(false)

    fun key(privateKey: PrivateKey, peerPub: String, code: String, id: String): ByteArray {
        val shared = KeyAgreement.getInstance("ECDH").run {
            init(privateKey)
            doPhase(VaultCrypto.importPub(peerPub), true)
            generateSecret()
        }
        return VaultCrypto.hkdf(shared, id.toByteArray() + code.toByteArray(), "harbor-handover-key")
    }

    fun aad(id: String, tvPub: String, phonePub: String) = "harbor-handover|$id|$tvPub|$phonePub"

    /** The phone's fields, or null unless it was sealed to this key and this code, unaltered. */
    fun open(privateKey: PrivateKey, tvPub: String, code: String, id: String, sealed: JsonObject): Map<String, String>? = runCatching {
        fun s(k: String) = sealed[k]!!.jsonPrimitive.content
        val phonePub = s("pub")
        val plain = VaultCrypto.aesOpen(key(privateKey, phonePub, code, id), s("iv"), s("ct"), aad(id, tvPub, phonePub)) ?: return null
        Json.parseToJsonElement(plain.toString(Charsets.UTF_8)).jsonObject.mapValues { (_, v) -> v.jsonPrimitive.also { require(it.isString) }.content }
    }.getOrNull()
}
