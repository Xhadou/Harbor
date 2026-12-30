package app.harbor.tv

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.viewModels
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.key
import androidx.compose.ui.Modifier
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private val model: AppModel by viewModels {
        val app = application
        AppModel.factory(app) { TvHost { PlayNext.publish(app, it) } }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Device.init(this)
        intent.getStringExtra("tier")?.let { t -> Tier.entries.firstOrNull { it.name.equals(t, true) }?.let(Device::preview) }
        android.util.Log.i("HarborTV", Device.profile?.describe().orEmpty())
        // Opened from the launcher's Play Next row.
        if (savedInstanceState == null) model.openLink(PlayNext.parse(intent?.data))
        // A removed profile's titles leave the count too.
        model.forgotten = (application as TvApp).usage::forget
        watchFrames()
        countWatching()
        keepLooking()
        setContent {
            HarborTheme {
                BackHandler(enabled = model.stack.size > 1) { model.back() }
                // The artwork behind the browsing screens; screens without any leave it dark.
                StageLayer()
                // Under the player the stage keeps its picture but stops being drawn, once the player
                // has the screen; it is back the moment the player is left, under its fade.
                val playing = model.screen is Screen.Play
                androidx.compose.runtime.LaunchedEffect(playing) {
                    if (playing) { kotlinx.coroutines.delay(1_000); Stage.hidden = true } else Stage.hidden = false
                }
                // Titles, people and collections open out of the card pressed; the rest from the middle.
                if (model.introArrived) ScreenSwitch(model.screen, depth = model.stack.size, fromCard = { it is Screen.Detail || it is Screen.Person || it is Screen.Collection },
                    // Home stays composed under whatever is opened from it, so Back has nothing to rebuild.
                    keep = Screen.Home.takeIf { it in model.stack }) { s ->
                    if (s is Screen.Play) StageHeld()
                    else if (s !is Screen.Detail && s !is Screen.Person && s !is Screen.Collection && s != Screen.Home && s != Screen.Collections) StageOf(null)
                    when (s) {
                        Screen.Login -> LoginScreen(model)
                        Screen.Home -> BrowseScreen(model)
                        Screen.Who -> WhoScreen(model)
                        Screen.HarborLogin -> HarborLoginScreen(model)
                        Screen.Unlock -> UnlockScreen(model)
                        is Screen.Pin -> PinScreen(model, s)
                        Screen.TimeUp -> TimeUpScreen(model)
                        is Screen.Detail -> DetailScreen(model, s)
                        is Screen.Person -> PersonScreen(model, s)
                        is Screen.Collection -> CollectionScreen(model, s)
                        Screen.Collections -> CollectionsScreen(model)
                        Screen.Licences -> LicencesScreen()
                        is Screen.Link -> LinkScreen(model, s)
                        is Screen.AddSource -> AddSourceScreen(model, s)
                        // Keyed: the next episode replaces the screen, and must get its own player.
                        is Screen.Play -> key(s) { PlayerScreen(model, s) }
                    }
                }
                MorphFlight()
                CardMenuPanel(model)
                if (model.introShowing) Intro(model.introPosters, model.introSkipped, onArrived = { model.introArrived = true }) { model.introShowing = false }
            }
        }
    }

    /** A kid profile's daily limit counts the time its player is in front of someone. */
    private fun countWatching() {
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.RESUMED) {
                while (true) {
                    delay(1_000)
                    if (model.screen is Screen.Play) model.watchedASecond()
                }
            }
        }
    }

    /** What other devices changed is asked after while the app is in front; the model says whether it is the time. */
    private fun keepLooking() {
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.RESUMED) {
                while (true) {
                    delay(30_000)
                    model.lookAgain()
                }
            }
        }
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        model.openLink(PlayNext.parse(intent.data))
    }

    override fun onResume() {
        super.onResume()
        model.onForeground()
        model.backFromInstallPage()
    }

    // While the opening plays, the first key only skips it: it must not also move focus or press a profile.
    override fun dispatchKeyEvent(event: android.view.KeyEvent): Boolean {
        // Someone is there: Are you still watching? counts from the last press.
        if (event.action == android.view.KeyEvent.ACTION_DOWN) model.lastPressAt = android.os.SystemClock.uptimeMillis()
        if (model.introShowing) {
            if (event.action == android.view.KeyEvent.ACTION_DOWN) model.introSkipped = true
            return true
        }
        return super.dispatchKeyEvent(event)
    }

    /**
     * Measures real frames. If a TV that looked capable on paper cannot hold them, step the look
     * down one tier (remembered for next launch). It only demotes, so the picture never flickers up and down.
     */
    private fun watchFrames() {
        var seen = 0
        var slow = 0
        val listener = android.view.Window.OnFrameMetricsAvailableListener { _, metrics, _ ->
            val ms = metrics.getMetric(android.view.FrameMetrics.TOTAL_DURATION) / 1_000_000
            seen++
            if (ms > 34) slow++
            if (seen >= 120) {
                if (slow * 100 / seen > 30 && Device.demote(this)) {
                    android.util.Log.i("HarborTV", "demoted to ${Device.profile?.tier}: $slow of $seen frames slow")
                }
                seen = 0
                slow = 0
            }
        }
        window.addOnFrameMetricsAvailableListener(listener, android.os.Handler(android.os.Looper.getMainLooper()))
    }
}
