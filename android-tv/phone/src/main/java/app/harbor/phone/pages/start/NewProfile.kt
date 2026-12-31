package app.harbor.phone.pages.start

import android.graphics.BitmapFactory
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import app.harbor.core.base.tr
import app.harbor.phone.base.PhoneParts
import app.harbor.phone.look.Art
import app.harbor.phone.look.Detents
import app.harbor.phone.look.HarborSheet
import app.harbor.phone.look.Line
import app.harbor.phone.look.Lines
import app.harbor.phone.look.LinesPage
import app.harbor.phone.look.MainButton
import app.harbor.phone.look.OverPage
import app.harbor.phone.look.PickLine
import app.harbor.phone.look.SheetSteps
import app.harbor.phone.look.SwitchLine
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Type
import app.harbor.phone.look.cssColor
import app.harbor.phone.look.press
import app.harbor.phone.look.semibold
import app.harbor.phone.look.showsColour
import app.harbor.phone.pages.settings.Avatars
import app.harbor.phone.pages.settings.BringRows
import app.harbor.phone.pages.settings.ColourRow
import app.harbor.phone.pages.settings.KidRows
import app.harbor.phone.pages.settings.PicturePage
import app.harbor.phone.pages.settings.inTurn
import app.harbor.tv.AppModel
import app.harbor.tv.Capability
import app.harbor.tv.PROFILE_COLOURS
import app.harbor.tv.ProfileActions
import app.harbor.tv.ProfileBring
import app.harbor.tv.ProfileDraft
import app.harbor.tv.ProfileSource
import app.harbor.tv.TvProfile
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

/** What the new-profile form holds; nothing is saved before "Create profile", and nothing of it is written anywhere. */
class ProfileForm(taken: List<String>) {
    var draft by mutableStateOf(ProfileDraft(PROFILE_COLOURS.map { it.first }.let { all -> all.firstOrNull { c -> taken.none { it.equals(c, ignoreCase = true) } } ?: all[taken.size % all.size] }))
    /** One of its own; it stays on this phone. */
    var picture by mutableStateOf<ByteArray?>(null)
        private set
    var pin by mutableStateOf<String?>(null)
    /** A child's PIN is asked for on the way in too. */
    var opens by mutableStateOf(true)
    var bring by mutableStateOf(ProfileBring())
    var source by mutableStateOf<ProfileSource?>(null)
    var busy by mutableStateOf(false)
    val ready: Boolean get() = draft.ready && !busy

    fun wear(p: ProfileActions.Picture?) {
        picture = (p as? ProfileActions.Picture.Own)?.png
        draft = draft.copy(avatar = (p as? ProfileActions.Picture.Bundled)?.address)
    }

    /** A child wears one of the children's pictures; a PIN set for one kind isn't the other's. */
    fun turnKid(on: Boolean) {
        if (on == (draft.kid != null)) return
        draft = draft.copy(kid = if (on) ProfileDraft.Kid() else null)
        wear(if (on) ProfileActions.Picture.Bundled(Avatars.kids.first()) else null)
        pin = null; opens = true
    }
}

/** "New profile": one form for all of it. Put away with a swipe it is there again as it was; its cross empties it. */
@Composable
fun NewProfileSheet(parts: PhoneParts, open: Boolean, close: () -> Unit, made: (TvProfile) -> Unit) {
    val app = parts.app
    var form by remember { mutableStateOf<ProfileForm?>(null) }
    LaunchedEffect(open) {
        if (!open) return@LaunchedEffect
        app.profileActions.note = null
        val f = form ?: ProfileForm(app.profiles.map { it.color }).also { form = it }
        val main = app.profiles.firstOrNull { it.isPrimary } ?: return@LaunchedEffect
        if (f.source == null) f.source = app.profileActions.source(main)
    }
    HarborSheet(open, close, Detents.Large) {
        val f = form ?: return@HarborSheet
        var pictures by remember { mutableStateOf(false) }
        SheetSteps(pictures, if (pictures) 1 else 0, { pictures = false }) { chooses ->
            if (chooses) PicturePage(f.draft.kid != null, f.draft.colour, f.draft.avatar, f.picture != null, { pictures = false }, f::wear)
            else Form(app, f, { form = null; close() }, { pictures = true }) {
                if (!f.ready) return@Form
                f.busy = true
                // Goes on to its end when the sheet is put away: a profile isn't left half made.
                parts.scope.launch {
                    val p = try { app.inTurn { app.profileActions.create(f.draft, f.picture, f.pin, f.opens, f.bring) } } finally { f.busy = false }
                    if (p == null) { if (app.profileActions.note == null) app.profileActions.note = tr("Couldn't save the change. Try again.") }
                    else { if (form === f) form = null; close(); made(p) }
                }
            }
        }
    }
}

@Composable
private fun Form(app: AppModel, form: ProfileForm, close: () -> Unit, pictures: () -> Unit, create: () -> Unit) {
    val focus = LocalFocusManager.current
    var pinning by remember { mutableStateOf(false) }
    val draft = form.draft
    val kid = draft.kid
    val main = app.profiles.firstOrNull { it.isPrimary }
    val own = ownPicture(form)
    LinesPage(tr("profile.new"), close, symbol = "xmark") {
        Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp), Alignment.CenterHorizontally) {
            FormFace(form, pictures)
            GateField(draft.name, tr("Display name"), next = ImeAction.Done, enter = { focus.clearFocus() }) { form.draft = draft.copy(name = it.take(40)) }
        }
        AnimatedVisibility(showsColour(own, draft.avatar?.let { "file:///android_asset$it" })) {
            Lines(head = tr("Your color")) { ColourRow(draft.colour) { form.draft = form.draft.copy(colour = it) } }
        }
        if (app.accountEdits.allows(Capability.OtherProfiles)) Lines(foot = tr("A safe, simple space: kid-friendly titles, big art, one-tap play, and a watch-time limit.")) {
            SwitchLine(tr("Kids profile"), kid != null, change = form::turnKid)
            if (kid != null) KidRows(kid.age, kid.minutes, setAge = { form.draft = draft.copy(kid = kid.copy(age = it)) }, setMinutes = { form.draft = draft.copy(kid = kid.copy(minutes = it)) })
        }
        Lines(
            head = if (kid != null) tr("Parent PIN") else tr("Profile PIN"),
            foot = if (kid != null) tr("Asked for to leave this profile, to allow more watch time and to delete it.") else if (form.pin == null) tr("Pick a 4-digit PIN to lock this profile.") else tr("4-digit PIN is set."),
        ) {
            Line(if (form.pin == null) tr("Set PIN") else tr("Change PIN")) { focus.clearFocus(); pinning = true }
            if (form.pin != null) {
                if (kid != null) SwitchLine(tr("Also ask before opening"), form.opens) { form.opens = it }
                Line(tr("Take the PIN off"), danger = true) { form.pin = null }
            }
        }
        if (kid == null && main != null) {
            Lines(foot = if (draft.shares) tr("The same addons as the primary profile, and its Stremio account if it has one.") else tr("This profile's addons are set up by themselves.")) {
                PickLine(tr("Addons"), listOf(true to tr("Share with {name}", "name" to main.name), false to tr("Use its own addons")), draft.shares) { form.draft = draft.copy(shares = it) }
            }
            if (!draft.shares) Lines(head = tr("Start with data from {name}", "name" to main.name), foot = tr("Copied once. Afterwards this profile keeps its own copy.")) { BringRows(form.bring, form.source) { form.bring = it } }
        }
        said(app.profileActions.note)?.let { GateWhy(it) }
        MainButton(tr("Create profile"), busy = form.busy, enabled = draft.ready) { focus.clearFocus(); create() }
    }
    if (pinning) OverPage({ pinning = false }) {
        NewPin(if (kid != null) tr("Set a parent PIN") else tr("Set a PIN"), if (kid != null) tr("Pick a 4-digit PIN only you know.") else tr("Pick a 4-digit PIN. You'll be asked for it before this profile opens."), { pinning = false }) { form.pin = it; pinning = false }
    }
}

@Composable
private fun ownPicture(form: ProfileForm) = remember(form.picture) { form.picture?.let { runCatching { BitmapFactory.decodeByteArray(it, 0, it.size) }.getOrNull() } }

/** What the profile will look like, and the way to its pictures. */
@Composable
private fun FormFace(form: ProfileForm, go: () -> Unit) {
    val draft = form.draft
    val own = ownPicture(form)
    Box(Modifier.press(go = go).semantics { contentDescription = tr("Choose an avatar") }) {
        Box(Modifier.size(104.dp).clip(CircleShape).background(cssColor(draft.colour)).clearAndSetSemantics { }, Alignment.Center) {
            when {
                own != null -> Image(remember(own) { own.asImageBitmap() }, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                draft.avatar != null -> Art("file:///android_asset${draft.avatar}", 104.dp, Modifier.fillMaxSize())
                draft.ready -> BasicText(draft.name.trim().take(1).uppercase(), style = Type.title.semibold.copy(color = Color.White, fontSize = with(LocalDensity.current) { 44.dp.toSp() }, lineHeight = 1.2.em))
                else -> Symbol("person.fill", size = 52.dp, tint = Color.White)
            }
        }
        Box(Modifier.align(Alignment.BottomEnd).size(32.dp).background(Color.White, CircleShape), Alignment.Center) { Symbol("pencil", size = 18.dp, tint = Color.Black) }
    }
}
