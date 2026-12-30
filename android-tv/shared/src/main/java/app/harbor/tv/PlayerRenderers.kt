package app.harbor.tv

import android.content.Context
import androidx.annotation.OptIn
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultRenderersFactory

/**
 * What the player decodes and draws with: Media3's renderers, subtitles on [delay]'s clock, and
 * FFmpeg behind the TV's own decoders for sound it has none for (on many TVs Dolby and DTS).
 */
@OptIn(UnstableApi::class)
fun playerRenderers(context: Context, delay: SubtitleDelay): DefaultRenderersFactory =
    delayedTextRenderers(context, delay)
        // ON, not PREFER: the TV's decoder, or passthrough to a receiver, still comes first.
        .setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_ON)
