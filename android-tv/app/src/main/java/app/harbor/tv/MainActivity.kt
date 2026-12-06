package app.harbor.tv

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.viewModels
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.ui.Modifier

class MainActivity : ComponentActivity() {
    private val model: AppModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Device.init(this)
        intent.getStringExtra("tier")?.let { t -> Tier.entries.firstOrNull { it.name.equals(t, true) }?.let(Device::preview) }
        android.util.Log.i("HarborTV", Device.profile?.describe().orEmpty())
        watchFrames()
        setContent {
            HarborTheme {
                BackHandler(enabled = model.stack.size > 1) { model.back() }
                when (val s = model.screen) {
                    Screen.Login -> LoginScreen(model)
                    Screen.Home -> HomeScreen(model)
                    Screen.Who -> WhoScreen(model)
                    Screen.HarborLogin -> HarborLoginScreen(model)
                    is Screen.Pin -> PinScreen(model, s)
                    is Screen.Detail -> DetailScreen(model, s)
                    is Screen.Play -> PlayerScreen(model, s)
                }
            }
        }
    }

    /**
     * Measures real frames. If a TV that looked capable on paper cannot hold them, step the look
     * down one tier (remembered for next launch). It only demotes, so the picture never flickers up and down.
     */
    private fun watchFrames() {
        if (android.os.Build.VERSION.SDK_INT < 24) return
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
