package app.harbor.tv

import app.harbor.core.streams.AddonStream
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/*
 * What Stremio and the addons send, read as the Mac's Models.swift reads it: a field that is null
 * or of another kind is its default, and never costs the title or its page. By hand, since a
 * decoder gives up on the whole at the first field it didn't expect.
 */

/** A text, or a number written as one; nothing for a list, an object or null. */
internal fun JsonObject.text(k: String): String? = textOf(this[k])

private fun textOf(e: JsonElement?): String? = (e as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content

/** A whole number, quoted or not. */
internal fun JsonObject.whole(k: String): Long? = text(k)?.trim()?.let { t -> t.toLongOrNull() ?: t.toDoubleOrNull()?.takeIf { it.isFinite() }?.toLong() }

private fun JsonObject.int(k: String): Int? = whole(k)?.takeIf { it in Int.MIN_VALUE..Int.MAX_VALUE }?.toInt()
private fun JsonObject.flag(k: String): Boolean = text(k).equals("true", ignoreCase = true)
private fun JsonObject.texts(k: String): List<String> = (this[k] as? JsonArray).orEmpty().mapNotNull(::textOf)
private fun JsonObject.objects(k: String): List<JsonObject> = (this[k] as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }

/** null without an `_id`, which a library item can't do without. */
internal fun libItemOf(e: JsonElement?): LibItem? {
    val o = e as? JsonObject ?: return null
    return LibItem(
        _id = o.text("_id")?.takeIf { it.isNotEmpty() } ?: return null, name = o.text("name").orEmpty(), type = o.text("type").orEmpty(), poster = o.text("poster"),
        removed = o.flag("removed"), temp = o.flag("temp"), _mtime = o.text("_mtime").orEmpty(), state = (o["state"] as? JsonObject)?.let(::libStateOf),
    )
}

private fun libStateOf(o: JsonObject) = LibState(
    timeOffset = o.whole("timeOffset") ?: 0, duration = o.whole("duration") ?: 0, video_id = o.text("video_id"),
    season = o.int("season"), episode = o.int("episode"), flaggedWatched = o.int("flaggedWatched") ?: 0, timesWatched = o.int("timesWatched") ?: 0,
    watched = o.text("watched"), lastWatched = o.text("lastWatched"), timeWatched = o.whole("timeWatched") ?: 0,
)

/** null only for what isn't an object at all. */
internal fun metaOf(e: JsonElement?): Meta? {
    val o = e as? JsonObject ?: return null
    return Meta(
        id = o.text("id").orEmpty(), type = o.text("type").orEmpty(), name = o.text("name").orEmpty(),
        poster = o.text("poster"), background = o.text("background"), logo = o.text("logo"), description = o.text("description"),
        releaseInfo = o.text("releaseInfo"), imdbRating = o.text("imdbRating"), runtime = o.text("runtime"), imdb_id = o.text("imdb_id"),
        genres = o.texts("genres"), videos = o.objects("videos").map(::videoOf),
        trailerStreams = o.objects("trailerStreams").map { TrailerStream(it.text("ytId").orEmpty(), it.text("title")) }, cast = o.texts("cast"),
        released = o.text("released"), defaultVideo = (o["behaviorHints"] as? JsonObject)?.text("defaultVideoId"),
        tmdb = o.whole("moviedb_id")?.takeIf { it > 0 },
    )
}

private fun videoOf(o: JsonObject) = Video(
    id = o.text("id").orEmpty(), title = o.text("title"), name = o.text("name"), season = o.int("season") ?: 0, episode = o.int("episode") ?: 0,
    streams = if (o["streams"] is JsonArray) o.objects("streams").map(AddonStream::of) else null,
    thumbnail = o.text("thumbnail"), overview = o.text("overview"), released = o.text("released"),
    imdbSeason = o.int("imdbSeason"), imdbEpisode = o.int("imdbEpisode"),
)
