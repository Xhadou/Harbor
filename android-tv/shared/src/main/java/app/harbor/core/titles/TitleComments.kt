package app.harbor.core.titles

import app.harbor.tv.isoMs
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** One comment on a title. */
data class TitleComment(
    val id: Int,
    val name: String,
    val picture: String? = null,
    val text: CommentText,
    val spoiler: Boolean = false,
    val likes: Int = 0,
    val liked: Boolean = false,
    val replies: Int = 0,
    val at: Long = 0,
    /** Half stars, one to ten. */
    val stars: Int? = null,
    val mine: Boolean = false,
)

enum class CommentOrder { likes, newest, oldest }

/** Why something didn't get there, in the service's own words where it gave any. */
class CommentFailure(val said: String? = null) : Exception(said)

/** A call to Trakt's API; `path` begins with a slash. Signed in where the profile is. */
typealias TraktSend = suspend (method: String, path: String, body: String?) -> HttpReply?

/** Trakt's comments on a film, a show or one episode of it. Not for an anime, which Trakt files differently. */
class TraktComments(
    private val send: TraktSend,
    private val ids: TrackedIds,
    private val episode: SeasonEpisode? = null,
    /** The signed-in name, or null. */
    val me: String? = null,
) {
    private val place: String
        get() {
            val id = ids.imdb ?: "tmdb:${ids.tmdb ?: 0}"
            val e = episode ?: return if (ids.isMovie) "/movies/$id" else "/shows/$id"
            return "/shows/$id/seasons/${e.season}/episodes/${e.episode}"
        }

    /** Its page on trakt.tv. */
    val link: String
        get() {
            val id = ids.tmdb?.let { "tmdb:$it" } ?: ids.imdb.orEmpty()
            val there = episode?.let { "shows/$id/seasons/${it.season}/episodes/${it.episode}" } ?: "${if (ids.isMovie) "movies" else "shows"}/$id"
            return "https://app.trakt.tv/$there?mode=media"
        }

    suspend fun list(order: CommentOrder, page: Int): List<TitleComment> = list(order.name, page, PAGE)

    suspend fun list(sort: String, page: Int, size: Int): List<TitleComment> = read("$place/comments/$sort?extended=images&page=$page&limit=$size")

    suspend fun replies(id: Int): List<TitleComment> = read("/comments/$id/replies?extended=images")

    private suspend fun read(path: String): List<TitleComment> {
        val r = send("GET", path, null)
        val list = r?.takeIf { it.ok }?.json as? JsonArray ?: throw CommentFailure()
        return list.mapNotNull { comment(it, me) }
    }

    /** An episode goes by a number of its own: with the show's, the words would land on something else. */
    private suspend fun subject(): Pair<String, JsonObject> {
        if (episode == null) return (if (ids.isMovie) "movie" else "show") to (ids.trakt ?: JsonObject(emptyMap()))
        val own = send("GET", place, null)?.takeIf { it.ok }?.json["ids"]["trakt"].int ?: throw CommentFailure()
        return "episode" to buildJsonObject { put("trakt", own) }
    }

    private fun JsonObjectBuilder.subject(s: Pair<String, JsonObject>) = put(s.first, buildJsonObject { put("ids", s.second) })

    suspend fun write(words: String, spoiler: Boolean): TitleComment {
        val s = subject()
        val body = buildJsonObject {
            put("comment", words)
            put("spoiler", spoiler)
            put("review", false)
            put("share", false)
            subject(s)
        }
        val r = send("POST", "/comments?extended=images", body.toString())
        val c = r?.takeIf { it.ok }?.json?.let { comment(it, me) } ?: throw CommentFailure(r?.let { reason(it) })
        return c.copy(mine = true)
    }

    suspend fun like(id: Int, on: Boolean) = did(if (on) "POST" else "DELETE", "/comments/$id/like")

    suspend fun remove(id: Int) = did("DELETE", "/comments/$id")

    private suspend fun did(method: String, path: String, body: String? = null) {
        if (send(method, path, body)?.ok != true) throw CommentFailure()
    }

    private val bucket: String get() = if (episode != null) "episodes" else if (ids.isMovie) "movies" else "shows"

    /** The viewer's own, one to ten, or null without one. Trakt has only the whole list to give. */
    suspend fun rating(): Int? {
        val list = send("GET", "/sync/ratings/$bucket", null)?.takeIf { it.ok }?.json as? JsonArray ?: throw CommentFailure()
        return list.firstOrNull { r ->
            val theirs = r[if (episode != null || !ids.isMovie) "show" else "movie"]["ids"]
            val same = (ids.imdb != null && theirs["imdb"].content == ids.imdb) || (ids.tmdb != null && theirs["tmdb"].int == ids.tmdb)
            same && (episode == null || (r["episode"]["season"].int == episode.season && r["episode"]["number"].int == episode.episode))
        }?.get("rating").int
    }

    suspend fun rate(stars: Int?) {
        val s = subject()
        val item = buildJsonObject {
            put("ids", s.second)
            stars?.let { put("rating", it) }
        }
        did("POST", if (stars == null) "/sync/ratings/remove" else "/sync/ratings", buildJsonObject { put(bucket, JsonArray(listOf(item))) }.toString())
    }

    companion object {
        const val PAGE = 20

        fun comment(j: JsonElement, me: String?): TitleComment? {
            val id = j["id"].int ?: return null
            val said = j["comment"].content ?: return null
            val u = j["user"]
            val name = u["username"].content ?: return null
            val picture = u["images"]["avatar"]["full"].content ?: u["ids"]["slug"].content?.let { "https://walter.trakt.tv/users/$it/avatars/medium" }
            return TitleComment(
                id, u["name"].content?.trim() ?: name, picture, CommentText.plain(said), spoiler = j["spoiler"].bool ?: false,
                likes = j["likes"].int ?: 0, replies = j["replies"].int ?: 0, at = j["created_at"].content?.let(::isoMs) ?: 0,
                stars = j["user_stats"]["rating"].int?.takeIf { it > 0 }, mine = !me.isNullOrEmpty() && me == name,
            )
        }

        /** "comment - must be at least 5 words" without the name of the field. */
        fun reason(r: HttpReply): String? {
            val o = r.json.obj ?: return null
            val first = o["errors"].obj?.values?.firstOrNull { it.list.isNotEmpty() }?.list?.first().content
            return (first ?: o["error_description"].content ?: o["error"].content)?.replace(Regex("^\\w+\\s*-\\s*"), "")?.trim()?.ifEmpty { null }
        }
    }
}
