package app.harbor.core.tracking

import app.harbor.core.titles.CommentFailure
import app.harbor.core.titles.CommentText
import app.harbor.core.titles.TitleComment
import app.harbor.core.titles.TrackedIds
import app.harbor.core.streams.array
import app.harbor.core.streams.at
import app.harbor.core.streams.bool
import app.harbor.core.streams.content
import app.harbor.core.streams.int
import app.harbor.core.streams.looseInt
import app.harbor.core.streams.obj
import app.harbor.tv.Tracker
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.add
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray

// What people say about an anime on AniList (the Mac's TitleComments.swift); Trakt's is in core.titles.

data class CommentThread(
    val id: Int,
    val title: String,
    val text: CommentText? = null,
    val name: String,
    val picture: String? = null,
    val at: Long = 0,
    val replies: Int = 0,
    val views: Int = 0,
    val locked: Boolean = false,
    val pinned: Boolean = false,
    val link: String? = null,
)

/** AniList's threads about an anime. They are read with the viewer's own sign-in, as in the released app. */
class AniListThreads private constructor(private val calls: TrackerCalls, private val profile: String, private val media: Int) {
    val isConnected: Boolean get() = calls.session(profile, Tracker.AniList) != null

    private val me: Long? get() = calls.session(profile, Tracker.AniList)?.userId

    private suspend fun ask(query: String, variables: JsonObject): JsonObject {
        val r = calls.reply(profile, Tracker.AniList, "POST", "", json = buildJsonObject {
            put("query", query)
            put("variables", variables)
        })
        val data = r.json.at("data").obj
        if (!r.ok || data == null || !r.json.at("errors").array.isNullOrEmpty()) throw CommentFailure(reason(r))
        return data
    }

    suspend fun list(page: Int): Pair<List<CommentThread>, Boolean> {
        val p = ask(
            "query (\$media: Int, \$page: Int, \$size: Int) { Page(page: \$page, perPage: \$size) { threads(mediaCategoryId: \$media, sort: [ID_DESC]) { $THREAD } pageInfo { hasNextPage } } }",
            buildJsonObject { put("media", media); put("page", page); put("size", PAGE) },
        )["Page"]
        return p.at("threads").array.orEmpty().mapNotNull { thread(it) } to (p.path("pageInfo", "hasNextPage").bool ?: false)
    }

    suspend fun comments(thread: Int): List<TitleComment> {
        val me = me
        return ask(
            "query (\$thread: Int) { Page { threadComments(threadId: \$thread, sort: [ID]) { $COMMENT } } }",
            buildJsonObject { put("thread", thread) },
        )["Page"].at("threadComments").array.orEmpty().mapNotNull { comment(it, me) }
    }

    suspend fun write(words: String, thread: Int): TitleComment {
        val d = ask(
            "mutation (\$thread: Int, \$words: String) { SaveThreadComment(threadId: \$thread, comment: \$words) { $COMMENT } }",
            buildJsonObject { put("thread", thread); put("words", words) },
        )
        val c = d["SaveThreadComment"]?.let { comment(it, me) } ?: throw CommentFailure()
        return c.copy(mine = true)
    }

    suspend fun start(title: String, words: String): CommentThread {
        val d = ask(
            "mutation (\$title: String, \$body: String, \$categories: [Int], \$media: [Int]) { SaveThread(title: \$title, body: \$body, categories: \$categories, mediaCategories: \$media) { $THREAD } }",
            buildJsonObject {
                put("title", title)
                put("body", if (words.isEmpty()) JsonNull else JsonPrimitive(words))
                putJsonArray("categories") { add(1) }
                putJsonArray("media") { add(media) }
            },
        )
        return d["SaveThread"]?.let { thread(it) } ?: throw CommentFailure()
    }

    /** How it stands after: liked or not, and by how many. */
    suspend fun like(id: Int): Pair<Boolean, Int>? {
        val l = ask(
            "mutation (\$id: Int) { ToggleLikeV2(id: \$id, type: THREAD_COMMENT) { ... on ThreadComment { id likeCount isLiked } } }",
            buildJsonObject { put("id", id) },
        )["ToggleLikeV2"]
        val liked = l.at("isLiked").bool ?: return null
        val n = l.at("likeCount").looseInt ?: return null
        return liked to n
    }

    suspend fun remove(id: Int) {
        val d = ask("mutation (\$id: Int) { DeleteThreadComment(id: \$id) { deleted } }", buildJsonObject { put("id", id) })
        if (d["DeleteThreadComment"].at("deleted").bool != true) throw CommentFailure()
    }

    companion object {
        const val PAGE = 20
        private const val USER = "user { id name avatar { medium large } }"
        private const val THREAD = "id title bodyHtml: body(asHtml: true) replyCount viewCount isLocked isSticky createdAt siteUrl $USER"
        private const val COMMENT = "id commentHtml: comment(asHtml: true) likeCount isLiked createdAt $USER"

        fun of(calls: TrackerCalls, profile: String, ids: TrackedIds): AniListThreads? = ids.aniList?.let { AniListThreads(calls, profile, it) }

        internal fun reason(r: Reply): String? = r.json.at("errors").array.orEmpty().mapNotNull { e ->
            val v = e.at("validation").obj
            v?.values?.joinToString("; ") { f -> f.array?.mapNotNull { it.content }?.joinToString(", ") ?: f.content ?: "" }
                ?: e.at("message").content
        }.filter { it.isNotEmpty() }.joinToString("; ").takeIf { it.isNotBlank() }

        internal fun thread(j: JsonElement): CommentThread? {
            val id = j.at("id").looseInt ?: return null
            val title = j.at("title").content ?: return null
            val u = j.at("user").obj
            return CommentThread(
                id = id,
                title = title,
                text = j.at("bodyHtml").content?.let { CommentText.html(it) },
                name = u?.get("name").content ?: "?",
                picture = picture(u),
                at = (j.at("createdAt").looseInt ?: 0) * 1000L,
                replies = j.at("replyCount").looseInt ?: 0,
                views = j.at("viewCount").looseInt ?: 0,
                locked = j.at("isLocked").bool ?: false,
                pinned = j.at("isSticky").bool ?: false,
                link = j.at("siteUrl").content,
            )
        }

        internal fun comment(j: JsonElement, me: Long?): TitleComment? {
            val id = j.at("id").looseInt ?: return null
            val html = j.at("commentHtml").content ?: return null
            val u = j.at("user").obj
            return TitleComment(
                id = id,
                name = u?.get("name").content ?: "?",
                picture = picture(u),
                text = CommentText.html(html),
                likes = j.at("likeCount").looseInt ?: 0,
                liked = j.at("isLiked").bool ?: false,
                at = (j.at("createdAt").looseInt ?: 0) * 1000L,
                mine = me != null && u?.get("id").int?.toLong() == me,
            )
        }

        private fun picture(u: JsonObject?): String? = u?.get("avatar").at("medium").content ?: u?.get("avatar").at("large").content
    }
}
