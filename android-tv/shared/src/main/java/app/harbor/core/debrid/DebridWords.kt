package app.harbor.core.debrid

import app.harbor.core.streams.DebridSlug

/** Something to be said: a key of the word tables and what goes into it, for `tr(key, *values)`. */
data class DebridSaying(val key: String, val values: List<Pair<String, Any>> = emptyList())

/** The sentence for a failure (picker-utils.ts `translatePickerError`), as a key of the word tables. */
object DebridWords {
    val NO_SERVICE = trKey("Add a debrid provider in Settings first.")

    private val words = mapOf(
        "not-cached" to trKey("This stream isn't cached on your debrid yet. Try a different one from the list."),
        "still-downloading" to trKey("Your debrid is still adding this torrent. Give it 30-60s and hit Play again, or pick a cached source from the list."),
        "timeout" to trKey("Your debrid took too long to respond. Hit Play again, or try another stream."),
        "stalled" to trKey("Your debrid couldn't fetch this torrent (no seeders). Pick a different source."),
        "error" to trKey("Your debrid hit an error on this torrent. Pick a different source."),
        "stub-or-error-video" to trKey("Your debrid served a placeholder/error video instead of the real file. Pick another stream."),
        "all-debrids-failed" to trKey("None of your debrid services could deliver a working file. Pick another stream."),
        "no-debrid-could-play" to trKey("None of your debrid services could resolve this stream. Try a different one."),
        "unauthorized" to trKey("Your debrid key was rejected. Check it in Settings."),
        "not-premium" to trKey("Your debrid subscription has expired."),
        "rate-limited" to trKey("The debrid service is rate-limiting us. Try again in a moment."),
        "traffic-limit" to trKey("Real-Debrid is refusing this download right now, which usually means its traffic or fair-use limit has been hit. Try again later, pick a different source, or use another debrid."),
        "upstream-unavailable" to trKey("The debrid service returned a server error and is temporarily unavailable. Try again in a moment or pick another source."),
        "episode-unconfirmed" to trKey("Harbor couldn't find this episode's file in this source. Pick another source."),
        "exact-file-unavailable" to trKey("Your debrid couldn't serve the selected file from this source. Pick another source."),
        "debrid-queue-unsupported" to trKey("Your debrid service doesn't support queueing torrents from Harbor yet."),
        "aborted" to trKey("Cancelled."),
    )

    /** Codes that mean one of the above and that the Mac shows as they are. */
    private fun plain(code: String): String = when (code) {
        "AUTH_BAD_APIKEY", "AUTH_MISSING_APIKEY", "http-401", "http-403" -> "unauthorized"
        "MUST_BE_PREMIUM", "MAGNET_MUST_BE_PREMIUM", "http-402" -> "not-premium"
        "network-error" -> "timeout"
        else -> if (code.startsWith("http-5")) "upstream-unavailable" else code
    }

    /** The service's own word for it where there is no sentence. */
    fun key(code: String): String = words[plain(code)] ?: code

    /** A service that couldn't say what it holds (SourceNotes.swift). */
    fun trouble(slug: DebridSlug, code: String): DebridSaying {
        val name = "name" to slug.serviceName
        return when (plain(code)) {
            "traffic-limit" -> DebridSaying(trKey("{name} is over its traffic or fair-use limit right now."), listOf(name))
            "rate-limited" -> DebridSaying(trKey("{name} is rate-limiting Harbor right now."), listOf(name))
            "unauthorized" -> DebridSaying(trKey("{name} rejected your API key."), listOf(name))
            "not-premium" -> DebridSaying(trKey("Your {name} subscription looks expired."), listOf(name))
            "upstream-unavailable" -> DebridSaying(trKey("{name} is temporarily unavailable (server error)."), listOf(name))
            else -> DebridSaying(trKey("{name} returned an error ({code})."), listOf(name, "code" to code))
        }
    }

    fun queued(name: String) = DebridSaying(trKey("Queued on {provider}"), listOf("provider" to name))

    private val ours = Regex(
        "(?:http|status)-[0-9]{1,3}|network-error|parse-error|no-(?:id|link|result|video-file)|magnet-error|delayed-error|ad-error|pm-error|missing|virus|dead|" +
            "AUTH_[A-Z_]{1,24}|(?:MAGNET_)?MUST_BE_PREMIUM",
    )

    /** The code where it is one of those known here: a service's own words could repeat anything. */
    fun forLog(code: String): String = if (code in words || ours.matches(code)) code else "other"
}
