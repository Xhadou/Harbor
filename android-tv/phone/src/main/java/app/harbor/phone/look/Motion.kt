package app.harbor.phone.look

import androidx.compose.animation.core.CubicBezierEasing
import android.content.Context
import android.provider.Settings
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.staticCompositionLocalOf
import kotlin.math.PI

/** One of the iPhone's springs, by how long it takes. It settles without going past its end. */
class Move(val seconds: Float) {
    val stiffness: Float = (2 * PI / seconds).let { (it * it).toFloat() }
    /** `threshold`: how near counts as there; for lengths and places in pixels say 0.5 or so. */
    fun <T> spec(threshold: T? = null): FiniteAnimationSpec<T> = spring(dampingRatio = 1f, stiffness = stiffness, visibilityThreshold = threshold)
}

object Motion {
    val open = Move(0.42f)
    val close = Move(0.38f)
    val sources = Move(0.34f)
    val film = Move(0.36f)
    val screen = Move(0.5f)
    val step = Move(0.6f)
    val quick = Move(0.26f)
    val press = Move(0.22f)
    /** How long a PIN's last dot is looked at before the page answers. */
    const val DIGIT_MS = 400L
    /** What stands in for a movement where animations are off: a short fade. */
    const val REDUCED_MS = 200

    /** Home's circle, out of the pressed face and back into it: slow to leave and slow to land, and it ends, where a spring trails on. */
    val door = tween<Float>(620, easing = CubicBezierEasing(0.5f, 0f, 0.2f, 1f))

    fun <T> pick(move: Move, reduced: Boolean): FiniteAnimationSpec<T> =
        if (reduced) tween(REDUCED_MS, easing = FastOutSlowInEasing) else move.spec()

    /** "Remove animations" in Android's settings. */
    fun reduced(context: Context): Boolean =
        Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
}

/** Android's "Remove animations" is on: things fade where they would move. */
val LocalReduced = staticCompositionLocalOf { false }

/** `Motion.open.here<Float>()`: the spring, or the short fade where animations are off. */
@Composable
@ReadOnlyComposable
fun <T> Move.here(): FiniteAnimationSpec<T> = Motion.pick(this, LocalReduced.current)
