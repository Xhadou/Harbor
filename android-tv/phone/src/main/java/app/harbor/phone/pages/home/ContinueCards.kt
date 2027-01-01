package app.harbor.phone.pages.home

import app.harbor.core.base.tr
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.PlayShown
import app.harbor.phone.look.backdrop
import app.harbor.tv.LibItem
import app.harbor.tv.Meta
import app.harbor.tv.NewEpisode
import app.harbor.tv.Video
import app.harbor.tv.backdropOf
import app.harbor.tv.countdown
import app.harbor.tv.imdbOf
import app.harbor.tv.logoOf
import app.harbor.tv.seasonEpisode
import kotlin.math.roundToInt

/** How Continue Watching and new episodes stand on their cards, and what can be done there (`ContinueShelf.swift`). */
object ContinueCards {
    fun source(item: LibItem) = "continue|${item._id}"
    fun source(e: NewEpisode) = "new-episodes|${e.key}"

    fun title(item: LibItem) = Meta(item._id, if (item.type == "movie") "movie" else "series", item.name, item.poster, background = backdropOf(item._id), logo = logoOf(item._id), imdb_id = imdbOf(item._id))
    fun title(e: NewEpisode) = Meta(e.seriesId, "series", e.seriesName, e.poster, background = backdropOf(e.seriesId), logo = logoOf(e.seriesId), imdb_id = imdbOf(e.seriesId))

    fun videoId(item: LibItem): String = item.state?.video_id ?: item._id

    /** Null for a film. */
    fun episode(item: LibItem): Video? {
        if (item.type == "movie") return null
        val (s, e) = place(item) ?: return null
        return Video(id = videoId(item), season = s, episode = e, thumbnail = item.still)
    }

    private fun place(item: LibItem): Pair<Int, Int>? {
        if (item.type == "movie") return null
        val s = item.state
        val season = s?.season
        val episode = s?.episode
        // Stremio writes 0 and 0 where it doesn't know them; an episode is never number 0 there.
        return if (season != null && episode != null && episode > 0) season to episode else seasonEpisode(item._id, s?.video_id)?.takeIf { it.second > 0 }
    }

    /** Where to begin; null from the start, as for a place only seconds in. */
    fun startMs(item: LibItem, carriesOn: Boolean): Long? = item.state?.timeOffset?.takeIf { carriesOn && !item.upNext && item.airs == null && it > 5_000 }

    /** "S2 E4 · 12m left", "in 2d 4h". */
    fun line(item: LibItem, now: Long, episode: String? = null): String = listOfNotNull(
        place(item)?.let { (s, e) -> tr("S{s} E{e}", "s" to s, "e" to e) }, episode,
        countdown(item, now) ?: if (item.upNext) tr("Up Next") else left(item),
    ).joinToString(" · ")

    /** A tracker says how far, not how long. */
    private fun left(item: LibItem): String? {
        val s = item.state?.takeIf { it.duration > 0 && item.from == null } ?: return null
        val minutes = maxOf(0, ((s.duration - s.timeOffset) / 60_000.0).roundToInt())
        val h = minutes / 60
        val m = minutes % 60
        return if (h == 0) tr("{m}m left", "m" to m) else if (m == 0) tr("{h}h left", "h" to h) else tr("{h}h {m}m left", "h" to h, "m" to m)
    }

    /** [episode]: its name, which is read out; the card itself has no room for it. */
    fun shown(item: LibItem, picture: String?, now: Long, episode: String? = null): PlayShown {
        val t = title(item)
        return PlayShown(
            t, line(item, now), picture, or = t.backdrop, logo = t.logo,
            progress = item.progress.takeIf { it > 0 && !item.upNext && item.airs == null },
            symbol = if (item.airs != null) "clock" else "play.fill", source = source(item),
            said = line(item, now, episode),
        )
    }

    fun shown(e: NewEpisode): PlayShown {
        val t = title(e)
        val line = listOf(tr("S{s} E{e}", "s" to e.season, "e" to e.episode), e.title).filter { it.isNotBlank() }.joinToString(" · ")
        return PlayShown(t, line, e.still, or = t.backdrop, logo = t.logo, source = source(e))
    }

    /** What a card's menu does. */
    interface Deeds {
        fun mayPlay(item: LibItem): Boolean
        fun resume(item: LibItem)
        fun sources(item: LibItem)
        fun open(item: LibItem)
        fun remove(item: LibItem)
        fun play(e: NewEpisode)
        fun open(e: NewEpisode)
        fun dismiss(all: List<NewEpisode>)
        /** What every card of the title has. */
        fun titleMenu(title: Meta): List<MenuItem>
        /** Null where it has none, or it isn't known. */
        fun trailer(title: Meta): MenuItem?
    }

    fun menu(item: LibItem, d: Deeds): List<MenuItem> {
        val may = d.mayPlay(item)
        val begun = item.progress > 0 && !item.upNext
        return listOf(
            MenuItem.Deed(if (begun) tr("Resume") else tr("Play"), "play", enabled = may) { d.resume(item) },
            MenuItem.Deed(tr("Choose another source"), "list.bullet", enabled = may) { d.sources(item) },
            MenuItem.Deed(tr("View details"), "info.circle") { d.open(item) },
            MenuItem.Line,
        ) + d.titleMenu(title(item)).ifEmpty { null }?.let { it + MenuItem.Line }.orEmpty() +
            MenuItem.Deed(tr("Remove from Continue Watching"), "minus.circle", danger = true) { d.remove(item) }
    }

    fun menu(e: NewEpisode, all: List<NewEpisode>, d: Deeds): List<MenuItem> = listOfNotNull(
        MenuItem.Deed(tr("Play"), "play") { d.play(e) },
        MenuItem.Deed(tr("View details"), "info.circle") { d.open(e) },
        d.trailer(title(e)),
        MenuItem.Line,
        MenuItem.Deed(tr("Dismiss"), "xmark") { d.dismiss(listOf(e)) },
        if (all.size > 1) MenuItem.Deed(tr("Dismiss all"), "xmark.circle") { d.dismiss(all) } else null,
    )
}
