package app.harbor.phone

import android.content.Context
import android.content.res.Configuration
import androidx.activity.ComponentActivity
import androidx.fragment.app.FragmentActivity
import androidx.compose.runtime.CompositionContext
import androidx.compose.ui.InternalComposeUiApi
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.platform.createLifecycleAwareWindowRecomposer

/**
 * Compose cuts every animation to nothing where Android's "Remove animations" is on. Harbor fades there
 * instead of moving (`LocalReduced`), so its own clock always runs.
 */
@OptIn(InternalComposeUiApi::class)
fun ComponentActivity.harborComposition(): CompositionContext =
    window.decorView.createLifecycleAwareWindowRecomposer(object : MotionDurationScale { override val scaleFactor = 1f }, lifecycle)

/** Harbor is dark whatever the phone is set to: glass, menus and the keyboard take their side from this. */
abstract class HarborActivity : FragmentActivity() {
    override fun attachBaseContext(base: Context) {
        super.attachBaseContext(base)
        applyOverrideConfiguration(Configuration().apply { uiMode = Configuration.UI_MODE_NIGHT_YES })
    }
}
