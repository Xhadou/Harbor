package app.harbor.tv

import app.harbor.core.library.WatchedWriter

/*
 * Many episodes of any show marked at once, from a card or a page: AppModel's own `setWatched` marks one. The rules
 * for who keeps what are its rules (ContinueNext.kt).
 */

/** Whether what the profile that is on watches stays out of the Stremio account it uses. */
private val AppModel.keepsApart: Boolean
    get() {
        val p = active ?: return true
        val holder = loginHolder(profiles, p.syncId)
        if (vault.stremioKey(holder) == null) return true
        return watchesApart(p, profiles, profileSettings.read(p.syncId) ?: profiles.firstOrNull { it.isPrimary }?.let { profileSettings.read(it.syncId) })
    }

private val Meta.keptId: String get() = imdb_id?.takeIf { it.startsWith("tt") } ?: id

/** The episodes ("season:episode") of a show this profile has seen: its own marks, else the Stremio account's. */
fun AppModel.seenEpisodes(m: Meta): Set<String> {
    val p = active ?: return emptySet()
    val marks = vault.watchedMarks(p.syncId)
    val ids = idForms(listOf(m.id, m.keptId).distinct())
    val cloud = if (keepsApart) emptySet() else WatchedBits.decode(lastPlace(m.type, m.id, m.imdb_id)?.state?.watched, m.videos).orEmpty()
    return m.videos.map { it.key }.distinct().filter { key ->
        val at = key.replace(':', '|')
        when {
            ids.any { "$it|$at" in marks.episodes } -> true
            ids.any { "$it|$at" in marks.unwatched } -> false
            else -> key in cloud
        }
    }.toSet()
}

/** Writes for the profile it was made for; once another is on, nothing. */
class AppWatchedWriter(private val app: AppModel, private val profile: String) : WatchedWriter {
    private fun here() = app.active?.syncId == profile

    override suspend fun episodes(m: Meta, episodes: List<Pair<Int, Int>>, on: Boolean): Boolean {
        if (!here()) return false
        val id = m.keptId
        // Fixed now: the writes suspend, and the profile may be switched meanwhile.
        val login = if (app.keepsApart || !id.startsWith("tt")) null else app.vault.stremioKey(loginHolder(app.profiles, profile))
        val card = if (on) app.continueWatching.firstOrNull { it._id == id && seasonEpisode(id, it.state?.video_id) in episodes } else null
        val sealed = quietly { app.vault.recordEpisodes(profile, id, episodes, on) }
        val sent = login == null || quietly { Stremio.setEpisodesWatched(login, id, m.name, m.poster, m.videos, episodes, on); true }
        if (here()) {
            // A card made from the saved place alone outlives the marks.
            if (sealed && sent && card != null) app.removeFromContinue(card)
            app.loadHome()
        }
        return sealed && sent
    }

    override suspend fun film(m: Meta, on: Boolean): Boolean {
        if (!here()) return false
        app.setWatched(m.type, m.keptId, m.name, m.poster, null, null, on)
        return true
    }

    override suspend fun forgetPlace(ids: List<String>, dropped: Boolean): Boolean {
        if (!here()) return false
        app.continueWatching.filter { it._id in ids }.forEach(app::removeFromContinue)
        return true
    }

    private suspend fun quietly(block: suspend () -> Boolean): Boolean = try {
        block()
    } catch (e: kotlinx.coroutines.CancellationException) {
        throw e
    } catch (e: Exception) {
        false
    }
}
