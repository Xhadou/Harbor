package app.harbor.tv

/** Stremio's own marks, as the Mac keeps them (CW_FINISHED_RATIO, CW_WATCHED_RATIO in stremio.ts). */
const val CW_FINISHED_RATIO = 0.9
const val CW_WATCHED_RATIO = 0.7

/** Past this share of its length a title is finished, wherever the app decides it (the rows, the vault, the save): the profile's watched `point` once it chose one. */
fun positionFinished(timeOffset: Long, duration: Long, point: Double? = null): Boolean =
    duration > 0 && timeOffset.toDouble() / duration >= (point ?: CW_FINISHED_RATIO)

/**
 * Whether a film is done with, so its saved place is no reason to keep it in Continue Watching
 * (the Mac's movieDoneWith). Past 90% it is finished. Playback flags a film only past 70%, so
 * a flagged film short of that was marked watched by hand and is done too; one marked watched
 * between 70% and 90% stays, as the player itself counts 70% as watched.
 */
fun movieDoneWith(timeOffset: Long, duration: Long, flaggedWatched: Boolean, point: Double? = null): Boolean {
    if (positionFinished(timeOffset, duration, point)) return true
    val ratio = if (duration > 0) timeOffset.toDouble() / duration else 0.0
    return flaggedWatched && ratio < CW_WATCHED_RATIO
}

/** An episode card of the profile's own Continue Watching stays until this share of its length (a little past the 90% a title is finished). */
const val CW_EPISODE_DONE_RATIO = 0.92

/** Whether a saved episode place is past the point its card leaves the profile's own Continue Watching. */
fun episodeDoneWith(timeOffset: Long, duration: Long, point: Double? = null): Boolean =
    duration > 0 && timeOffset.toDouble() / duration >= (point ?: CW_EPISODE_DONE_RATIO)

/** How long a show stays after its last episode was seen to the end (cw-resurface.ts). */
private const val FINISHED_LATELY_MS = 45 * 86_400_000L

/** How many of what was watched last are looked at for the row, and how many it holds (the Mac's). */
private const val CONTINUE_LOOKED_AT = 80
internal const val CONTINUE_MAX = 20

/**
 * A show whose last played episode was seen to its end not long ago: Stremio keeps no place for it,
 * but Continue Watching goes on with the next one. One taken off the row part-way says how far it
 * had got, and stays off.
 */
internal fun LibItem.finishedLately(now: Long, point: Double? = null): Boolean {
    val s = state ?: return false
    if (type == "movie" || (removed && !temp) || s.timeOffset > 0 || s.flaggedWatched <= 0 || s.video_id.isNullOrEmpty()) return false
    if (!positionFinished(s.timeWatched, s.duration, point)) return false
    val played = s.lastWatched?.let(::isoMs)?.takeIf { it > 0 } ?: mtimeMs
    return now - played < FINISHED_LATELY_MS
}

/**
 * The episode a show goes on with once the one at the item's place is done (ContinueNext.swift): the
 * first after it not in `watched`, when it is out by `now`; null when there is nothing further to watch.
 */
internal fun episodeAfter(item: LibItem, episodes: List<Video>, watched: Set<String>, now: Long, anime: Boolean): Video? {
    val at = item.state?.video_id
    val (season, episode) = seasonEpisode(item._id, at) ?: (item.state?.season to item.state?.episode)
    val list = episodes.filter { if (season == 0) it.season == 0 else it.season > 0 }.sortedWith(compareBy({ it.season }, { it.episode }))
    val i = list.indexOfFirst { it.id == at }.takeIf { it >= 0 } ?: list.indexOfFirst { it.season == season && it.episode == episode }
    if (i < 0) return null
    val later = list.drop(i + 1)
    var next = later.firstOrNull { it.key !in watched } ?: return null
    // Watched ahead into a later season: the one right after is still the next.
    if (next.season > later.first().season) next = later.first()
    val day = next.outAt
    // A season nobody has given a date yet is only a placeholder.
    if (day <= 0 && !anime && next.season > list[i].season) return null
    // Anime lists often leave dates out: one before an episode that is out, is out too.
    val out = if (day > 0) day <= now else !anime || list.indexOfLast { it.outAt in 1..now } >= list.indexOf(next)
    return next.takeIf { out }
}

/** The card of a show gone on to `v`: nothing of it was watched yet, and it keeps the show's place in the row. */
internal fun LibItem.movedTo(v: Video): LibItem = copy(
    upNext = true,
    state = (state ?: LibState()).copy(timeOffset = 0, duration = 0, video_id = v.id, season = v.season, episode = v.episode),
)

/**
 * One of each title, where one was saved under more than one of its ids (`name` gives the one it is
 * known by): the place saved last counts. `places` is all that is saved, finished ones too, so an
 * older place doesn't come back once its title was seen to the end.
 */
internal fun oneOfEach(items: List<LibItem>, places: List<LibItem>, name: (String) -> String): List<LibItem> {
    fun key(i: LibItem) = (if (i.type == "movie") "movie|" else "show|") + name(i._id)
    val latest = HashMap<String, Long>()
    for (p in places) if ((p.state?.timeOffset ?: 0) > 0) latest.merge(key(p), p.mtimeMs, ::maxOf)
    val seen = HashSet<String>()
    return items.filter { it.mtimeMs >= (latest[key(it)] ?: 0L) && seen.add(key(it)) }
}

/** The profile's own row with the places the vault doesn't hold yet; a finished film leaves it, a finished episode only where the row doesn't go on (`finished`). */
internal fun withPlaces(own: List<LibItem>, waiting: List<LibItem>, finished: Boolean, point: (String) -> Double?): List<LibItem> {
    val held = own.associateBy { it._id }
    val newer = waiting.filter { it.mtimeMs > (held[it._id]?.mtimeMs ?: 0L) }
    if (newer.isEmpty()) return own
    val ids = newer.mapTo(HashSet()) { it._id }
    return newer.filterNot { i ->
        val s = i.state ?: return@filterNot true
        if (i.type == "movie") positionFinished(s.timeOffset, s.duration, point(i._id)) else !finished && episodeDoneWith(s.timeOffset, s.duration, point(i._id))
    } + own.filter { it._id !in ids }
}

/**
 * Continue Watching from `all`, newest first: what is `going` as it is, and each show whose episode
 * is done on its `next` one, or not at all where there is none. The shows are asked about a few at a
 * time, and only until the row is full.
 */
internal suspend fun continueRow(all: List<LibItem>, going: (LibItem) -> Boolean, next: suspend (List<LibItem>) -> Map<String, LibItem>): List<LibItem> {
    val out = ArrayList<LibItem>()
    for (batch in all.take(CONTINUE_LOOKED_AT).chunked(8)) {
        val (on, done) = batch.partition(going)
        val moved = if (done.isEmpty()) emptyMap() else next(done)
        val still = on.mapTo(HashSet()) { it._id }
        for (i in batch) if (i._id in still) out += i else moved[i._id]?.let { out += it }
        if (out.size >= CONTINUE_MAX) break
    }
    return out.take(CONTINUE_MAX)
}
