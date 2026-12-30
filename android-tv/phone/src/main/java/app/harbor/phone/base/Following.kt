package app.harbor.phone.base

import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.snapshotFlow
import app.harbor.phone.player.AppFilmHost
import app.harbor.phone.player.screen
import app.harbor.tv.AppModel
import app.harbor.tv.Meta
import app.harbor.tv.Screen
import kotlinx.coroutines.launch

/**
 * The model has one history, the phone one for each tab. What of a tab's way the model knows of stands in its history
 * too, so that what it works out for the page on top (sources, the watchlist, where to go on) is this page's.
 */
object Following {
    fun screens(steps: List<Step>): List<Screen> {
        val out = mutableListOf<Screen>(Screen.Home)
        // An episode's page lies on its show's, which is the same to the model.
        for (s in steps.mapNotNull { screen(it.page) }) if ((s as? Screen.Detail)?.id?.let { it == (out.last() as? Screen.Detail)?.id } != true) out += s
        return out
    }

    private fun screen(page: Page): Screen? = when (page) {
        is Page.Title -> page.title.let { Screen.Detail(it.type, it.id, it.name, it.poster, page.resume) }
        is Page.Episode -> page.title.let { Screen.Detail(it.type, it.id, it.name, it.poster, page.video.id) }
        is Page.Person -> page.person.let { Screen.Person(it.number, it.name, it.photo) }
        is Page.Saga -> page.saga.let { Screen.Collection(it.id, it.name, null) }
        else -> null
    }

    /** The page for what the model opened by itself: a link into the app. */
    fun page(screen: Screen): Page? = when (screen) {
        is Screen.Detail -> Page.Title(Meta(screen.id, screen.type, screen.name, screen.poster), screen.resumeVideo)
        is Screen.Person -> Page.Person(PersonRef(screen.id, screen.name, screen.photo))
        is Screen.Collection -> Page.Saga(SagaRef(screen.id, screen.name))
        else -> null
    }
}

/** The tabs are what the model shows, not the sign-in or who is watching. */
val AppModel.onTabs: Boolean get() = stack.firstOrNull() == Screen.Home

/** Keeps the two the same, whoever moved: the film too, which is the model's last screen while it is up. [films] asks for one the model began. */
@Composable
fun Follows(app: AppModel, way: Way, films: () -> AppFilmHost?) {
    DisposableEffect(app, way) {
        way.follows = { _, steps -> if (app.onTabs) app.showStack(Following.screens(steps)) }
        onDispose { way.follows = null }
    }
    LaunchedEffect(app, way) {
        launch {
            snapshotFlow { way.film?.screen }.collect { film ->
                val up = app.screen as? Screen.Play
                when {
                    film == null -> if (up != null) app.back()
                    up == null -> if (app.onTabs) app.push(film)
                    up != film -> app.stack[app.stack.lastIndex] = film
                }
            }
        }
        launch {
            var was: Screen.Play? = null
            snapshotFlow { app.stack.toList() }.collect {
                val top = app.screen
                if (top is Screen.Play) { if (way.film?.screen != top) films()?.let { way.film = it.request(top) } }
                // Only a film the model had is one it can end; one just asked for isn't there yet.
                else if (was != null && way.film?.screen == was) way.film = null
                was = top as? Screen.Play
                val opened = Following.page(top)
                if (opened != null && app.onTabs && Following.screens(way.way(way.tab)).last() != top) way.open(opened, null)
            }
        }
    }
}
