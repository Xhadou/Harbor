package app.harbor.phone.pages.settings

import app.harbor.core.base.tr
import app.harbor.core.tracking.TrackerCalls
import app.harbor.phone.look.Says
import app.harbor.tv.AppModel
import app.harbor.tv.Net
import app.harbor.tv.OwnPictures
import app.harbor.tv.ProfileActions
import app.harbor.tv.Tracker
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonPrimitive
import okhttp3.Request

// A profile's picture, which may be the one its owner has at a tracker (ProfileActions.swift).

/** The setting that says its picture is worn. */
internal val Tracker.wears: String
    get() = when (this) {
        Tracker.Trakt -> "useTraktAvatar"
        Tracker.Simkl -> "useSimklAvatar"
        Tracker.Mal -> "useMalAvatar"
        Tracker.AniList -> "useAnilistAvatar"
    }

/** The trackers a profile's page offers the picture of, and what that is called there. */
internal val PICTURED = listOf(Tracker.Trakt to { tr("Use Trakt avatar") }, Tracker.AniList to { tr("Use AniList avatar") }, Tracker.Simkl to { tr("Use Simkl avatar") })

private val Tracker.hasNoPicture: String
    get() = when (this) {
        Tracker.Trakt -> tr("Couldn't find a Trakt avatar on your account.")
        Tracker.Simkl -> tr("Couldn't find a Simkl avatar on your account.")
        Tracker.Mal -> tr("Couldn't find a MyAnimeList avatar on your account.")
        Tracker.AniList -> tr("Couldn't find an AniList avatar on your account.")
    }

private val Tracker.isAway: String
    get() = when (this) {
        Tracker.Trakt -> tr("Couldn't reach Trakt.")
        Tracker.Simkl -> tr("Couldn't reach Simkl.")
        Tracker.Mal -> tr("Couldn't reach MyAnimeList.")
        Tracker.AniList -> tr("Couldn't reach AniList.")
    }

/** One tracker's picture at a time, or none: the settings that have to change for `t`'s to be the one that is worn. */
internal fun following(t: Tracker?, on: (String) -> Boolean): Map<String, JsonPrimitive> =
    Tracker.entries.filter { on(it.wears) != (it == t) }.associate { it.wears to JsonPrimitive(it == t) }

internal fun AppModel.wears(t: Tracker): Boolean = settingOn(t.wears, false)

/** A picture for a profile that is there; null takes it off. `tracker`: whose it is, which it then follows. */
internal suspend fun AppModel.wear(id: String, picture: ProfileActions.Picture?, tracker: Tracker? = null) {
    if (!act(id) { wear(it, picture) } || id != active?.syncId) return
    val changes = following(tracker) { settingOn(it, false) }
    if (changes.isNotEmpty()) setSetting(*changes.toList().toTypedArray())
}

/** The profile's tracker lends it its picture, or no longer does. */
internal suspend fun AppModel.wear(id: String, t: Tracker, on: Boolean, calls: TrackerCalls) {
    if (!on) return wear(id, null)
    val address = calls.face(id, t) ?: return Says.say(t.hasNoPicture, "exclamationmark.triangle")
    val picture = withContext(Dispatchers.IO) { pictureAt(address)?.let { OwnPictures.avatar(it) } } ?: return Says.say(t.isAway, "exclamationmark.triangle")
    wear(id, ProfileActions.Picture.Own(picture), t)
}

private const val MOST = 10_000_000L

private fun pictureAt(address: String): ByteArray? = try {
    Net.client.newBuilder().callTimeout(20, TimeUnit.SECONDS).build().newCall(Request.Builder().url(address).build()).execute().use { r ->
        val from = r.body?.source()
        if (r.code != 200 || from == null || from.request(MOST + 1)) null else from.readByteArray()
    }
} catch (e: CancellationException) { throw e } catch (e: Exception) { null }

/** How long ago a tracker was connected, in days or months. */
internal fun trackerAge(since: Long, now: Long = System.currentTimeMillis()): String {
    val days = ((now - since) / 86_400_000).toInt()
    val months = days / 30
    return when {
        days < 1 -> tr("today")
        days == 1 -> tr("{n} day ago", "n" to 1)
        days < 30 -> tr("{n} days ago", "n" to days)
        months == 1 -> tr("{n} month ago", "n" to 1)
        else -> tr("{n} months ago", "n" to months)
    }
}
