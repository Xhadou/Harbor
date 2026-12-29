package app.harbor.core.debrid

import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.EpisodeHint
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull

/** lib/debrid/debridlink.ts. */
internal class DebridLinkService(private val key: String, private val http: DebridHttp, private val pause: DebridPause) : DebridService {
    override val slug = DebridSlug.dl
    private val headers = mapOf("Authorization" to "Bearer $key", "Accept" to "application/json")

    private suspend fun read(r: DebridRequest): JsonElement {
        val a = http.send(r)
        val unpaid = DebridCall.saysUnpaid(a.json["error"].text ?: a.json["message"].text)
        if (a.status == 401 || a.status == 403) throw DebridFailure(if (unpaid) "not-premium" else "unauthorized", a.status)
        DebridCall.common(a.status)?.let { throw it }
        if (a.status == 204) return JsonNull
        if (!a.ok) throw DebridFailure(if (unpaid) "not-premium" else DebridCall.said(a.json["error"].text, key) ?: "http-${a.status}", a.status)
        val j = a.json ?: throw DebridFailure("parse-error", a.status)
        return j["value"] ?: JsonNull
    }

    private suspend fun get(path: String) = read(DebridRequest("GET", BASE + path, headers))

    override suspend fun account(): DebridAccount {
        val u = get("/account/infos")
        val left = u["premiumLeft"].looseInt
        return DebridAccount(slug, u["username"].text, u["email"].text, (u["accountType"].looseInt ?: 0) > 0 || (left ?: 0) > 0, left?.let { System.currentTimeMillis() / 1000 + it })
    }

    override suspend fun cached(hashes: List<String>): Set<String> = DebridCall.inBatches(hashes, 20) { batch ->
        val o = get("/seedbox/cached?url=${batch.joinToString(",").queryEncoded}")
        batch.filter { o[it].obj != null || o[it].list != null }.toSet()
    }

    private class File(val id: String, val name: String, val size: Double, val link: String?)

    private class Box(val id: String, val json: JsonElement) {
        val ready = json["status"].looseInt == 6L || json["downloadPercent"].looseDouble == 100.0
        val failed = json["status"].looseInt == 100L
        val files = json["files"].list.orEmpty().map { File(it["id"].text.orEmpty(), it["name"].text.orEmpty(), it["size"].looseDouble ?: 0.0, it["downloadUrl"].content) }
    }

    private fun box(j: JsonElement): Box? = j["id"].text?.let { Box(it, j) }

    /** Takes a torrent that isn't held already off the account again, also when nobody waits for it any more. */
    private suspend fun drop(id: String) = withContext(NonCancellable) {
        try { http.send(DebridRequest("DELETE", "$BASE/seedbox/$id/remove", headers)) } catch (_: DebridFailure) {}
    }

    override suspend fun link(hash: String, fileIdx: Int?, episode: EpisodeHint?): DebridLink {
        val made = read(DebridRequest.form("$BASE/seedbox/add", listOf("url" to DebridCall.magnet(hash), "async" to "true"), headers))
        val id = made["id"].text ?: throw DebridFailure("no-id")
        try {
            repeat(24) {
                val found = get("/seedbox/list?ids=${id.queryEncoded}")
                val box = box(found[0] ?: found)
                if (box?.ready == true) {
                    val f = DebridCall.pick(box.files, fileIdx, episode, { it.name }, { it.size })
                    return DebridLink(f.link ?: throw DebridFailure("no-link"), f.name, f.size)
                }
                if (box?.failed == true) { drop(id); throw DebridFailure("error") }
                pause.wait(800)
            }
        } catch (e: CancellationException) {
            drop(id)
            throw e
        }
        drop(id)
        throw DebridFailure("not-cached")
    }

    override suspend fun library(): List<DebridEntry> {
        DebridLibraryCache.shared.get(slug, key)?.let { return it }
        val all = mutableListOf<Box>()
        for (page in 0 until 5) {
            val list = try {
                get("/seedbox/list?perPage=50&page=$page").list ?: break
            } catch (f: DebridFailure) {
                // The Mac takes a refused first page for an empty library: a wrong key would never be told.
                if (page == 0) throw f
                break
            }
            all += list.mapNotNull(::box)
            if (list.size < 50) break
        }
        val out = all.filter { it.ready }.map { b ->
            DebridEntry(slug, b.id, b.json["hashString"].text.orEmpty().lowercase(), b.json["name"].text.orEmpty(), b.json["totalSize"].looseDouble,
                b.files.map { DebridEntry.File(it.id, it.name, it.size) })
        }.filter { it.hash.isNotEmpty() }
        DebridLibraryCache.shared.set(slug, key, out)
        return out
    }

    private companion object { const val BASE = "https://debrid-link.com/api/v2" }
}
