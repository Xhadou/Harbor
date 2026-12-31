package app.harbor.tv

import java.io.IOException
import java.net.ConnectException
import java.net.UnknownHostException
import java.security.KeyPair
import java.security.interfaces.ECPublicKey
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody
import okhttp3.RequestBody.Companion.toRequestBody
import okio.BufferedSink

/** What the code on a TV says: which ask is its, and the code that proves it, which the service never hears. */
data class TvCode(val id: String, val code: String) {
    /** As the TV shows it. */
    val shown: String get() = VaultCrypto.formatCode(code)

    companion object {
        private val ID = Regex("[A-HJ-NP-Z2-9]{10}")

        /** From what was scanned, the service's own page, or from that page's link into the app. */
        fun of(text: String, service: String = HARBOR_SERVICE): TvCode? {
            val said = text.trim()
            val start = listOf("harbor://tv/", "loaf://tv/", "$service/tv#").firstOrNull { said.startsWith(it, ignoreCase = true) } ?: return null
            val (id, code) = said.drop(start.length).split('.').takeIf { it.size == 2 } ?: return null
            return TvCode(id.takeIf(ID::matches) ?: return null, VaultCrypto.normalizeCode(code, HandoverCrypto.CODE_LENGTH) ?: return null)
        }
    }
}

/** What a code led to. */
sealed interface TvLook {
    /** A TV that asks to be set up. */
    class Ready(val tv: TvAsk) : TvLook
    /** A Loaf TV that asks for something else, which the service's page answers. */
    data class Page(val url: String) : TvLook
    /** No TV signed this ask with this code. */
    data object Foreign : TvLook
    data object Ended : TvLook
    data object Unreachable : TvLook
    /** The service won't now, or the TV asks for what this app doesn't know. */
    data object Refused : TvLook
}

enum class TvSent { Done, Ended, Unreachable, Refused }

/** One TV that asks to be set up. Nothing of the account goes to it before [send]. */
interface TvAsk {
    val device: String
    /** Its ten minutes are over. */
    val ended: Boolean
    /** Signs the TV in to this phone's account. Again after a failure, with the session that was made for it. */
    suspend fun send(): TvSent
    /** It isn't to be set up after all: a session made for it and never sent is ended. */
    suspend fun giveUp()
}

fun interface TvAsks { suspend fun look(code: TvCode): TvLook }

/**
 * The phone's half of setting a TV up, as the service's page does it (service/src/handover-page.ts): the ask is read
 * and proved with the code, and a session of the TV's own goes back with the vault key, sealed so that only that TV
 * opens it ([HandoverCrypto]). The password has no part in it.
 */
class TvSetup(private val vault: Vault, private val base: String = HARBOR_SERVICE) : TvAsks {
    private val harbor = vault.harbor

    /** Sent once: OkHttp doing it again by itself would make a "404" of an answer that arrived. */
    private class Once(json: String) : RequestBody() {
        private val body = json.toRequestBody("application/json".toMediaType())
        override fun contentType() = body.contentType()
        override fun contentLength() = body.contentLength()
        override fun writeTo(sink: BufferedSink) = body.writeTo(sink)
        override fun isOneShot() = true
    }

    /** An answer's code, body and the service's own time. */
    private class Reply(val code: Int, val body: String, val at: Long?)

    private suspend fun ask(path: String, json: String? = null): Reply = withContext(Dispatchers.IO) {
        val req = Request.Builder().url("$base/tv/handover/$path").apply { if (json != null) post(Once(json)) }.build()
        Net.client.newCall(req).execute().use { Reply(it.code, it.body?.string().orEmpty(), it.headers.getDate("Date")?.time) }
    }

    override suspend fun look(code: TvCode): TvLook {
        val r = try { ask(code.id) } catch (e: IOException) { return TvLook.Unreachable }
        if (r.code != 200) return if (r.code == 404) TvLook.Ended else TvLook.Refused
        val o = jsonOf(r.body)
        val pub = o.said("pub"); val ask = o.said("ask"); val mac = o.said("mac")
        if (pub == null || ask == null || mac == null) return TvLook.Refused
        if (!withContext(Dispatchers.Default) { HandoverCrypto.askMatches(pub, ask, mac, code.code) }) return TvLook.Foreign
        val asked = jsonOf(ask)
        return when (asked.said("kind")) {
            "setup" -> {
                val name = asked.said("device")?.let(::oneLine)?.ifEmpty { null } ?: return TvLook.Refused
                // Counted on this phone's clock from what the service's said, which may be another time.
                val left = (o?.get("expires") as? JsonPrimitive)?.longOrNull?.let { it - (r.at ?: System.currentTimeMillis()) } ?: LIFETIME_MS
                TvLook.Ready(Asking(code, pub, name, System.currentTimeMillis() + left))
            }
            "text", "signin" -> TvLook.Page("$base/tv#${code.id}.${code.code}")
            else -> TvLook.Refused
        }
    }

    private inner class Asking(private val code: TvCode, private val pub: String, override val device: String, private val until: Long) : TvAsk {
        private var session: HarborAccount.DeviceSession? = null
        /** An answer went out and nothing came back: the TV may have it. */
        private var unsure = false
        private var done = false
        override val ended: Boolean get() = System.currentTimeMillis() >= until

        override suspend fun send(): TvSent {
            if (done) return TvSent.Done
            if (ended) return over(TvSent.Ended)
            val made = session ?: try { harbor.sessionForDevice().also { session = it } } catch (e: HarborException) {
                return if (e.code == "network") TvSent.Unreachable else TvSent.Refused
            }
            // Someone else signed in here meanwhile: the TV was to have the account the sheet named.
            if (made.id != harbor.accountId) return over(TvSent.Refused)
            val sealed = try {
                withContext(Dispatchers.Default) { HandoverCrypto.seal(code.id, code.code, pub, made.answer(vault.usableKey())) }
            } catch (e: CancellationException) { throw e } catch (e: Exception) { return over(TvSent.Refused) }
            val r = try { ask("${code.id}/answer", sealed.toString()) } catch (e: IOException) {
                if (e !is ConnectException && e !is UnknownHostException) unsure = true
                return TvSent.Unreachable
            }
            return when {
                // A TV closes its ask once it has the answer.
                r.code == 200 || r.code == 404 && unsure && !ended -> { done = true; TvSent.Done }
                r.code == 404 -> over(TvSent.Ended)
                else -> TvSent.Refused
            }
        }

        private suspend fun over(why: TvSent): TvSent { giveUp(); return why }

        override suspend fun giveUp() {
            if (done) return
            session?.let { session = null; harbor.endDeviceSession(it) }
        }
    }

    private companion object { const val LIFETIME_MS = 10 * 60_000L }
}

private fun jsonOf(text: String): JsonObject? = runCatching { Parser.parseToJsonElement(text) as? JsonObject }.getOrNull()
private fun JsonObject?.said(k: String): String? = (this?.get(k) as? JsonPrimitive)?.takeIf { it.isString }?.content

/** A name from elsewhere, before a question about trust: it can't add lines to it or turn its words around. */
private fun oneLine(name: String): String =
    name.replace(Regex("\\s+"), " ").filter { it.category != CharCategory.FORMAT && !it.isISOControl() }.replace(Regex(" +"), " ").trim().take(60)

/** What the TV reads of it (docs/superpowers/plans/2026-12-30-harbor-tv-setup.md). */
internal fun HarborAccount.DeviceSession.answer(vaultKey: ByteArray?): String = buildJsonObject {
    put("kind", "session"); put("token", token); put("refresh", refresh); put("id", id); put("username", username)
    put("vault", vaultKey?.let(VaultCrypto::toBase64).orEmpty())
}.toString()

/** The other side of [HandoverCrypto.open]. The key pair and the iv are given only by the test that compares the outcome. */
internal fun HandoverCrypto.seal(id: String, code: String, tvPub: String, answer: String, pair: KeyPair = VaultCrypto.newEcdh(), iv: ByteArray? = null): JsonObject {
    val pub = VaultCrypto.exportPub(pair.public as ECPublicKey)
    val key = key(pair.private, tvPub, code, id)
    val aad = aad(id, tvPub, pub)
    val sealed = if (iv == null) VaultCrypto.aesSeal(key, answer.toByteArray(), aad) else VaultCrypto.aesSeal(key, answer.toByteArray(), aad, iv)
    return buildJsonObject { put("pub", pub); put("iv", sealed.iv); put("ct", sealed.ct) }
}
