package app.harbor.core.debrid

import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.EpisodeHint
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull

/** lib/debrid/alldebrid.ts. Errors come inside a 200, by name. */
internal class AllDebrid(private val key: String, private val http: DebridHttp, private val pause: DebridPause) : DebridService {
    override val slug = DebridSlug.ad
    private val headers = mapOf("Authorization" to "Bearer $key", "Accept" to "application/json")

    private fun address(path: String) = "https://api.alldebrid.com/v4$path${if ('?' in path) "&" else "?"}agent=Harbor"

    private suspend fun read(r: DebridRequest): JsonElement {
        val a = http.send(r)
        if (a.status == 429) DebridCall.common(429)?.let { throw it }
        val good = a.json["status"].text == "success"
        // The reason also comes with a status of its own, as with a 401.
        if (!good) DebridCall.said(a.json["error"]["code"].text, key)?.let { throw DebridFailure(it, a.status) }
        if (!a.ok) throw DebridFailure("http-${a.status}", a.status)
        if (a.json == null) throw DebridFailure("parse-error", a.status)
        if (!good) throw DebridFailure("ad-error", a.status)
        return a.json["data"] ?: JsonNull
    }

    private suspend fun get(path: String) = read(DebridRequest("GET", address(path), headers))
    private suspend fun post(path: String, magnets: List<String>) = read(DebridRequest.form(address(path), magnets.map { "magnets[]" to it }, headers))

    override suspend fun account(): DebridAccount {
        val u = get("/user")["user"]
        return DebridAccount(slug, u["username"].text, u["email"].text, u["isPremium"].looseBool == true, u["premiumUntil"].looseInt)
    }

    override suspend fun cached(hashes: List<String>): Set<String> = DebridCall.inBatches(hashes, 100) { batch ->
        post("/magnet/instant", batch)["magnets"].list.orEmpty().filter { it["instant"].looseBool == true }.mapNotNull { it["hash"].text?.lowercase() }.toSet()
    }

    private class File(val link: String, val name: String, val size: Double)

    private fun files(j: JsonElement): List<File> = j["links"].list.orEmpty().mapNotNull { l ->
        l["link"].text?.let { File(it, l["filename"].text.orEmpty(), l["size"].looseDouble ?: 0.0) }
    }

    override suspend fun link(hash: String, fileIdx: Int?, episode: EpisodeHint?): DebridLink {
        val made = post("/magnet/upload", listOf(DebridCall.magnet(hash)))["magnets"][0] ?: throw DebridFailure("no-result")
        made["error"].obj?.let { throw DebridFailure(DebridCall.said(it["code"].text, key) ?: "magnet-error") }
        val id = made["id"].text ?: throw DebridFailure("no-result")
        val file = waitFor(id, fileIdx, episode)
        val u = get("/link/unlock?link=${file.link.queryEncoded}")
        val later = u["delayed"].looseInt ?: 0
        return if (later > 0) delayed(later) else linkOf(u)
    }

    private fun linkOf(u: JsonElement) = DebridLink(u["link"].text ?: throw DebridFailure("no-link"), u["filename"].text, u["filesize"].looseDouble)

    private suspend fun waitFor(id: String, fileIdx: Int?, episode: EpisodeHint?): File {
        for (attempt in 0 until 12) {
            val found = get("/magnet/status?id=$id")["magnets"]
            // One or a list, by the account's age; never another torrent's.
            val m = (found.list ?: listOfNotNull(found)).firstOrNull { it["id"].text == id }
            if (m != null) {
                val code = m["statusCode"].looseInt ?: 0
                if (code == READY) return DebridCall.pick(files(m), fileIdx, episode, { it.name }, { it.size })
                if (code in 5..15) throw DebridFailure("status-$code")
                if (attempt >= 3) throw DebridFailure("not-cached")
            }
            pause.wait(1500)
        }
        throw DebridFailure("no-link")
    }

    private suspend fun delayed(id: Long): DebridLink {
        repeat(18) {
            pause.wait(2500)
            val r = get("/link/delayed?id=$id")
            if (r["status"].looseInt == 2L) return linkOf(r)
            if (r["status"].looseInt == 3L) throw DebridFailure("delayed-error")
        }
        throw DebridFailure("timeout")
    }

    override suspend fun library(): List<DebridEntry> {
        DebridLibraryCache.shared.get(slug, key)?.let { return it }
        val out = get("/magnet/status")["magnets"].list.orEmpty().filter { it["statusCode"].looseInt == READY }.map { m ->
            DebridEntry(slug, m["id"].text.orEmpty(), m["hash"].text.orEmpty().lowercase(), m["filename"].text ?: m["filename_original"].text.orEmpty(),
                m["size"].looseDouble, files(m).map { DebridEntry.File(it.link, it.name, it.size) })
        }
        DebridLibraryCache.shared.set(slug, key, out)
        return out
    }

    private companion object { const val READY = 4L }
}
