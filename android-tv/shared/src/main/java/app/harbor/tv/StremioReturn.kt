package app.harbor.tv

import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketException
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/**
 * Stremio's own sign-in page, for accounts made with Facebook or Apple, and the request it sends
 * the browser back with (stremio-auth.ts, stremio_auth.rs).
 */
object StremioReturn {
    const val REGISTER = "https://www.stremio.com/register"

    fun page(port: Int): String = "https://www.stremio.com/login".toHttpUrl().newBuilder()
        .addQueryParameter("appName", "Harbor").addQueryParameter("appCallback", "http://127.0.0.1:$port/cb").build().toString()

    sealed interface Request {
        /** Plain, so that no log shows the key. */
        class Key(val key: String) : Request
        /** It came back, but with nothing to sign in with. */
        data object Empty : Request
        /** Something else the browser asked for. */
        data object Other : Request
    }

    /** What the first line of an HTTP request brings. */
    fun read(head: String): Request {
        val words = head.lineSequence().first().split(' ').filter { it.isNotEmpty() }
        if (words.size < 2 || words[0] != "GET" || !words[1].startsWith("/")) return Request.Other
        // A plus stands for itself here, as it does on the Mac.
        val url = "http://127.0.0.1${words[1].replace("+", "%2B")}".toHttpUrlOrNull()?.takeIf { it.encodedPath == "/cb" } ?: return Request.Other
        return listOf("key", "authKey").firstNotNullOfOrNull { url.queryParameter(it)?.trim()?.takeIf(String::isNotEmpty) }?.let(Request::Key) ?: Request.Empty
    }

    /** The page the browser is left on. */
    fun answer(r: Request): String {
        val words = when (r) {
            is Request.Key -> "<h1>You're signed in</h1><p>You can close this tab and head back to Harbor.</p>"
            Request.Empty -> "<p>No sign-in key came through. Return to Harbor and try again.</p>"
            Request.Other -> ""
        }
        val style = "body{margin:0;height:100vh;display:flex;align-items:center;justify-content:center;font-family:system-ui,sans-serif;background:#0b0b0d;color:#f5f5f7}div{text-align:center;max-width:380px;padding:32px}h1{font-size:21px;margin:0 0 10px;font-weight:600}p{color:#a1a1a6;font-size:14px;line-height:1.55;margin:0}"
        val body = "<!doctype html><html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width\"><title>Harbor</title><style>$style</style></head><body><div>$words</div></body></html>"
        return "HTTP/1.1 ${if (r == Request.Other) "404 Not Found" else "200 OK"}\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: ${body.toByteArray().size}\r\n" +
            "Cache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n$body"
    }
}

/**
 * Waits on this device for the browser to come back from Stremio's sign-in page with the account's key.
 * It listens to this device alone, and only while the page is open.
 */
object StremioBrowser {
    class Failed(val tookTooLong: Boolean) : Exception(if (tookTooLong) "took too long" else "could not listen")

    /** `open` shows the page it is given in a browser. Calling this off ends the waiting. */
    suspend fun key(limitMs: Long = 300_000, open: suspend (String) -> Unit): String {
        val server = withContext(Dispatchers.IO) { runCatching { ServerSocket(0, 8, InetAddress.getByAddress(byteArrayOf(127, 0, 0, 1))) }.getOrNull() } ?: throw Failed(false)
        return server.use {
            coroutineScope {
                val found = CompletableDeferred<String>()
                val callers = ConcurrentHashMap.newKeySet<Socket>()
                val listening = listen(server, callers, found)
                try {
                    open(StremioReturn.page(server.localPort))
                    withTimeout(limitMs) { found.await() }
                } catch (e: TimeoutCancellationException) {
                    throw Failed(true)
                } finally {
                    // A thread waiting for a request is let go only by this; browsers open connections they never use.
                    server.close()
                    callers.forEach { runCatching { it.close() } }
                    listening.cancel()
                }
            }
        }
    }

    private fun CoroutineScope.listen(server: ServerSocket, callers: MutableSet<Socket>, found: CompletableDeferred<String>): Job = launch(Dispatchers.IO) {
        while (true) {
            val c = try { server.accept() } catch (e: SocketException) { return@launch }
            callers += c
            if (server.isClosed) c.close()
            launch {
                runCatching {
                    c.use {
                        c.soTimeout = 10_000
                        val said = ByteArray(16_384)
                        val asked = StremioReturn.read(String(said, 0, maxOf(0, c.getInputStream().read(said))))
                        c.getOutputStream().run { write(StremioReturn.answer(asked).toByteArray()); flush() }
                        if (asked is StremioReturn.Request.Key) found.complete(asked.key)
                    }
                }
                callers -= c
            }
        }
    }
}
