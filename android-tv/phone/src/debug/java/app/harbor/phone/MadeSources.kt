package app.harbor.phone

import app.harbor.core.picker.Addon
import app.harbor.core.picker.HTTPClient
import app.harbor.core.picker.HTTPRequest
import app.harbor.core.picker.HTTPResponse
import app.harbor.core.picker.PlayableHere
import app.harbor.core.picker.Unreachable
import app.harbor.phone.base.AutoPick
import app.harbor.phone.base.SourcesRequest
import app.harbor.phone.sources.SourceCenter
import app.harbor.phone.sources.SourceHost
import app.harbor.tv.Meta
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay

/** Two hundred sources of a film nobody made, for the gallery: `sources`, `sources-looking`, `sources-none`, `sources-failed`, `sources-nobody`. */
internal class MadeSources(private val page: String) : SourceHost(), HTTPClient {
    private val names = listOf("Lantern", "Ember", "Quiet Harbour")
    override val addons = if (page == "sources-nobody") emptyList() else names.map { Addon("https://${it.replace(" ", "").lowercase()}.example", it, listOf(Addon.Resource("stream", null, null)), it) }

    fun center(scope: CoroutineScope) = SourceCenter(this, scope, this, here = PlayableHere.fromDevice())
    fun request(title: Meta) = SourcesRequest(title, title.id, auto = if (page == "sources-looking") AutoPick(best = true) else null)

    override suspend fun send(request: HTTPRequest): HTTPResponse {
        val at = names.indexOfFirst { it.replace(" ", "").lowercase() in request.url }
        delay(if (page == "sources-looking") 60_000 else 400L + at * 900)
        if (page == "sources-failed" || (page == "sources" && at == 2)) throw Unreachable()
        if (page == "sources-none" || at < 0) return HTTPResponse(200, """{"streams":[]}""")
        val kinds = listOf("2160p REMUX DV HDR TrueHD Atmos", "2160p WEB-DL HDR10 DDP5.1", "1080p BluRay x265 DTS", "1080p WEB-DL x264 AAC", "720p HDTV x264", "2160p WEB-DL AV1 Opus")
        val list = (0 until 100).joinToString(",") { i ->
            val said = "The.Glass.Harbour.2011.${kinds[i % kinds.size].replace(' ', '.')}-GROUP$i"
            """{"name":"${names[at]}","title":"$said\n${(i * 7 % 60) + 1}.${i % 10} GB","url":"https://example.com/$at/$i.mkv"}"""
        }
        return HTTPResponse(200, """{"streams":[$list]}""")
    }
}
