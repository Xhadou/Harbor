package app.harbor.phone.player

import android.content.Context
import android.view.View
import androidx.annotation.OptIn
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import io.github.peerless2012.ass.media.AssHandler
import io.github.peerless2012.ass.media.AssHandlerConfig
import io.github.peerless2012.ass.media.type.AssRenderType
import io.github.peerless2012.ass.media.widget.AssSubtitleView

/**
 * Subtitles with a layout of their own (ASS and SSA), drawn by libass with the fonts the file
 * brings, over the film rather than into it: HDR stays as it is. All others are Media3's.
 */
@OptIn(UnstableApi::class)
class Styled(private val context: Context) {
    val handler = AssHandler(AssRenderType.OVERLAY_OPEN_GL, AssHandlerConfig())

    fun start(player: ExoPlayer) = handler.init(player)
    fun view(): View = AssSubtitleView(context, handler)
    fun release() = handler.release()

    companion object {
        fun isStyled(mime: String?) = mime == MimeTypes.TEXT_SSA
    }
}
