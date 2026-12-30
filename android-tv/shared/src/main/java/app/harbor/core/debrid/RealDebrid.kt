package app.harbor.core.debrid

import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.EpisodeHint
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull

/** lib/debrid/realdebrid.ts. It has no way to ask what is cached: only the viewer's own library tells. */
internal class RealDebrid(private val key: String, private val http: DebridHttp, private val pause: DebridPause) : DebridService {
    override val slug = DebridSlug.rd
    private val headers = mapOf("Authorization" to "Bearer $key", "Accept" to "application/json")

    private suspend fun read(r: DebridRequest): JsonElement {
        val a = http.send(r)
        if (a.status == 401 || a.status == 403) throw DebridFailure(if (DebridCall.saysUnpaid(a.json["error"].text)) "not-premium" else "unauthorized", a.status)
        DebridCall.common(a.status)?.let { throw it }
        if (a.status == 509) throw DebridFailure("traffic-limit", 509)
        if (a.status == 204) return JsonNull
        if (!a.ok) throw DebridFailure(DebridCall.said(a.json["error"].text, key) ?: "http-${a.status}", a.status)
        return a.json ?: throw DebridFailure("parse-error", a.status)
    }

    private suspend fun get(path: String) = read(DebridRequest("GET", BASE + path, headers))
    private suspend fun post(path: String, vararg fields: Pair<String, String>) = read(DebridRequest.form(BASE + path, fields.toList(), headers))

    /** Takes a torrent added only to be looked at off the account again, also when nobody waits for it any more. */
    private suspend fun drop(id: String) = withContext(NonCancellable) {
        try { http.send(DebridRequest("DELETE", "$BASE/torrents/delete/$id", headers)) } catch (_: DebridFailure) {}
    }

    override suspend fun account(): DebridAccount {
        val u = get("/user")
        return DebridAccount(slug, u["username"].text, u["email"].text, (u["premium"].looseDouble ?: 0.0) > 0, DebridCall.seconds(u["expiration"].text))
    }

    override suspend fun cached(hashes: List<String>): Set<String> = emptySet()

    private class File(val id: Long, val path: String, val bytes: Double, val selected: Boolean)

    private fun files(j: JsonElement): List<File> = j["files"].list.orEmpty().mapNotNull { f ->
        f["id"].looseInt?.let { File(it, f["path"].text.orEmpty(), f["bytes"].looseDouble ?: 0.0, f["selected"].looseInt == 1L) }
    }

    override suspend fun link(hash: String, fileIdx: Int?, episode: EpisodeHint?): DebridLink {
        val id = post("/torrents/addMagnet", "magnet" to DebridCall.magnet(hash))["id"].text ?: throw DebridFailure("no-id")
        try {
            val info = waitFor(id, fileIdx, episode)
            val links = info["links"].list.orEmpty().mapNotNull { it.text }
            if (links.isEmpty()) throw DebridFailure("no-link")
            val files = files(info)
            val at = linkIndex(files, wanted(files, fileIdx, episode), links.size) ?: throw DebridFailure("exact-file-unavailable")
            val u = post("/unrestrict/link", "link" to links[at])
            return DebridLink(u["download"].text ?: throw DebridFailure("no-link"), u["filename"].text, u["filesize"].looseDouble)
        } catch (e: CancellationException) {
            drop(id)
            throw e
        }
    }

    /** The torrent once it is here. What isn't held already is taken off the account again. */
    private suspend fun waitFor(id: String, fileIdx: Int?, episode: EpisodeHint?): JsonElement {
        suspend fun give(code: String): Nothing { drop(id); throw DebridFailure(code) }
        var selected = false
        repeat(18) {
            val info = get("/torrents/info/$id")
            when (val status = info["status"].text.orEmpty()) {
                "downloaded" -> return info
                "magnet_error" -> give("magnet-error")
                "downloading", "queued" -> give("not-cached")
                "error", "virus", "dead" -> give(status)
                "magnet_conversion", "waiting_files_selection" -> if (!selected) {
                    val files = files(info)
                    val ids = try { choice(files, wanted(files, fileIdx, episode)) } catch (f: DebridFailure) { give(f.code) }
                    if (ids.isEmpty()) give("no-video-file")
                    post("/torrents/selectFiles/$id", "files" to ids.joinToString(","))
                    selected = true
                }
            }
            pause.wait(600)
        }
        give("timeout")
    }

    /** The file's place in the torrent: the episode's own, else as the addon said it. */
    private fun wanted(files: List<File>, fileIdx: Int?, episode: EpisodeHint?): Int? =
        if (episode?.season == null || episode.episode == null) fileIdx else files.indexOf(DebridCall.pick(files, fileIdx, episode, { it.path }, { it.bytes }))

    private fun choice(files: List<File>, at: Int?): List<Long> {
        if (at != null && at in files.indices) return listOf(files[at].id)
        return files.filter { DebridCall.isFilm(it.path) }.ifEmpty { files }.map { it.id }
    }

    /** Links come one for each selected file, in order. */
    private fun linkIndex(files: List<File>, at: Int?, links: Int): Int? {
        if (at == null) return 0
        val file = files.getOrNull(at) ?: return null
        return files.filter { it.selected }.indexOfFirst { it.id == file.id }.takeIf { it in 0 until links }
    }

    override suspend fun library(): List<DebridEntry> {
        DebridLibraryCache.shared.get(slug, key)?.let { return it }
        val all = mutableListOf<JsonElement>()
        for (page in 1..5) {
            val list = try {
                get("/torrents?limit=100&page=$page").list.orEmpty()
            } catch (f: DebridFailure) {
                if (page == 1) throw f
                break
            }
            all += list
            if (list.size < 100) break
        }
        val out = all.filter { it["status"].text == "downloaded" }.map {
            DebridEntry(slug, it["id"].text.orEmpty(), it["hash"].text.orEmpty().lowercase(), it["filename"].text.orEmpty(), it["bytes"].looseDouble)
        }
        DebridLibraryCache.shared.set(slug, key, out)
        return out
    }

    private companion object { const val BASE = "https://api.real-debrid.com/rest/1.0" }
}
