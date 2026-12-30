package app.harbor.core.titles

import app.harbor.core.home.quietly
import app.harbor.tv.isoMs
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** What people wrote of one episode, on IMDb with a score out of ten and on Trakt (episode-reviews.ts). */
data class EpisodeReview(
    val id: String,
    val source: Source,
    val name: String,
    val picture: String? = null,
    val stars: Int? = null,
    val at: Long = 0,
    val likes: Int = 0,
    val title: String = "",
    val text: CommentText,
    val spoiler: Boolean = false,
    val link: String,
) {
    enum class Source { imdb, trakt }
}

enum class ReviewOrder(val imdb: String, val trakt: String) {
    liked("{by:HELPFULNESS_SCORE, order:DESC}", "likes"),
    recent("{by:SUBMISSION_DATE, order:DESC}", "newest"),
    highest("{by:USER_RATING, order:DESC}", "highest"),
    lowest("{by:USER_RATING, order:ASC}", "lowest"),
    longest("{by:HELPFULNESS_SCORE, order:DESC}", "likes");

    fun sorted(all: List<EpisodeReview>): List<EpisodeReview> = when (this) {
        liked -> all.sortedByDescending { it.likes }
        recent -> all.sortedByDescending { it.at }
        highest -> all.sortedByDescending { it.stars ?: -1 }
        lowest -> all.sortedBy { it.stars ?: 11 }
        longest -> all.sortedByDescending { it.text.plain.length }
    }
}

/** Only for a show with an IMDb number; `show` and `episode` are checked before they go into a question. */
class EpisodeReviews(
    private val show: String,
    private val at: SeasonEpisode,
    private val trakt: TraktComments? = null,
    episode: String? = null,
    private val send: Send = netSend,
) {
    data class Page(
        val reviews: List<EpisodeReview> = emptyList(),
        val failed: Set<EpisodeReview.Source> = emptySet(),
        /** Which of the two have more. */
        val more: Set<EpisodeReview.Source> = emptySet(),
    )

    private var episode = episode?.takeIf { TT.matches(it) }
    private var order = ReviewOrder.liked
    /** Where each goes on; null once it has given all it has. */
    private var imdbNext: String? = ""
    private var traktNext: Int? = 1

    val usable: Boolean get() = TT.matches(show) && at.season in 0..100_000 && at.episode in 1..100_000

    suspend fun first(order: ReviewOrder): Page {
        this.order = order
        imdbNext = ""
        traktNext = 1
        return next()
    }

    /** The next of each. Neither can sort by length, so for the longest both are read to their end. */
    suspend fun next(): Page {
        if (!usable) return Page()
        var out = step()
        while (order == ReviewOrder.longest && out.failed.isEmpty() && out.more.isNotEmpty()) {
            val p = step()
            out = Page(out.reviews + p.reviews, p.failed, p.more)
        }
        return out.copy(reviews = out.reviews.filter { it.text.plain.isNotBlank() }.distinctBy { it.id })
    }

    private suspend fun step(): Page = coroutineScope {
        val one = async { imdbPage(order) }
        val two = async { traktPage(order) }
        val a = one.await()
        val b = two.await()
        Page(
            a.orEmpty() + b.orEmpty(),
            listOfNotNull(EpisodeReview.Source.imdb.takeIf { a == null }, EpisodeReview.Source.trakt.takeIf { b == null }).toSet(),
            listOfNotNull(EpisodeReview.Source.imdb.takeIf { imdbNext != null }, EpisodeReview.Source.trakt.takeIf { traktNext != null }).toSet(),
        )
    }

    private suspend fun traktPage(order: ReviewOrder): List<EpisodeReview>? {
        val page = traktNext
        if (trakt == null || page == null) {
            traktNext = null
            return emptyList()
        }
        val got = quietly { trakt!!.list(order.trakt, page, SIZE) } ?: return null
        traktNext = if (got.size < SIZE) null else page + 1
        return got.map { c ->
            EpisodeReview("trakt:${c.id}", EpisodeReview.Source.trakt, c.name, c.picture, c.stars, c.at, c.likes, text = c.text, spoiler = c.spoiler, link = "https://trakt.tv/comments/${c.id}")
        }
    }

    /** Null when IMDb didn't answer. */
    private suspend fun ask(query: String) = withTimeoutOrNull(12_000) {
        send(HttpAsk("POST", "https://api.graphql.imdb.com/", mapOf("Content-Type" to "application/json", "x-imdb-client-name" to "harbor"), buildJsonObject { put("query", query) }.toString()))
    }?.takeIf { it.ok }?.json["data"].obj

    private fun mark(s: String?) = s?.takeIf { Regex("[\\w+/=\\-]+").matches(it) }

    /** The episode's own number, from the season's list. The second is false when IMDb didn't answer. */
    private suspend fun find(): Pair<String?, Boolean> {
        episode?.let { return it to true }
        var after = ""
        for (i in 0 until 8) {
            val data = ask("{ title(id:\"$show\"){ episodes{ episodes(first:250$after, filter:{includeSeasons:[\"${at.season}\"]}){ pageInfo{hasNextPage endCursor} edges{ node{ id series{ displayableEpisodeNumber{ episodeNumber{text} } } } } } } } }")
                ?: return null to false
            val list = data["title"]["episodes"]["episodes"].obj ?: return null to true
            for (e in list.objects("edges")) {
                val n = e["node"]
                val id = n["id"].content
                if (n["series"]["displayableEpisodeNumber"]["episodeNumber"]["text"].text == at.episode.toString() && id != null && TT.matches(id)) {
                    episode = id
                    return id to true
                }
            }
            val end = mark(list["pageInfo"]["endCursor"].text)
            if (list["pageInfo"]["hasNextPage"].bool != true || end == null) break
            after = ", after:\"$end\""
        }
        return null to true
    }

    private suspend fun imdbPage(order: ReviewOrder): List<EpisodeReview>? {
        val from = imdbNext ?: return emptyList()
        val (id, known) = find()
        if (!known) return null
        if (id == null) {
            imdbNext = null
            return emptyList()
        }
        val after = if (from.isEmpty()) "" else ", after:\"$from\""
        val data = ask("{ title(id:\"$id\"){ reviews(first:$SIZE$after, sort:${order.imdb}){ pageInfo{hasNextPage endCursor} edges{ node{ id author{nickName} authorRating summary{originalText} text{originalText{plainText}} submissionDate helpfulness{upVotes} spoiler } } } } }")
            ?: return null
        val list = data["title"]["reviews"]
        imdbNext = if (list["pageInfo"]["hasNextPage"].bool == true) mark(list["pageInfo"]["endCursor"].text) else null
        return list.objects("edges").mapNotNull { e ->
            val n = e["node"]
            val rid = n["id"].content?.takeIf { Regex("\\w+").matches(it) } ?: return@mapNotNull null
            val date = n["submissionDate"].content
            EpisodeReview(
                "imdb:$rid", EpisodeReview.Source.imdb, n["author"]["nickName"].content ?: "IMDb", stars = n["authorRating"].int,
                at = date?.let { d -> isoMs(d).takeIf { it > 0 } ?: isoMs("${d.take(10)}T00:00:00Z") } ?: 0,
                likes = n["helpfulness"]["upVotes"].int ?: 0, title = n["summary"]["originalText"].content?.trim().orEmpty(),
                text = CommentText.plain(n["text"]["originalText"]["plainText"].content.orEmpty()),
                spoiler = n["spoiler"].bool ?: false, link = "https://www.imdb.com/review/$rid/",
            )
        }
    }

    companion object {
        const val SIZE = 25
        private val TT = Regex("tt\\d+")

        /** Of those who gave one. */
        fun average(all: List<EpisodeReview>): Double? = all.mapNotNull { it.stars }.takeIf { it.isNotEmpty() }?.average()
    }
}
