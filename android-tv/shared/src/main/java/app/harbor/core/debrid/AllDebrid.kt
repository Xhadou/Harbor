package app.harbor.core.debrid

import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.EpisodeHint
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull

/** lib/debrid/alldebrid.ts. Errors come inside a 200, by name. */
internal class AllDebrid(private val key: String, private val http: DebridHttp, private val pause: DebridPause) : DebridService {
    override val slug = DebridSlug.ad
    private val headers = mapOf("Authorization" to "Bearer $key", "Accept" to "application/json")

    private fun address(path: String, version: String = "v4") = "https://api.alldebrid.com/$version$path${if ('?' in path) "&" else "?"}agent=Harbor"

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

    /** How the account's torrents stand, or one of them. One or a list, by the account's age. */
    private suspend fun status(id: String? = null): List<JsonElement> {
        val found = read(DebridRequest.form(address("/magnet/status", "v4.1"), listOfNotNull(id?.let { "id" to it }), headers))["magnets"]
        return found.list ?: listOfNotNull(found)
    }

    override suspend fun account(): DebridAccount {
        val u = get("/user")["user"]
        return DebridAccount(slug, u["username"].text, u["email"].text, u["isPremium"].looseBool == true, u["premiumUntil"].looseInt)
    }

    override suspend fun cached(hashes: List<String>): Set<String> = DebridCall.inBatches(hashes, 100) { batch ->
        post("/magnet/instant", batch)["magnets"].list.orEmpty().filter { it["instant"].looseBool == true }.mapNotNull { it["hash"].text?.lowercase() }.toSet()
    }

    private class File(val link: String, val name: String, val size: Double)

    /** The files of a torrent's folders (`n` name, `s` size, `l` link, `e` what a folder holds), in their order. */
    private fun files(tree: JsonElement?): List<File> = tree.list.orEmpty().flatMap { f ->
        if (f["e"].list != null) files(f["e"]) else listOfNotNull(f["l"].text?.let { File(it, f["n"].text.orEmpty(), f["s"].looseDouble ?: 0.0) })
    }

    /** What each of these torrents holds, by its id: the list of all of them doesn't say. */
    private suspend fun filesOf(ids: List<String>): Map<String, List<File>> = buildMap {
        for (some in ids.chunked(100)) {
            for (m in read(DebridRequest.form(address("/magnet/files"), some.map { "id[]" to it }, headers))["magnets"].list.orEmpty()) {
                if (ids.size == 1) refused(m)?.let { throw it }
                m["id"].text?.let { put(it, files(m["files"])) }
            }
        }
    }

    /** Why this one torrent is refused. */
    private fun refused(magnet: JsonElement): DebridFailure? = magnet["error"].obj?.let { DebridFailure(DebridCall.said(it["code"].text, key) ?: "magnet-error") }

    override suspend fun link(hash: String, fileIdx: Int?, episode: EpisodeHint?): DebridLink {
        val made = post("/magnet/upload", listOf(DebridCall.magnet(hash)))["magnets"][0] ?: throw DebridFailure("no-result")
        refused(made)?.let { throw it }
        val id = made["id"].text ?: throw DebridFailure("no-result")
        val file = waitFor(id, fileIdx, episode)
        val u = get("/link/unlock?link=${file.link.queryEncoded}")
        val later = u["delayed"].looseInt ?: 0
        return if (later > 0) delayed(later) else linkOf(u)
    }

    private fun linkOf(u: JsonElement) = DebridLink(u["link"].text ?: throw DebridFailure("no-link"), u["filename"].text, u["filesize"].looseDouble)

    private suspend fun waitFor(id: String, fileIdx: Int?, episode: EpisodeHint?): File {
        for (attempt in 0 until 12) {
            // Never another torrent's.
            val m = status(id).firstOrNull { it["id"].text == id }
            if (m != null) {
                val code = m["statusCode"].looseInt ?: 0
                if (code == READY) {
                    val files = if (m["files"].list != null) files(m["files"]) else filesOf(listOf(id))[id].orEmpty()
                    return DebridCall.pick(files, fileIdx, episode, { it.name }, { it.size })
                }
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
        val ready = status().filter { it["statusCode"].looseInt == READY }
        val held = filesOf(ready.mapNotNull { it["id"].text })
        val out = ready.map { m ->
            val id = m["id"].text.orEmpty()
            DebridEntry(slug, id, m["hash"].text.orEmpty().lowercase(), m["filename"].text ?: m["filename_original"].text.orEmpty(),
                m["size"].looseDouble, held[id].orEmpty().map { DebridEntry.File(it.link, it.name, it.size) })
        }
        DebridLibraryCache.shared.set(slug, key, out)
        return out
    }

    private companion object { const val READY = 4L }
}
