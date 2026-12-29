package app.harbor.core.debrid

import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.EpisodeHint
import kotlinx.serialization.json.JsonElement

/** lib/debrid/premiumize.ts. The key goes in the address, so no address of it may be logged. */
internal class Premiumize(private val key: String, private val http: DebridHttp) : DebridService {
    override val slug = DebridSlug.pm
    private val headers = mapOf("Accept" to "application/json")

    private fun address(path: String) = "https://www.premiumize.me/api$path${if ('?' in path) "&" else "?"}apikey=${key.queryEncoded}"

    private suspend fun read(r: DebridRequest): JsonElement {
        val a = http.send(r)
        if (a.status == 429) DebridCall.common(429)?.let { throw it }
        if (!a.ok) throw DebridFailure("http-${a.status}", a.status)
        val j = a.json ?: throw DebridFailure("parse-error", a.status)
        if (j["status"].text == "error") {
            val why = j["message"].text.orEmpty().lowercase()
            throw DebridFailure(
                when {
                    "not_logged_in" in why || "invalid api" in why -> "unauthorized"
                    "not_premium" in why || "expired" in why -> "not-premium"
                    "rate" in why -> "rate-limited"
                    else -> "pm-error"
                },
                a.status,
            )
        }
        return j
    }

    private suspend fun get(path: String) = read(DebridRequest("GET", address(path), headers))

    override suspend fun account(): DebridAccount {
        val u = get("/account/info")
        val until = u["premium_until"].looseDouble
        return DebridAccount(slug, u["customer_id"].text, null, until != null && until > System.currentTimeMillis() / 1000.0, until?.toLong())
    }

    override suspend fun cached(hashes: List<String>): Set<String> = DebridCall.inBatches(hashes, 100) { batch ->
        val said = get("/cache/check?" + batch.joinToString("&") { "items%5B%5D=${it.queryEncoded}" })["response"].list.orEmpty()
        batch.zip(said).filter { it.second.bool == true }.map { it.first }.toSet()
    }

    private class File(val path: String, val size: Double, val link: String?, val stream: String?)

    override suspend fun link(hash: String, fileIdx: Int?, episode: EpisodeHint?): DebridLink {
        val r = read(DebridRequest.form(address("/transfer/directdl"), listOf("src" to DebridCall.magnet(hash)), headers))
        val files = r["content"].list.orEmpty().map { f ->
            File(f["path"].text.orEmpty(), f["size"].looseDouble ?: 0.0, f["link"].content, f["stream_link"].content.takeIf { f["transcode_status"].text == "finished" })
        }
        if (files.isEmpty()) throw DebridFailure("not-cached")
        val f = DebridCall.pick(files, fileIdx, episode, { it.path }, { it.size })
        return DebridLink(f.stream ?: f.link ?: throw DebridFailure("no-link"), f.path.split('/').lastOrNull { it.isNotEmpty() }, f.size)
    }

    override suspend fun library(): List<DebridEntry> {
        DebridLibraryCache.shared.get(slug, key)?.let { return it }
        val out = get("/transfer/list")["transfers"].list.orEmpty().filter { it["status"].text in listOf("finished", "seeding") }
            .map { DebridEntry(slug, it["id"].text.orEmpty(), "", it["name"].text.orEmpty()) }
        DebridLibraryCache.shared.set(slug, key, out)
        return out
    }
}
