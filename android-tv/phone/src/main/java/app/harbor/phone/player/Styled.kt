package app.harbor.phone.player

import android.content.Context
import android.os.Build
import android.system.Os
import android.util.Log
import android.view.View
import androidx.annotation.OptIn
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import io.github.peerless2012.ass.AssRender
import io.github.peerless2012.ass.media.AssHandler
import io.github.peerless2012.ass.media.AssHandlerConfig
import io.github.peerless2012.ass.media.type.AssRenderType
import io.github.peerless2012.ass.media.widget.AssSubtitleView
import java.io.File

/**
 * Subtitles with a layout of their own (ASS and SSA), drawn by libass with the fonts the file
 * brings, over the film rather than into it: HDR stays as it is. All others are Media3's.
 */
@OptIn(UnstableApi::class)
class Styled(private val context: Context) {
    init { PhoneFonts.tell(context) }
    val handler = AssHandler(AssRenderType.OVERLAY_OPEN_GL, AssHandlerConfig())

    fun start(player: ExoPlayer) = handler.init(player)
    fun view(): View = AssSubtitleView(context, handler)
    fun release() = handler.release()

    private var scaled: Pair<AssRender, Float>? = null
    /** How large the file's own words are drawn. A film that begins has a renderer of its own. */
    fun scale(by: Float) {
        val r = handler.render ?: return
        if (scaled == r to by) return
        r.setFontScale(by); scaled = r to by
    }

    companion object {
        fun isStyled(mime: String?) = mime == MimeTypes.TEXT_SSA
    }
}

/**
 * The phone's fonts for what a file doesn't bring. libass asks fontconfig, which without a list of its
 * own reads each of Android's 200 and more fonts again for every film, for seconds. This is the short
 * list, and a place to keep what it read.
 */
private object PhoneFonts {
    private val wanted = Regex("(Roboto|NotoSansCJK|NotoNaskhArabic-|NotoSans(Arabic|Hebrew|Thai|Devanagari|Bengali|Tamil|Telugu|Malayalam|Kannada|Gujarati|Gurmukhi|Symbols)-|DroidSans).*")
    private var told = false

    fun tell(context: Context) {
        if (told) return
        told = true
        runCatching {
            // An update of Android may bring other fonts.
            val home = File(context.noBackupFilesDir, "fonts-${Build.FINGERPRINT.hashCode()}")
            val list = File(home, "fonts.conf")
            if (!list.exists()) {
                context.noBackupFilesDir.listFiles { f -> f.name.startsWith("fonts-") }?.forEach { it.deleteRecursively() }
                val fonts = File(home, "fonts").apply { mkdirs() }
                File("/system/fonts").listFiles { f -> wanted.matches(f.name) }?.forEach { Os.symlink(it.path, File(fonts, it.name).path) }
                val read = File(home, "read").apply { mkdirs() }
                list.writeText(
                    """<?xml version="1.0"?><fontconfig><dir>$fonts</dir><cachedir>$read</cachedir>""" +
                        """<alias><family>sans-serif</family><prefer><family>Roboto</family></prefer></alias></fontconfig>""",
                )
            }
            Os.setenv("FONTCONFIG_FILE", list.path, true)
        }.onFailure { Log.w("HarborPlayer", "no list of fonts: ${it.javaClass.simpleName}") }
    }
}
