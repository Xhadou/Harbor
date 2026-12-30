package app.harbor.tv

import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.Interceptor
import okhttp3.Response

/**
 * Pictures by IMDb id come from metahub; where it doesn't give one, Harbor's service is asked for it once.
 * Goes first in the client the picture loader uses, which then keeps what comes under the address it asked for.
 */
class ArtFallback(
    private val titles: TitleService = TitleService.shared,
    private val base: String = "$HARBOR_SERVICE/titles",
) : Interceptor {
    /** What the service has no picture for either: not asked again until the app starts anew. */
    private val none = ConcurrentHashMap.newKeySet<String>()

    override fun intercept(chain: Interceptor.Chain): Response {
        val asked = chain.request()
        val art = artOf(asked.url) ?: return chain.proceed(asked)
        val first = try {
            chain.proceed(asked)
        } catch (e: IOException) {
            if (chain.call().isCanceled() || !wanted(art)) throw e
            null
        }
        if (first != null && (first.isSuccessful || !wanted(art))) return first
        first?.close()
        return chain.proceed(asked.newBuilder().url("$base/art/$art".toHttpUrl()).build()).also { if (it.code == 404) none += art }
    }

    private fun wanted(art: String) = art !in none && !titles.resting

    companion object {
        private val KINDS = setOf("poster", "background", "logo")
        private val IMDB = Regex("""tt\d+""")

        /** "poster/tt0111161" of `…/poster/medium/tt0111161/img`; null for every other picture. */
        internal fun artOf(url: HttpUrl): String? {
            val (kind, _, id, end) = url.pathSegments.takeIf { url.host == "images.metahub.space" && it.size == 4 } ?: return null
            return if (kind in KINDS && end == "img" && IMDB.matches(id)) "$kind/$id" else null
        }
    }
}
