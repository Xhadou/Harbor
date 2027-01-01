package app.harbor.phone

import android.content.Intent
import android.content.pm.ActivityInfo
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.view.MotionEvent
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import app.harbor.phone.base.PhoneHost
import app.harbor.phone.base.PhoneParts
import app.harbor.phone.base.ReminderTap
import app.harbor.phone.base.Standins
import app.harbor.phone.base.Way
import app.harbor.phone.pages.PhoneRoot
import app.harbor.phone.pages.start.StartOpening
import app.harbor.phone.pages.start.takeSecretBack
import app.harbor.tv.AppModel
import app.harbor.tv.Device
import app.harbor.tv.TitleLink
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** The app's own links. It gives out `harbor` ones still: 1.3.0 and older don't know the other. */
private val OWN_LINKS = setOf("harbor", "loaf")

class MainActivity : HarborActivity() {
    private val model: AppModel by viewModels { application.let { app -> AppModel.factory(app) { PhoneHost(app) } } }
    private val kept: Kept by viewModels { viewModelFactory { initializer { Kept(PhoneParts(model, Way(), application)) } } }

    /** Outlasts the activity, which Android may make anew. */
    class Kept(val parts: PhoneParts) : ViewModel() { val opening = StartOpening(); override fun onCleared() = parts.close() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Standins.take(application, intent)
        // What the phone can decode decides which sources it is offered.
        Device.init(this)
        enableEdgeToEdge(SystemBarStyle.dark(Color.TRANSPARENT), SystemBarStyle.dark(Color.TRANSPARENT))
        // As on the iPhone the pages stand upright on a phone; a film and a trailer turn.
        if (resources.configuration.smallestScreenWidthDp < 600) requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        whileInFront(30_000) { model.lookAgain() }
        val parts = kept.parts
        if (savedInstanceState == null) take(intent)
        // The bun is Android's as long as there is nothing else to see; the opening goes on from it.
        if (Build.VERSION.SDK_INT >= 31) splashScreen.setOnExitAnimationListener { it.remove(); kept.opening.seen = true }
        setContent(harborComposition()) { PhoneRoot(parts, kept.opening) }
        window.setBackgroundDrawableResource(android.R.color.black)
    }

    private fun whileInFront(every: Long, look: () -> Unit) {
        lifecycleScope.launch { repeatOnLifecycle(Lifecycle.State.RESUMED) { while (true) { delay(every); look() } } }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        take(intent)
    }

    override fun onResume() {
        super.onResume()
        model.onForeground()
        kept.parts.mine?.library?.returned()
        model.backFromInstallPage()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) takeSecretBack(this)
    }

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        // "Are you still watching?" counts from the last touch.
        if (event.action == MotionEvent.ACTION_DOWN) model.lastPressAt = SystemClock.uptimeMillis()
        return super.dispatchTouchEvent(event)
    }

    private fun take(intent: Intent?) {
        if (signedIn(intent) || tv(intent)) return kept.opening.hurry()
        val show = intent?.getStringExtra(ReminderTap.SHOW)
        val profile = intent?.getStringExtra(ReminderTap.PROFILE)
        if (show != null || link(intent) != null) kept.opening.hurry()
        // A tapped reminder is its profile's alone, and goes by its PIN and a child's age.
        if (show != null && profile != null) kept.parts.let { it.afterFilm.go { it.reminderDoor.tapped(show, profile, it.on) } }
        else link(intent)?.let { to -> kept.parts.afterFilm.go { model.openLink(to) } }
    }

    /** MyAnimeList's page is through and hands its code back. */
    private fun signedIn(intent: Intent?): Boolean {
        val to = intent?.data?.takeIf { it.scheme == "harbor-mac" && it.host == "mal" } ?: return false
        kept.parts.mine?.trackers?.settings?.malCame(to.toString())
        return true
    }

    /** A TV to be set up. Out of the list of open apps Android hands over a link once more, long after it was pressed. */
    private fun tv(intent: Intent?): Boolean {
        val link = intent?.data?.takeIf { it.scheme in OWN_LINKS && it.host == "tv" } ?: return false
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) kept.parts.let { it.afterFilm.go { it.tvs.came(link.toString()) } }
        return true
    }

    /** `harbor://detail/movie/tt1`, as "Share" gives it out. */
    private fun link(intent: Intent?): TitleLink? {
        val to = intent?.data?.takeIf { it.scheme in OWN_LINKS && it.host == "detail" } ?: return null
        val (type, id) = to.pathSegments.takeIf { it.size >= 2 } ?: return null
        return TitleLink(type, id, "", null)
    }
}
