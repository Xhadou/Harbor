package app.harbor.tv

import java.io.IOException
import java.util.concurrent.TimeUnit
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.Interceptor
import okhttp3.Request
import okhttp3.Response

/**
 * Harbor's service has a second address near whoever asks (service/pages/forward.ts), which keeps what
 * the service says to everybody alike. Requests for that go there first, and to the service itself where
 * the near address hasn't got it. Nothing else does: accounts, sync, friends and whatever was typed stay
 * between the app and the service. As the Mac's NearDoor.swift.
 */
internal class NearDoor(far: String = HARBOR_SERVICE, near: String = HARBOR_TITLES, private val now: () -> Long = System::currentTimeMillis) : Interceptor {
    private val far: HttpUrl = far.toHttpUrl()
    private val near: HttpUrl = near.toHttpUrl()
    @Volatile private var restsUntil = Long.MIN_VALUE

    /** The same request at the near address; null for one that has no business there. */
    fun request(r: Request): Request? {
        val url = r.url
        if (r.method != "GET" || url.scheme != far.scheme || url.host != far.host || url.port != far.port || url.username.isNotEmpty() || url.password.isNotEmpty()) return null
        if (r.headers.names().any { !it.equals("Accept", ignoreCase = true) }) return null
        if (!ROUTES.matches(url.encodedPath + (url.encodedQuery?.let { "?$it" } ?: ""))) return null
        return r.newBuilder().url(url.newBuilder().scheme(near.scheme).host(near.host).port(near.port).build()).build()
    }

    override fun intercept(chain: Interceptor.Chain): Response {
        val r = chain.request()
        val first = (if (now() >= restsUntil) request(r) else null) ?: return chain.proceed(r)
        // TheTVDB's own answers can take the service a while.
        val patience = if (r.url.encodedPath.startsWith("/api/tvdb/")) 6 else 3
        try {
            // Whatever comes in JSON is the service's own word, and would be the same at its other address.
            val said = chain.withConnectTimeout(3, TimeUnit.SECONDS).withReadTimeout(patience, TimeUnit.SECONDS).proceed(first)
            if (said.isJson) return said
            said.close()
        } catch (e: IOException) {
            if (chain.call().isCanceled()) throw e
        }
        return chain.proceed(r).also { if (it.isJson) restsUntil = now() + 10 * 60_000L }
    }

    private val Response.isJson get() = header("Content-Type")?.contains("json", ignoreCase = true) == true

    private companion object {
        /** What the near address passes on. `/titles/` has a way of its own (TitleService). */
        val ROUTES = Regex(
            listOf(
                """/rank/[a-z0-9-]{1,40}\.json""",
                """/api/imdb/(title|episodes|parental)/tt\d{1,10}""",
                """/api/tvdb/v4/search/remoteid/[A-Za-z0-9_]{1,20}""",
                """/api/tvdb/v4/series/\d{1,9}/extended(\?short=true)?""",
                """/api/tvdb/v4/(movies|seasons|lists)/\d{1,9}/extended""",
                """/api/tvdb/v4/series/\d{1,9}/episodes/[a-z]{2,20}(/[a-z]{2,3})?(\?page=\d{1,2})?""",
                """/api/tvdb/v4/seasons/\d{1,9}/translations/[a-z]{2,3}""",
            ).joinToString("|"),
        )
    }
}
