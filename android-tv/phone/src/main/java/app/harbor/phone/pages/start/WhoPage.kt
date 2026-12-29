package app.harbor.phone.pages.start

import android.app.Application
import androidx.activity.compose.PredictiveBackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.exclude
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.DisposableEffect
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
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.lerp
import androidx.compose.ui.graphics.BlendMode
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
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.phone.base.Secrets
import app.harbor.phone.look.Detents
import app.harbor.phone.look.Face
import app.harbor.phone.look.HarborSheet
import app.harbor.phone.look.LocalBarRoom
import app.harbor.phone.look.LocalReduced
import app.harbor.phone.look.MainButton
import app.harbor.phone.look.Motion
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.SheetHead
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.Working
import app.harbor.phone.look.bigText
import app.harbor.phone.look.bold
import app.harbor.phone.look.here
import app.harbor.phone.look.medium
import app.harbor.phone.look.press
import app.harbor.phone.look.semibold
import app.harbor.tv.AppModel
import app.harbor.tv.Capability
import app.harbor.tv.Screen
import app.harbor.tv.TvProfile
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** Who stands large in front: the one on last; without one, whoever the account belongs to. */
fun inFront(all: List<TvProfile>, last: String?): TvProfile? = all.firstOrNull { it.syncId == last } ?: all.firstOrNull { it.isPrimary } ?: all.firstOrNull()

/** The preference the model keeps the last profile under. */
private const val LAST = "lastProfile"

/**
 * Who is watching: at every start, except with one profile without a PIN. The one on last stands in front, in the
 * colours of its own picture; Home grows out of the face that is pressed, and goes back into it. A PIN is asked for on
 * the same page: its face goes to the top, and the keys come up under it.
 *
 * `asks`: this is the page there is, and not one that goes. `open`: how far it has opened to Home.
 */
@Composable
fun WhoPage(app: AppModel, asks: Boolean, open: () -> Float) {
    val context = LocalContext.current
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
        app.profiles.forEach { Wash.make(context, it) }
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
                // What is cut out so that Home shows: from the face's circle to the whole screen.
                val from = place() ?: Rect(center, 0f)
                val hole = lerp(from, Rect(0f, 0f, size.width, size.height), far)
                drawRoundRect(Color.Black, hole.topLeft, hole.size, CornerRadius(from.width / 2 * (1 - far)), blendMode = BlendMode.DstOut)
            },
        ) {
            if (shown != null) FaceWash(shown)
            val spec = Motion.quick.here<Float>()
            AnimatedContent(app.profiles.isEmpty(), Modifier.fillMaxSize(), { fadeIn(spec) togetherWith fadeOut(spec) }, label = "roster") { none ->
                if (none) Roster(app)
                else Faces(app, first, picked, asks && picked == null, pad?.profile?.syncId.takeIf { !reduced }, Modifier.graphicsLayer { alpha = 1 - (there.value * 2).coerceIn(0f, 1f) }.then(if (pad != null) Modifier.clearAndSetSemantics { } else Modifier), spots, ::press) { adds = true }
            }
            pad?.let { s ->
                key(s) {
                    val far = { if (reduced) 0f else 1 - there.value }
                    Box(Modifier.fillMaxSize().graphicsLayer { alpha = if (reduced) there.value else 1f }) {
                        PinPad(app, s, PadWay(far, { spots[s.profile.syncId] }) { padAt = it }) { app.back() }
                    }
                }
            }
        }
        // The pressed face over that: it grows with it and is gone before it is large.
        if (shown != null && !reduced) {
            val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
            val wide = with(LocalDensity.current) { (place()?.width ?: 0f).toDp() }
            if (wide > 0.dp) Face(
                shown,
                Modifier.align(Alignment.TopStart).graphicsLayer {
                    val far = open(); val from = place() ?: return@graphicsLayer
                    alpha = if (far > 0) (1 - far * 1.7f).coerceAtLeast(0f) else 0f
                    val hole = lerp(from, Rect(0f, 0f, room.width, room.height), far)
                    val s = hole.width / from.width.coerceAtLeast(1f)
                    transformOrigin = TransformOrigin.Center
                    scaleX = s; scaleY = s
                    // Its own place is at the start's edge, which is the right one in Arabic.
                    val own = if (rtl) room.width - size.width / 2 else size.width / 2
                    translationX = hole.center.x - own; translationY = hole.center.y - size.height / 2
                },
                size = wide,
            )
        }
    }

    HarborSheet(adds, { adds = false }, Detents.Fits) { NewProfile(app, { adds = false }) { p -> adds = false; press(p) } }
}

// ------------------------------------------------------------ the faces

@Composable
private fun Faces(app: AppModel, first: TvProfile?, picked: String?, on: Boolean, flies: String?, modifier: Modifier, spots: MutableMap<String, Rect>, pick: (TvProfile) -> Unit, add: () -> Unit) {
    val quick = Motion.quick.here<Float>()
    val words by animateFloatAsState(if (picked == null) 1f else 0f, quick, label = "words")
    val others = app.profiles.filter { it.syncId != first?.syncId }

    @Composable
    fun question(modifier: Modifier = Modifier) = Text(tr("Who's watching?"), modifier.graphicsLayer { alpha = words }.semantics { heading() }, Theme.inkMuted, style = Type.headline)

    @Composable
    fun name(p: TvProfile, style: TextStyle, lines: Int, modifier: Modifier = Modifier) = Row(modifier.graphicsLayer { alpha = words }, Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
        Text(p.name, Modifier.weight(1f, fill = false), style = style, maxLines = lines, overflow = TextOverflow.Ellipsis, textAlign = if (bigText) TextAlign.Start else TextAlign.Center)
        if (app.pins.has(p.syncId)) Symbol("lock.fill", size = if (lines > 1) 16.dp else 12.dp, tint = Theme.inkMuted)
    }

    @Composable
    fun picture(p: TvProfile, size: Dp) = Box(
        Modifier.onGloballyPositioned { spots[p.syncId] = it.boundsInRoot() }
            // The one over the keys is this one, on its way.
            .graphicsLayer { alpha = if (flies == p.syncId) 0f else 1f },
    ) { Face(p, Modifier.shadow(size / 10, CircleShape), size) }

    @Composable
    fun face(p: TvProfile, modifier: Modifier = Modifier, cell: @Composable () -> Unit) {
        val stays = picked == null || picked == p.syncId
        val seen by animateFloatAsState(if (stays) 1f else 0f, quick, label = "face")
        val lock = app.pins.has(p.syncId)
        Box(modifier.press(on, to = 1.05f) { pick(p) }.graphicsLayer { alpha = seen }.semantics(mergeDescendants = true) { contentDescription = p.name; if (lock) stateDescription = tr("PIN") }) { cell() }
    }

    @Composable
    fun large(p: TvProfile, modifier: Modifier = Modifier) = face(p, modifier) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) { picture(p, 150.dp); name(p, Type.title.bold, 2, Modifier.padding(horizontal = 28.dp)) }
    }

    // Centred while they fit, scrolled sideways once they don't.
    @Composable
    fun row(modifier: Modifier = Modifier) = BoxWithConstraints(modifier.fillMaxWidth()) {
        Row(Modifier.horizontalScroll(rememberScrollState()).widthIn(min = maxWidth).padding(horizontal = Theme.inset), Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally)) {
            for (p in others) key(p.syncId) {
                face(p, Modifier.width(104.dp)) { Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) { picture(p, 84.dp); name(p, Type.subheadline.medium, 1) } }
            }
        }
    }

    // Its room is there without it too: the faces don't stand elsewhere for that.
    @Composable
    fun adding(modifier: Modifier = Modifier) = Box(modifier.heightIn(min = 48.dp), Alignment.Center) {
        if (app.accountEdits.allows(Capability.AddProfiles) && app.heldBy() == null) QuietWords(tr("Add profile"), Modifier.graphicsLayer { alpha = words }, "plus", on, add)
    }

    BoxWithConstraints(modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing.exclude(WindowInsets.ime))) {
        val low = maxHeight < 620.dp
        when {
            // The largest words go beside the faces, one under the other.
            bigText -> Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 28.dp, vertical = 24.dp), Arrangement.spacedBy(20.dp)) {
                question(Modifier.padding(vertical = 12.dp))
                for (p in listOfNotNull(first) + others) key(p.syncId) {
                    face(p, Modifier.fillMaxWidth()) { Row(horizontalArrangement = Arrangement.spacedBy(18.dp), verticalAlignment = Alignment.CenterVertically) { picture(p, 76.dp); name(p, Type.title3.semibold, 3) } }
                }
                adding()
            }
            maxWidth > maxHeight -> Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally) {
                question(Modifier.padding(top = 16.dp))
                Row(Modifier.weight(1f).fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    if (first != null) Box(Modifier.weight(1f), Alignment.Center) { large(first) }
                    if (others.isNotEmpty()) row(Modifier.weight(1f))
                }
                adding()
            }
            else -> Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally) {
                question(Modifier.padding(top = if (low) 16.dp else 28.dp))
                Spacer(Modifier.weight(1f))
                if (first != null) large(first)
                if (others.isNotEmpty()) row(Modifier.padding(top = if (low) 32.dp else 56.dp))
                Spacer(Modifier.weight(1f))
                adding(Modifier.padding(bottom = 8.dp))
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
                Nothing("wifi.slash", tr("Couldn't load this page"), text = tr("Couldn't reach Harbor. Check your connection and try again."), action = tr("Try again")) { app.refreshRoster() }
                QuietWords(tr("Sign out")) { app.signOutHarbor() }
            }
        }
    }
}

// ------------------------------------------------------------ a new one

/** "New profile". What else there is to choose about it is in its Settings. */
@Composable
private fun ColumnScope.NewProfile(app: AppModel, close: () -> Unit, made: (TvProfile) -> Unit) {
    var name by remember { mutableStateOf("") }
    val field = remember { FocusRequester() }
    val edits = app.accountEdits
    LaunchedEffect(Unit) { edits.note = null; field.requestFocus() }
    fun create() {
        val word = name.trim()
        if (word.isEmpty() || edits.working) return
        val before = app.profiles.map { it.syncId }
        edits.add(word) { app.profiles.firstOrNull { it.syncId !in before }?.let(made) ?: close() }
    }
    SheetHead(tr("profile.new"), close)
    Column(Modifier.fillMaxWidth().padding(horizontal = 28.dp, vertical = 16.dp), Arrangement.spacedBy(16.dp)) {
        GateField(name, tr("Display name"), focus = field, next = ImeAction.Go, enter = ::create) { name = it.take(40); edits.note = null }
        said(edits.note)?.let { GateWhy(it) }
        MainButton(tr("Create profile"), busy = edits.working, enabled = name.isNotBlank(), go = ::create)
        Spacer(Modifier.height(LocalBarRoom.current))
    }
}
