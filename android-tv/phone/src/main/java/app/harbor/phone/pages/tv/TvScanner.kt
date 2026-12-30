package app.harbor.phone.pages.tv

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import android.util.Size
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts.RequestPermission
import androidx.camera.compose.CameraXViewfinder
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.core.SessionConfig
import androidx.camera.core.SurfaceRequest
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.lifecycle.awaitInstance
import androidx.camera.viewfinder.core.ImplementationMode
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.LocalLifecycleOwner
import app.harbor.core.base.tr
import app.harbor.phone.base.TvDesk
import app.harbor.phone.look.LocalReduced
import app.harbor.phone.look.MainButton
import app.harbor.phone.look.Motion
import app.harbor.phone.look.PlainBars
import app.harbor.phone.look.RoundButton
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Text
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.Working
import app.harbor.phone.look.here
import app.harbor.phone.look.semibold
import java.util.concurrent.Executors
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.awaitCancellation

/** Whether there is anything to scan a code with: not every device Harbor runs on has a camera. */
fun Context.hasCamera(): Boolean = packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY)

/** The scanner over the app and its sheets: it comes up from below and goes down again. */
@Composable
fun TvScanner(tvs: TvDesk) {
    val shows = remember { MutableTransitionState(false) }
    shows.targetState = tvs.scanning
    if (!shows.currentState && !shows.targetState) return
    // Its own window lies over Settings, and moves with what is in it alone.
    Dialog(tvs::stopScan, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        PlainBars()
        val window = (LocalView.current.parent as? DialogWindowProvider)?.window
        SideEffect { window?.setDimAmount(0f); window?.setWindowAnimations(0) }
        val reduced = LocalReduced.current
        val opens = Motion.open.here<Float>(); val closes = Motion.close.here<Float>()
        AnimatedVisibility(
            shows, Modifier.fillMaxSize(),
            enter = if (reduced) fadeIn(opens) else slideInVertically(Motion.screen.spec()) { it },
            exit = if (reduced) fadeOut(closes) else slideOutVertically(Motion.screen.spec()) { it },
        ) { Box(Modifier.fillMaxSize().background(Theme.canvas)) { Scanner(tvs) } }
    }
}

private enum class Eye { Asked, Open, Shut, Broken }

@Composable
private fun Scanner(tvs: TvDesk) {
    val context = LocalContext.current
    fun may() = ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
    var eye by remember { mutableStateOf(if (may()) Eye.Open else Eye.Asked) }
    val ask = rememberLauncherForActivityResult(RequestPermission()) { eye = if (it) Eye.Open else Eye.Shut }
    LaunchedEffect(Unit) { if (eye == Eye.Asked) ask.launch(Manifest.permission.CAMERA) }
    // Back from Android's settings, where it may have been allowed.
    LifecycleResumeEffect(Unit) { if (eye == Eye.Shut && may()) eye = Eye.Open; onPauseOrDispose {} }

    val spec = Motion.open.here<Float>()
    AnimatedContent(eye, Modifier.fillMaxSize(), { fadeIn(spec) togetherWith fadeOut(spec) }, label = "eye") { now ->
        when (now) {
            Eye.Asked -> Box(Modifier.fillMaxSize())
            Eye.Open -> Looking(tvs) { eye = Eye.Broken }
            Eye.Shut -> NoEye(tr("Open Settings")) {
                runCatching { context.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null))) }
            }
            Eye.Broken -> NoEye(tr("Try again")) { eye = Eye.Open }
        }
    }
    Box(Modifier.fillMaxSize().safeDrawingPadding().padding(16.dp)) { RoundButton("xmark", tr("Close"), size = 48.dp, go = tvs::stopScan) }
}

/** The camera may not be used, or doesn't come on. */
@Composable
private fun NoEye(way: String, go: () -> Unit) = Box(Modifier.fillMaxSize().safeDrawingPadding().verticalScroll(rememberScrollState()).padding(horizontal = 28.dp, vertical = 80.dp), Alignment.Center) {
    Column(Modifier.widthIn(max = 420.dp).fillMaxWidth(), Arrangement.spacedBy(24.dp), Alignment.CenterHorizontally) {
        Symbol("camera", size = 48.dp, tint = Theme.inkMuted)
        Text(tr("Harbor needs the camera to scan the code on your TV."), Modifier.semantics { liveRegion = LiveRegionMode.Polite }, style = Type.title3.semibold, textAlign = TextAlign.Center)
        MainButton(way, go = go)
    }
}

/** The camera's picture, with the light left on where the code goes. */
@Composable
private fun Looking(tvs: TvDesk, broken: () -> Unit) {
    var hole by remember { mutableStateOf(Rect.Zero) }
    CameraPicture(tvs::scanned, broken)
    Box(
        Modifier.fillMaxSize().drawBehind {
            if (hole.isEmpty) return@drawBehind
            val corner = CornerRadius(28.dp.toPx())
            val around = Path().apply {
                fillType = PathFillType.EvenOdd
                addRect(Rect(Offset.Zero, size))
                addRoundRect(RoundRect(hole, corner))
            }
            drawPath(around, Color.Black.copy(alpha = 0.6f))
            drawRoundRect(Color.White.copy(alpha = 0.9f), hole.topLeft, hole.size, corner, style = Stroke(3.dp.toPx()))
        },
    ) {
        BoxWithConstraints(Modifier.fillMaxSize().safeDrawingPadding().padding(24.dp)) {
            val wide = maxWidth > maxHeight
            val side = minOf(if (wide) maxWidth * 0.45f else maxWidth * 0.84f, if (wide) maxHeight * 0.9f else maxHeight * 0.45f, 340.dp)
            val frame = @Composable {
                Box(Modifier.size(side).onGloballyPositioned { hole = it.boundsInRoot() }, Alignment.Center) {
                    val spec = Motion.quick.here<Float>()
                    AnimatedVisibility(tvs.looking, enter = fadeIn(spec), exit = fadeOut(spec)) {
                        Box(Modifier.background(Color.Black.copy(alpha = 0.6f), Theme.cardShape).padding(18.dp)) { Working(size = 28.dp) }
                    }
                }
            }
            if (wide) Row(Modifier.fillMaxSize(), Arrangement.spacedBy(32.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) { frame(); Guide(tvs, Modifier.widthIn(max = 320.dp)) }
            // Shares of the height, not the middle: the frame stays where it is, whatever is said under it.
            else Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally) {
                Spacer(Modifier.weight(0.7f))
                frame()
                Guide(tvs, Modifier.weight(1f).padding(top = 28.dp).widthIn(max = 420.dp))
            }
        }
    }
}

/** What to do, or that this code is none of ours. */
@Composable
private fun Guide(tvs: TvDesk, modifier: Modifier) {
    val spec = Motion.quick.here<Float>()
    AnimatedContent(tvs.wrong, modifier.fillMaxWidth(), { fadeIn(spec) togetherWith fadeOut(spec) }, Alignment.TopCenter, "guide") { wrong ->
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
            Text(if (wrong) tr("This code isn't from a Harbor TV.") else tr("Point the camera at the code on your TV."), Modifier.semantics { heading() }, style = Type.title3.semibold, textAlign = TextAlign.Center)
            Text(tr("Open Harbor on your TV, then scan the code it shows."), color = Color.White.copy(alpha = 0.8f), style = Type.subheadline, textAlign = TextAlign.Center)
        }
    }
}

/** What the camera sees, read for a code as it comes. `broken`: there is no camera to be had, or another app holds it for good. */
@Composable
private fun CameraPicture(read: (String) -> Unit, broken: () -> Unit) {
    val context = LocalContext.current
    val owner = LocalLifecycleOwner.current
    val said by rememberUpdatedState(read)
    val fails by rememberUpdatedState(broken)
    var request by remember { mutableStateOf<SurfaceRequest?>(null) }
    var sees by remember { mutableStateOf(false) }
    // Turned, the picture is asked for anew for that side.
    LocalConfiguration.current
    val turned = LocalView.current.display?.rotation ?: 0
    LaunchedEffect(owner, turned) {
        val main = ContextCompat.getMainExecutor(context)
        val worker = Executors.newSingleThreadExecutor()
        try {
            val cameras = ProcessCameraProvider.awaitInstance(context.applicationContext)
            val back = CameraSelector.DEFAULT_BACK_CAMERA.takeIf(cameras::hasCamera) ?: CameraSelector.DEFAULT_FRONT_CAMERA
            val picture = Preview.Builder().setTargetRotation(turned).build().apply { setSurfaceProvider { request = it } }
            // Fine enough for a code across the room.
            val size = ResolutionSelector.Builder().setResolutionStrategy(ResolutionStrategy(Size(1920, 1080), ResolutionStrategy.FALLBACK_RULE_CLOSEST_LOWER_THEN_HIGHER)).build()
            val frames = ImageAnalysis.Builder().setTargetRotation(turned).setResolutionSelector(size).setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST).build()
            val reader = QrReader()
            frames.setAnalyzer(worker) { frame ->
                val text = frame.use { reader.read(it) }
                main.execute { sees = true; if (text != null) said(text) }
            }
            val session = SessionConfig(picture, frames)
            cameras.bindToLifecycle(owner, back, session)
            try { awaitCancellation() } finally { cameras.unbind(session) }
        } catch (e: CancellationException) { throw e } catch (e: Exception) { fails() } finally { worker.shutdown() }
    }
    val by by animateFloatAsState(if (sees) 1f else 0f, Motion.open.here(), label = "sees")
    // Drawn with the page, which moves.
    request?.let { CameraXViewfinder(it, Modifier.fillMaxSize().alpha(by), ImplementationMode.EMBEDDED) }
}

private fun QrReader.read(frame: ImageProxy): String? {
    val light = frame.planes[0]
    val bytes = ByteArray(light.buffer.remaining()).also(light.buffer::get)
    return read(bytes, light.rowStride, frame.width, frame.height)
}
