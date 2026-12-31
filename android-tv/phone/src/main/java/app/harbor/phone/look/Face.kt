package app.harbor.phone.look

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.Base64
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import app.harbor.phone.base.LocalApp
import app.harbor.phone.pages.start.Wash
import app.harbor.tv.TvProfile
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

/** A profile's picture, or its letter on its colour. */
@Composable
fun Face(profile: TvProfile, modifier: Modifier = Modifier, size: Dp = 96.dp) {
    val avatar = profile.avatar
    val url = profile.avatarUri ?: avatar?.takeIf { it.startsWith("http") }
    val own = LocalApp.current?.app?.pictures?.file(profile.syncId)
    val inline = remember(avatar, own) { own?.let { ownPicture(it.first) } ?: avatar?.let(::inlinePicture) }
    Box(modifier.size(size).clip(CircleShape).background(cssColor(profile.color)).clearAndSetSemantics { }, Alignment.Center) {
        when {
            inline != null -> Image(remember(inline) { inline.asImageBitmap() }, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            url != null -> Art(url, size, Modifier.fillMaxSize())
            // As large as the face, whatever the phone's font size is.
            else -> BasicText(profile.name.take(1).uppercase(), style = Type.title.semibold.copy(color = Color.White, fontSize = with(LocalDensity.current) { (size * 0.42f).toSp() }, lineHeight = 1.2.em))
        }
    }
}

/**
 * Whether a profile's colour is seen at all: behind its letter, or through a picture that leaves room for it.
 * `url`: the picture where it has to be read first; until then the answer is the one before.
 */
@Composable
internal fun showsColour(picture: Bitmap?, url: String?): Boolean {
    val context = LocalContext.current
    return produceState(picture == null && url == null, picture, url) {
        value = withContext(Dispatchers.Default) {
            val face = picture ?: url?.let { Pictures.get(context, it, 96) }
            if (face == null) url == null else Wash.letsThrough(face)
        }
    }.value
}

@Composable
internal fun showsColour(p: TvProfile): Boolean {
    val own = LocalApp.current?.app?.pictures?.file(p.syncId)
    val inline = remember(p.avatar, own) { own?.let { ownPicture(it.first) } ?: p.avatar?.let(::inlinePicture) }
    return showsColour(inline, p.avatarUri ?: p.avatar?.takeIf { it.startsWith("http") })
}

/** One from the phone's own photos, kept small beside the app ([app.harbor.tv.OwnPictures]). */
internal fun ownPicture(file: File): Bitmap? = runCatching { BitmapFactory.decodeFile(file.path) }.getOrNull()

/** A picture that is written out in the profile itself ("data:image/…;base64,"). */
internal fun inlinePicture(avatar: String): Bitmap? = avatar.takeIf { it.startsWith("data:image/") }?.substringAfter("base64,", "")?.takeIf { it.isNotEmpty() }?.let { text ->
    runCatching { Base64.decode(text, Base64.DEFAULT).let { BitmapFactory.decodeByteArray(it, 0, it.size) } }.getOrNull()
}
