package app.harbor.core.picker

import app.harbor.core.streams.obj
import app.harbor.tv.text
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import okhttp3.Call
import okhttp3.Callback
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/**
 * `patience`: seconds the server may take, where that is more than usual. `post`: a JSON body, for what isn't simply
 * fetched. The address can hold a key, so it is never logged.
 */
class HTTPRequest(val url: String, val patience: Double? = null, val post: String? = null)

class HTTPResponse(val status: Int, val text: String) {
    val ok: Boolean get() = status in 200..299

    /** Null when it is none (an HTML error page, say). */
    val json: JsonElement? get() = parsed(text)
}

/** The server was not reached: no connection, a timeout, a refused handshake. Never carries the address. */
class Unreachable : IOException("unreachable")

/** A server that answered, but not with success. */
class HTTPStatus(val status: Int) : IOException("http-$status")

/**
 * How sources are asked for, so that tests hand in canned answers. Any status is an answer; only a server that
 * could not be reached throws, as `Unreachable`.
 */
interface HTTPClient {
    suspend fun send(request: HTTPRequest): HTTPResponse
}

/** The JSON object a successful request answers with. */
internal suspend fun HTTPClient.getObject(url: String, patience: Double? = null): JsonObject {
    val r = send(HTTPRequest(url, patience))
    if (!r.ok) throw HTTPStatus(r.status)
    return r.json.obj ?: throw HTTPStatus(200)
}

/** The real network: 10 s to connect and 25 s to read, or as long as the request says. Stops when the caller does. An answer over `MOST` bytes is none. */
class OkHttpHTTP(client: OkHttpClient) : HTTPClient {
    private val usual = client.newBuilder().connectTimeout(10, TimeUnit.SECONDS).readTimeout(25, TimeUnit.SECONDS).callTimeout(60, TimeUnit.SECONDS).build()

    override suspend fun send(request: HTTPRequest): HTTPResponse {
        val http = request.patience?.let { p ->
            val ms = (p * 1000).toLong()
            usual.newBuilder().readTimeout(ms, TimeUnit.MILLISECONDS).callTimeout(ms, TimeUnit.MILLISECONDS).build()
        } ?: usual
        val call = try { http.newCall(Request.Builder().url(request.url).apply { request.post?.let { post(it.toRequestBody("application/json".toMediaType())) } }.build()) } catch (_: IllegalArgumentException) { throw Unreachable() }
        return suspendCancellableCoroutine { waiting ->
            waiting.invokeOnCancellation { call.cancel() }
            call.enqueue(object : Callback {
                override fun onFailure(call: Call, e: IOException) = waiting.resumeWithException(Unreachable())

                override fun onResponse(call: Call, response: Response) {
                    val answer = try { response.use { HTTPResponse(it.code, it.body!!.text(MOST)) } } catch (_: IOException) { null } catch (_: OutOfMemoryError) { null }
                    if (answer != null) waiting.resume(answer) else waiting.resumeWithException(Unreachable())
                }
            })
        }
    }

    internal companion object {
        /** Any addon may answer here; the longest lists of sources stay under a megabyte. */
        const val MOST = 8L * 1024 * 1024
    }
}
