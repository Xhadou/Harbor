package app.harbor.phone.pages.settings

import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.graphics.Rect
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.base.trKey
import app.harbor.phone.look.Art
import app.harbor.phone.look.Line
import app.harbor.phone.look.Lines
import app.harbor.phone.look.LinesPage
import app.harbor.phone.look.Motion
import app.harbor.phone.look.PickLine
import app.harbor.phone.look.Says
import app.harbor.phone.look.SwitchLine
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.cssColor
import app.harbor.phone.look.here
import app.harbor.phone.look.press
import app.harbor.tv.DAILY_LIMITS
import app.harbor.tv.KID_AGES
import app.harbor.tv.PROFILE_COLOURS
import app.harbor.tv.ProfileActions
import app.harbor.tv.ProfileBring
import app.harbor.tv.ProfileCopy
import app.harbor.tv.ProfileSource
import java.io.ByteArrayOutputStream
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

// What a new profile's form and a profile's page have in common.

/** The apps' own pictures by their kinds, each with what it is called (AvatarPacks.swift). */
object Avatars {
    class Group(val name: String, val items: List<Pair<String, String>>)

    private fun group(name: String, stem: String, vararg items: Pair<Int, String>) =
        Group(name, items.map { (n, words) -> "/avatars/harbor_${stem}_${n.toString().padStart(2, '0')}.webp" to words })

    val groups = listOf(
        group(trKey("People"), "person", *Array(17) { it + 1 to "Person ${it + 1}" }),
        group(trKey("Misc"), "misc", 1 to "Dreamer", 3 to "Techie", 4 to "Zen Master", 5 to "Ninja", 6 to "Robot", 8 to "Wizard"),
        group(trKey("Animals"), "animal", 1 to "Brave Lion", 2 to "Cheerful Koala", 4 to "Curious Raccoon", 5 to "Friendly Bear", 6 to "Happy Panda", 7 to "Magic Unicorn", 8 to "Mysterious Owl"),
        group(trKey("Outer space"), "space", 1 to "Nova", 2 to "Satellite", 3 to "Visitor"),
        group(trKey("Elements"), "element", 1 to "Earth", 2 to "Fire", 3 to "Electric", 4 to "Water"),
        Group(trKey("Manga"), listOf("/avatars/eboy_manga_eyes_bw_zoomed.webp" to "Manga Boy", "/avatars/egirl_manga_eyes_bw_zoomed_distinct.webp" to "Manga Girl")),
        group(trKey("Kawaii"), "kawaii", 1 to "Grumpy", 2 to "Shocked", 3 to "Thinking", 4 to "Kiss", 5 to "Crying", 6 to "Sly", 7 to "Grin", 8 to "Smile", 10 to "Wink"),
        group(trKey("Cats"), "cat", 1 to "Flash Tabby", 2 to "Midnight Blep", 3 to "Cloud Grump", 4 to "Tiny Headset"),
    )
    val kids = List(5) { "/kids/avatars/kid-${it + 1}.webp" }
}

/** A square from the middle of any picture on the phone, small, the right way up; null for a file that isn't one. */
internal fun readPicture(context: Context, from: Uri, side: Int = 320): ByteArray? = runCatching {
    val whole = ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, from)) { decoder, info, _ ->
        // Never read at its full size, whatever it says that is.
        val (w, h) = small(info.size.width, info.size.height, side)
        decoder.setTargetSize(w, h)
        decoder.crop = Rect((w - side) / 2, (h - side) / 2, (w + side) / 2, (h + side) / 2)
        decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
    }
    ByteArrayOutputStream().also { whole.compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray()
}.getOrNull()

/** How large a picture is read so that its shorter side is `side`. */
internal fun small(width: Int, height: Int, side: Int): Pair<Int, Int> {
    require(width > 0 && height > 0 && maxOf(width, height) / minOf(width, height) <= 20)
    val by = side.toDouble() / minOf(width, height)
    return maxOf(side, (width * by).roundToInt()) to maxOf(side, (height * by).roundToInt())
}

/** The apps' own pictures, or one from the phone's photos. `worn`: the address of the one that is worn; `taken`: it is one of its own. */
@Composable
fun PicturePage(kid: Boolean, colour: String, worn: String?, taken: Boolean, back: () -> Unit, pick: (ProfileActions.Picture?) -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var reads by remember { mutableStateOf(false) }
    fun choose(p: ProfileActions.Picture?) { pick(p); back() }
    val photos = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) {
            reads = true
            scope.launch {
                val read = withContext(Dispatchers.IO) { readPicture(context, uri) }
                reads = false
                if (read == null) Says.say(tr("Could not upload image."), "exclamationmark.triangle") else choose(ProfileActions.Picture.Own(read))
            }
        }
    }
    LinesPage(tr("Choose an avatar"), back) {
        Lines {
            Line(tr("Upload photo"), start = { Symbol("photo") }, busy = reads) {
                runCatching { photos.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }.onFailure { Says.say(tr("Could not upload image."), "exclamationmark.triangle") }
            }
            if (taken || worn != null) Line(tr("common.remove"), start = { Symbol("xmark") }) { choose(null) }
        }
        @Composable
        fun face(address: String, name: String) {
            val on = !taken && worn == address
            val ring by animateFloatAsState(if (on) 1f else 0f, Motion.quick.here(), label = "ring")
            Box(
                Modifier.press(label = null) { choose(ProfileActions.Picture.Bundled(address)) }.semantics { contentDescription = name; selected = on }
                    .border(2.5.dp, Theme.ink.copy(alpha = ring), CircleShape).padding(5.dp).size(72.dp).clip(CircleShape).background(cssColor(colour)),
            ) { Art("file:///android_asset$address", 72.dp, Modifier.fillMaxSize()) }
        }
        @Composable
        fun faces(all: List<Pair<String, String>>) = FlowRow(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Arrangement.spacedBy(8.dp)) { for ((address, name) in all) face(address, name) }
        if (kid) faces(Avatars.kids.mapIndexed { i, a -> a to tr("Kids avatar {number}", "number" to i + 1) })
        else for (g in Avatars.groups) Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(tr(g.name), Modifier.semantics { heading() }, style = Type.headline)
            faces(g.items)
        }
    }
}

/** A profile's ten colours, five in a row. */
@Composable
fun ColourRow(picked: String, pick: (String) -> Unit) {
    Column(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp).semantics { contentDescription = tr("Your color") }.selectableGroup(), Arrangement.spacedBy(4.dp)) {
        for (row in PROFILE_COLOURS.chunked(5)) Row(Modifier.fillMaxWidth()) {
            for ((hex, name) in row) {
                val on = hex.equals(picked, ignoreCase = true)
                val ring by animateFloatAsState(if (on) 1f else 0f, Motion.quick.here(), label = "ring")
                Box(Modifier.weight(1f).press { pick(hex) }.heightIn(min = 48.dp).semantics { contentDescription = tr(name); selected = on }, Alignment.Center) {
                    Box(Modifier.border(2.5.dp, Theme.ink.copy(alpha = ring), CircleShape).padding(5.dp).size(34.dp).background(cssColor(hex), CircleShape))
                }
            }
        }
    }
}

/** What a child's profile is held to. */
@Composable
fun KidRows(age: Int, minutes: Int?, enabled: Boolean = true, setAge: (Int) -> Unit, setMinutes: (Int?) -> Unit) {
    PickLine(tr("Age level"), (KID_AGES + age).distinct().sorted().map { it to "$it" }, age, enabled = enabled, pick = setAge)
    PickLine(tr("Daily watch time"), (DAILY_LIMITS + minutes).distinct().map { it to limitWords(it) }, minutes, enabled = enabled, pick = setMinutes)
}

internal fun limitWords(minutes: Int?): String = when (minutes) {
    null -> tr("No limit")
    30 -> tr("30 min")
    60 -> tr("1 hour")
    90 -> tr("1½ hr")
    120 -> tr("2 hr")
    180 -> tr("3 hr")
    else -> tr("{n} min", "n" to minutes)
}

/** What can be brought over from the primary, each switched on by itself. */
@Composable
fun BringRows(bring: ProfileBring, source: ProfileSource?, turned: (ProfileBring) -> Unit) {
    @Composable
    fun row(part: ProfileCopy.Part, label: String) = SwitchLine(label, part in bring.parts, enabled = source != null) { on -> if (on != (part in bring.parts)) turned(bring.turned(part, source)) }
    row(ProfileCopy.Part.Settings, tr("Settings"))
    row(ProfileCopy.Part.Addons, tr("Addons ({n})", "n" to (source?.addons?.size ?: 0)))
    row(ProfileCopy.Part.Watchlist, tr("Watchlist ({n})", "n" to (source?.saved?.size ?: 0)))
    row(ProfileCopy.Part.Watched, tr("Watched history"))
    row(ProfileCopy.Part.Places, tr("Continue watching"))
}
