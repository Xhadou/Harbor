package app.harbor.tv

import app.harbor.core.library.WatchedWriter
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull

/*
 * What an app whose title pages have models of their own asks of the model, whose own functions follow
 * the one title on top of its history.
 */

/** A setting that is on or off, as Settings shows it: the Mac's default where the profile never chose. */
fun AppModel.flag(field: String): Boolean =
    settingOn(field, (MacDefaults.settings[field] as? JsonPrimitive)?.booleanOrNull ?: false)

/** Where Harbor's own service answers. */
val AppModel.harborService: String get() = HARBOR_SERVICE

/**
 * Marks for the profile it was made for, whoever is on by then. They arrive though the page they were made on is
 * left: `life` lasts as long as the app. `told` hears of each that was kept.
 */
class AppWatchedWriter(
    private val app: AppModel, private val profile: TvProfile, private val life: CoroutineScope,
    private val told: (m: Meta, episodes: List<Pair<Int, Int>>, on: Boolean) -> Unit = { _, _, _ -> },
) : WatchedWriter {
    override suspend fun episodes(m: Meta, episodes: List<Pair<Int, Int>>, on: Boolean): Boolean =
        life.async { app.keepWatched(profile, m, episodes, on).also { if (it) told(m, episodes, on) } }.await()

    override suspend fun film(m: Meta, on: Boolean): Boolean = episodes(m, emptyList(), on)

    override suspend fun forgetPlace(ids: List<String>, dropped: Boolean): Boolean {
        if (app.active?.syncId != profile.syncId) return false
        app.continueWatching.filter { it._id in ids }.forEach(app::removeFromContinue)
        return true
    }
}

/** Where the profile left a title; one that is finished holds no place to go on from. */
fun AppModel.placeOf(m: Meta): LibItem? = lastPlace(m.type, m.id, m.imdb_id)?.let { i ->
    if (i.inProgress(watchedPoint(i._id))) i else i.copy(state = i.state?.copy(timeOffset = 0))
}
