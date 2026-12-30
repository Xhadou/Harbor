package app.harbor.core.debrid

import app.harbor.tv.text
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonElement
import okhttp3.Call
import okhttp3.Callback
import okhttp3.Headers
import okhttp3.HttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response

/** One request to a service. Its address or its headers hold the key, so it is never written out. */
internal class DebridRequest(val method: String, val url: String, val headers: Map<String, String>, val body: String? = null) {
    companion object {
        fun form(url: String, fields: List<Pair<String, String>>, headers: Map<String, String>) =
            DebridRequest("POST", url, headers + ("Content-Type" to "application/x-www-form-urlencoded"), formEncoded(fields))

        fun json(url: String, body: JsonElement, headers: Map<String, String>) =
            DebridRequest("POST", url, headers + ("Content-Type" to "application/json; charset=utf-8"), body.toString())
    }
}

internal class DebridAnswer(val status: Int, val json: JsonElement?) {
    val ok: Boolean get() = status in 200..299
}

/**
 * The network as the services are asked over it, off the calling thread. Built on the app's client
 * for its connections; nothing of an answer goes to its cache, and an encrypted request is never
 * led on to an address that isn't.
 */
class DebridHttp(client: OkHttpClient) {
    private val client = client.newBuilder()
        .connectTimeout(10, TimeUnit.SECONDS)
        .readTimeout(25, TimeUnit.SECONDS)
        .writeTimeout(25, TimeUnit.SECONDS)
        .callTimeout(60, TimeUnit.SECONDS)
        .addNetworkInterceptor { chain ->
            val from = chain.request().url
            val answer = chain.proceed(chain.request())
            val to = answer.header("Location")?.let(from::resolve)
            if (to == null || mayLead(from, to)) answer else answer.newBuilder().removeHeader("Location").build()
        }
        .cache(null)
        .build()

    /** Any status is an answer. A server that wasn't reached is a `DebridFailure`, without OkHttp's own words, which name addresses. */
    internal suspend fun send(r: DebridRequest): DebridAnswer = withContext(Dispatchers.IO) {
        // No key has such a character, and a header can't hold it: the service would refuse it as well.
        if (r.headers.values.any { v -> v.any { it !in ' '..'~' } }) throw DebridFailure("unauthorized", 401)
        val request = try {
            val headers = Headers.Builder().apply { r.headers.forEach { (k, v) -> add(k, v) } }.build()
            Request.Builder().url(r.url).headers(headers).method(r.method, r.body?.encodeToByteArray()?.toRequestBody(r.headers["Content-Type"]?.toMediaType())).build()
        } catch (_: IllegalArgumentException) {
            throw DebridFailure("network-error")
        }
        val (status, body) = client.newCall(request).answer()
        DebridAnswer(status, parseJson(body))
    }

    internal companion object {
        /** A whole library of files comes in one answer. */
        const val MOST = 16L * 1024 * 1024

        fun mayLead(from: HttpUrl, to: HttpUrl) = to.isHttps || !from.isHttps
    }

    private suspend fun Call.answer(): Pair<Int, String> = suspendCancellableCoroutine { waiting ->
        waiting.invokeOnCancellation { cancel() }
        enqueue(object : Callback {
            override fun onFailure(call: Call, e: IOException) = waiting.resumeWithException(DebridFailure("network-error"))

            override fun onResponse(call: Call, response: Response) {
                val read = try {
                    response.use { it.code to it.body!!.text(MOST) }
                } catch (_: IOException) {
                    return waiting.resumeWithException(DebridFailure("network-error"))
                } catch (_: OutOfMemoryError) {
                    return waiting.resumeWithException(DebridFailure("network-error"))
                }
                waiting.resume(read)
            }
        })
    }
}
