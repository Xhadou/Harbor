package app.harbor.phone.pages.start

import android.app.Application
import androidx.activity.compose.PredictiveBackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.exclude
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.phone.base.LocalApp
import app.harbor.phone.base.Secrets
import app.harbor.phone.look.Face
import app.harbor.phone.look.LocalReduced
import app.harbor.phone.look.Motion
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Text
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.Working
import app.harbor.phone.look.bigText
import app.harbor.phone.look.here
import app.harbor.phone.look.medium
import app.harbor.phone.look.press
import app.harbor.phone.look.semibold
import app.harbor.tv.AppModel
import app.harbor.tv.Capability
import app.harbor.tv.PinAsk
import app.harbor.tv.Screen
import app.harbor.tv.TvProfile
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import kotlin.math.hypot

/** Which profile comes first: the one on last; without one, whoever the account belongs to. */
fun inFront(all: List<TvProfile>, last: String?): TvProfile? = all.firstOrNull { it.syncId == last } ?: all.firstOrNull { it.isPrimary } ?: all.firstOrNull()

/** The preference the model keeps the last profile under. */
private const val LAST = "lastProfile"

/**
 * Who is watching: at every start, except with one profile without a PIN. The one on last comes first, in the
 * colours of its own picture; Home grows out of the face that is pressed, and goes back into it. A PIN is asked for on
 * the same page: its face goes to the top, and the keys come up under it.
 *
 * `asks`: this is the page there is, and not one that goes. `open`: how far it has opened to Home.
 */
@Composable
fun WhoPage(app: AppModel, asks: Boolean, open: () -> Float) {
    val context = LocalContext.current
    val parts = LocalApp.current
    val reduced = LocalReduced.current
    val scope = rememberCoroutineScope()
    fun last() = inFront(app.profiles, app.active?.syncId ?: Secrets.preferences(context.applicationContext as Application).getString(LAST, null))?.syncId
    // Stays as it is while the page goes: whoever goes in is the last one from then on.
    var front by remember { mutableStateOf(last()) }
    // The one that was pressed. Nothing else can be before the page is back, whatever still moves.
    var picked by remember { mutableStateOf(if (asks) null else app.active?.syncId) }
    var adds by remember { mutableStateOf(false) }
    val spots = remember { mutableStateMapOf<String, Rect>() }
    var room by remember { mutableStateOf(Size.Zero) }

    // The PIN that is asked for, and how far its pad has come. It stays there while the page goes.
    val asked = if (asks) app.screen as? Screen.Pin else null
    var pad by remember { mutableStateOf(asked) }
    var padAt by remember { mutableStateOf<Rect?>(null) }
    val there = remember { Animatable(if (asked != null) 1f else 0f) }
    val moves = Motion.screen.here<Float>()
    LaunchedEffect(asks, asked) {
        if (!asks) return@LaunchedEffect
        if (asked != null) {
            if (pad != null && pad != asked) there.snapTo(0f)
            pad = asked; picked = asked.profile.syncId
            there.animateTo(1f, moves)
        } else {
            there.animateTo(0f, moves)
            pad = null; padAt = null; picked = null; front = last()
        }
    }
    PredictiveBackHandler(asked != null) { swipe ->
        try {
            swipe.collect { there.snapTo(1 - it.progress * 0.35f) }
            app.back()
        } catch (e: CancellationException) {
            scope.launch { there.animateTo(1f, Motion.quick.spec()) }
            throw e
        }
    }
    LaunchedEffect(app.profiles) {
        if (app.profiles.none { it.syncId == front }) front = last()
        app.profiles.forEach { Wash.make(context, it, app.pictures.file(it.syncId)) }
    }
    DisposableEffect(Unit) { onDispose { Wash.keepOnly(app.active) } }

    val first = app.profiles.firstOrNull { it.syncId == front } ?: app.profiles.firstOrNull()
    val shown = pad?.profile ?: app.profiles.firstOrNull { it.syncId == picked } ?: first
    fun place(): Rect? = if (pad != null && padAt != null) padAt else shown?.let { spots[it.syncId] }
    fun press(p: TvProfile) {
        if (!asks || picked != null || open() != 0f) return
        picked = p.syncId
        app.choose(p)
    }

    Box(Modifier.fillMaxSize().onGloballyPositioned { room = Size(it.size.width.toFloat(), it.size.height.toFloat()) }) {
        Box(
            Modifier.fillMaxSize().graphicsLayer {
                val far = open()
                if (reduced) alpha = 1 - far else if (far > 0) compositingStrategy = CompositingStrategy.Offscreen
            }.drawWithContent {
                drawContent()
                val far = if (reduced) 0f else open()
                if (far <= 0) return@drawWithContent
                // What is cut out so that Home shows: a circle, from the face's own to past the whole screen. Its edge is
                // crisp where it leaves and meets the face, soft as it crosses the page.
                val from = place() ?: Rect(center, 0f)
                val r = door(from, size, far)
                val soft = 36.dp.toPx() * (far * if (asks) 2 else 5).coerceAtMost(1f)
                val out = r + soft
                drawCircle(Brush.radialGradient(0f to Color.Black, ((r - soft) / out).coerceIn(0f, 1f) to Color.Black, 1f to Color.Transparent, center = from.center, radius = out), out, from.center, blendMode = BlendMode.DstOut)
            },
        ) {
            if (shown != null) {
                Box(Modifier.fillMaxSize().drawWithContent {
                    drawContent()
                    drawRect(Color.Black, alpha = 0.8f)
                }) { FaceWash(shown) }
            }
            val spec = Motion.quick.here<Float>()
            AnimatedContent(app.profiles.isEmpty(), Modifier.fillMaxSize(), { fadeIn(spec) togetherWith fadeOut(spec) }, label = "roster") { none ->
                if (none) Roster(app)
                else Faces(app, first, picked, asks && picked == null, pad?.profile?.syncId.takeIf { !reduced }, Modifier.graphicsLayer { alpha = 1 - (there.value * 2).coerceIn(0f, 1f) }.then(if (pad != null) Modifier.clearAndSetSemantics { } else Modifier), spots, ::press) { adds = true }
            }
            pad?.let { s ->
                key(s) {
                    val far = { if (reduced) 0f else 1 - there.value }
                    Box(Modifier.fillMaxSize().graphicsLayer { alpha = if (reduced) there.value else 1f }) {
                        PinPad(app, s, PadWay(far, { spots[s.profile.syncId] }) { padAt = it }, faces = asks) { app.back() }
                    }
                }
            }
        }
        // The pressed face over that: it grows with it and is gone before it is large. After a parent's PIN the pad
        // still shows the child's: the one that grows is the one who goes in.
        val grows = if (!asks && pad?.ask is PinAsk.Parent) app.active ?: shown else shown
        if (grows != null && !reduced) {
            val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
            val wide = with(LocalDensity.current) { (place()?.width ?: 0f).toDp() }
            if (wide > 0.dp) Face(
                grows,
                Modifier.align(Alignment.TopStart).graphicsLayer {
                    val far = open(); val from = place() ?: return@graphicsLayer
                    val s = 2 * door(from, room, far) / from.width.coerceAtLeast(1f)
                    // On the way back it comes only once the circle is nearly its own size: large and half there, it hung over the names.
                    alpha = if (far > 0) (if (asks) (2.3f - s) / 0.5f else 1 - far * 6).coerceIn(0f, 1f) else 0f
                    transformOrigin = TransformOrigin.Center
                    scaleX = s; scaleY = s
                    // Its own place is at the start's edge, which is the right one in Arabic.
                    val own = if (rtl) room.width - size.width / 2 else size.width / 2
                    translationX = from.center.x - own; translationY = from.center.y - size.height / 2
                },
                size = wide,
            )
        }
    }

    if (parts != null) NewProfileSheet(parts, adds, { adds = false }, ::press)
}

/**
 * The radius of the circle Home shows through, `far` of the way from the face's own. It ends well past the farthest
 * corner: only just reaching it, a dark sliver would creep out of there as the movement slows.
 */
internal fun door(from: Rect, room: Size, far: Float): Float {
    val corner = hypot(maxOf(from.center.x, room.width - from.center.x), maxOf(from.center.y, room.height - from.center.y))
    return from.width / 2 + (1.18f * corner - from.width / 2) * far
}

// ------------------------------------------------------------ the faces

@Composable
private fun Faces(app: AppModel, first: TvProfile?, picked: String?, on: Boolean, flies: String?, modifier: Modifier, spots: MutableMap<String, Rect>, pick: (TvProfile) -> Unit, add: () -> Unit) {
    val quick = Motion.quick.here<Float>()
    // The page stays whole till the circle opens over it: cleared at the press, one face stood alone while Home was made.
    val words = 1f
    val others = app.profiles.filter { it.syncId != first?.syncId }

    val canAdd = app.accountEdits.allows(Capability.AddProfiles) && app.heldBy() == null

    @Composable
    fun separator() {
        Box(Modifier.padding(start = 82.dp).fillMaxWidth().height(with(LocalDensity.current) { 1.toDp() })
            .graphicsLayer { alpha = words }.background(Theme.ink.copy(alpha = 0.09f)))
    }

    BoxWithConstraints(modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing.exclude(WindowInsets.ime))) {
        val inset = minOf(35.dp, maxWidth * 0.09f)
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).heightIn(min = maxHeight)
                .padding(horizontal = inset, vertical = 28.dp),
            verticalArrangement = Arrangement.Center, horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Column(Modifier.widthIn(max = 440.dp).fillMaxWidth()) {
                Text(tr("Who's watching?"), Modifier.padding(bottom = 30.dp).graphicsLayer { alpha = words }.semantics { heading() },
                    Theme.ink, style = Type.title.semibold)
                for (p in listOfNotNull(first) + others) key(p.syncId) {
                    val locked = app.pins.has(p.syncId)
                    val seen by animateFloatAsState(if (picked == null || picked == p.syncId) 1f else 0.4f, quick, label = "face")
                    if (p.syncId != first?.syncId) separator()
                    Row(
                        Modifier.fillMaxWidth().press(on, to = 1.02f) { pick(p) }.graphicsLayer { alpha = seen }
                            .semantics(mergeDescendants = true) { contentDescription = p.name; if (locked) stateDescription = tr("PIN") }
                            .padding(vertical = 14.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Face(p, Modifier.onGloballyPositioned { spots[p.syncId] = it.boundsInRoot() }
                            .graphicsLayer { alpha = if (flies == p.syncId) 0f else 1f }, 62.dp)
                        Text(p.name, Modifier.weight(1f).padding(start = 20.dp, end = 10.dp).graphicsLayer { alpha = words },
                            Theme.ink, style = Type.title3.medium, maxLines = if (bigText) 3 else 2, overflow = TextOverflow.Ellipsis)
                        Symbol(if (locked) "lock" else "chevron.forward", Modifier.graphicsLayer { alpha = words },
                            size = 20.dp, tint = Theme.ink.copy(alpha = if (locked) 0.52f else 0.38f))
                    }
                }
                if (canAdd) {
                    separator()
                    Row(
                        Modifier.fillMaxWidth().heightIn(min = 90.dp).graphicsLayer { alpha = words }.press(on, to = 1.02f) { add() },
                        horizontalArrangement = Arrangement.spacedBy(20.dp), verticalAlignment = Alignment.CenterVertically,
                    ) {
                        val tint = Theme.ink.copy(alpha = 0.7f)
                        Box(Modifier.size(62.dp), Alignment.Center) {
                            Box(Modifier.size(42.dp).border(1.dp, Theme.ink.copy(alpha = 0.18f), CircleShape), Alignment.Center) {
                                Symbol("plus", size = 24.dp, tint = tint)
                            }
                        }
                        Text(tr("Add profile"), color = tint, style = Type.body)
                    }
                }
            }
        }
    }
}

/** Signed in, but the account's profiles haven't been read yet: never a page without a way on. */
@Composable
private fun Roster(app: AppModel) {
    LaunchedEffect(Unit) { if (!app.rosterLoading) app.refreshRoster() }
    val spec = Motion.quick.here<Float>()
    AnimatedContent(app.rosterLoading, Modifier.fillMaxSize(), { fadeIn(spec) togetherWith fadeOut(spec) }, contentAlignment = Alignment.Center, label = "loading") { loading ->
        Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing.exclude(WindowInsets.ime)), Arrangement.Center, Alignment.CenterHorizontally) {
            if (loading) Working(size = 34.dp) else {
                Nothing("wifi.slash", tr("Couldn't load this page"), text = tr("Couldn't reach Loaf. Check your connection and try again."), action = tr("Try again")) { app.refreshRoster() }
                QuietWords(tr("Sign out")) { app.signOutHarbor() }
            }
        }
    }
}
