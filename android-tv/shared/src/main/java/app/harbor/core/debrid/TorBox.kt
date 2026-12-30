package app.harbor.core.debrid

import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.EpisodeHint
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** lib/debrid/torbox.ts, the only one of the five Harbor can tell to fetch a torrent. */
internal class TorBox(private val key: String, private val http: DebridHttp, private val pause: DebridPause) : DebridService {
    override val slug = DebridSlug.tb
    override val queues get() = true
    private val headers = mapOf("Authorization" to "Bearer $key", "Accept" to "application/json")

    /** The torrents asked for before, by hash, so they aren't looked up again. */
    private val known = ConcurrentHashMap<String, Long>()

    private suspend fun read(r: DebridRequest): JsonElement {
        val a = http.send(r)
        if (a.status == 401 || a.status == 403) throw DebridFailure("unauthorized", a.status)
        if (a.status == 402 || a.status == 429) DebridCall.common(a.status)?.let { throw it }
        if (!a.ok) throw DebridFailure(DebridCall.said(a.json["detail"].text ?: a.json["error"].text, key) ?: "http-${a.status}", a.status)
        val j = a.json ?: throw DebridFailure("parse-error", a.status)
        return j["data"] ?: JsonNull
    }

    private suspend fun get(path: String) = read(DebridRequest("GET", BASE + path, headers))

    override suspend fun account(): DebridAccount {
        val u = get("/user/me")
        return DebridAccount(slug, u["customer"].text ?: u["email"].text, u["email"].text, (u["plan"].looseInt ?: 0) > 0, DebridCall.seconds(u["premium_expires_at"].text))
    }

    override suspend fun cached(hashes: List<String>): Set<String> = DebridCall.inBatches(hashes, 25) { batch ->
        val query = (batch.map { "hash" to it } + listOf("format" to "object", "list_files" to "false")).joinToString("&") { (k, v) -> "$k=${v.queryEncoded}" }
        val data = get("/torrents/checkcached?$query")
        val held = data.obj?.filterValues { it !is JsonNull && it.bool != false }?.map { (k, v) -> v["hash"].text ?: k }
            ?: data.list.orEmpty().mapNotNull { it["hash"].text }
        held.map { it.lowercase() }.toSet() intersect batch.toSet()
    }

    // The account's torrents

    private class File(val id: Long, val name: String?, val short: String?, val size: Double)

    private class Torrent(val id: Long, j: JsonElement) {
        val hash = j["hash"].text.orEmpty().lowercase()
        val name = j["name"].text.orEmpty()
        val size = j["size"].looseDouble
        val progress = j["progress"].looseDouble ?: 0.0
        val state = j["download_state"].text.orEmpty()
        val ready = j["download_finished"].looseBool == true || j["download_present"].looseBool == true
        val files = j["files"].list.orEmpty().mapNotNull { f ->
            f["id"].looseInt?.let { File(it, f["name"].text, f["short_name"].text, f["size"].looseDouble ?: 0.0) }
        }

        /** 2: here, 0: will never be, 1: on its way. */
        val rank = if (ready) 2 else if (state == "error" || state == "stalled") 0 else 1
    }

    private fun torrent(j: JsonElement): Torrent? = j["id"].looseInt?.let { Torrent(it, j) }

    private suspend fun list(): List<Torrent> = get("/torrents/mylist?bypass_cache=true").list.orEmpty().mapNotNull(::torrent)

    /** The best of the account's copies; more of the same are taken off it. */
    private suspend fun have(hash: String): Torrent? {
        val all = try { list() } catch (_: DebridFailure) { return null }
        val same = all.filter { it.hash == hash }.sortedWith(compareByDescending<Torrent> { it.rank }.thenByDescending { it.progress }.thenBy { it.id })
        val best = same.firstOrNull() ?: return null
        val gone = if (best.rank == 0) same else same.drop(1)
        if (gone.isNotEmpty()) DebridCall.afterwards.launch { remove(gone.map { it.id }) }
        return best.takeIf { it.rank != 0 }
    }

    private suspend fun remove(ids: List<Long>) {
        for (id in ids.take(15)) {
            val body = buildJsonObject { put("torrent_id", id); put("operation", "delete") }
            try { http.send(DebridRequest.json("$BASE/torrents/controltorrent", body, headers)) } catch (_: DebridFailure) {}
        }
        DebridLibraryCache.shared.forget(slug, key)
    }

    private suspend fun add(hash: String, queued: Boolean): Long {
        val fields = listOf("magnet" to DebridCall.magnet(hash), "allow_zip" to "false", "as_queued" to "$queued")
        val made = read(DebridRequest.form("$BASE/torrents/createtorrent", fields, headers))
        val id = made["torrent_id"].looseInt ?: made["queued_id"].looseInt ?: throw DebridFailure("no-id")
        known[hash] = id
        return id
    }

    override suspend fun link(hash: String, fileIdx: Int?, episode: EpisodeHint?): DebridLink {
        val own = hash.lowercase()
        val before = known[own] ?: have(own)?.id?.also { known[own] = it }
        if (before != null) {
            try {
                return finish(before, fileIdx, episode, mayBeGone = true)
            } catch (f: DebridFailure) {
                if (f.code != "missing") throw f
                known.remove(own)
            }
        }
        return finish(add(own, queued = false), fileIdx, episode, mayBeGone = false)
    }

    private suspend fun finish(id: Long, fileIdx: Int?, episode: EpisodeHint?, mayBeGone: Boolean): DebridLink {
        for (attempt in 0 until 30) {
            val t = torrent(get("/torrents/mylist?id=$id&bypass_cache=true"))
            if (t == null) {
                if (mayBeGone && attempt >= 1) throw DebridFailure("missing")
            } else if (t.ready) {
                val f = DebridCall.pick(t.files, fileIdx, episode, { it.name ?: it.short.orEmpty() }, { it.size })
                val url = get("/torrents/requestdl?token=${key.queryEncoded}&torrent_id=$id&file_id=${f.id}&zip_link=false").string
                if (url.isNullOrEmpty()) throw DebridFailure("no-link")
                return DebridLink(url, f.name, f.size)
            } else if (t.rank == 0) {
                throw DebridFailure(t.state)
            }
            pause.wait(1000)
        }
        throw DebridFailure("still-downloading")
    }

    override suspend fun queue(hash: String) {
        val own = hash.lowercase()
        have(own)?.let { known[own] = it.id; return }
        add(own, queued = true)
        DebridLibraryCache.shared.forget(slug, key)
    }

    override suspend fun library(): List<DebridEntry> {
        DebridLibraryCache.shared.get(slug, key)?.let { return it }
        val out = list().filter { it.ready }.map { t ->
            DebridEntry(slug, "${t.id}", t.hash, t.name, t.size, t.files.map { DebridEntry.File("${it.id}", it.short ?: it.name.orEmpty(), it.size) })
        }
        DebridLibraryCache.shared.set(slug, key, out)
        return out
    }

    private companion object { const val BASE = "https://api.torbox.app/v1/api" }
}
