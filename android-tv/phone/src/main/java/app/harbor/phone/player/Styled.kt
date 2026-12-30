package app.harbor.phone.player

import android.content.Context
import android.os.Build
import android.system.Os
import android.util.Log
import android.view.View
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.Consumer
import androidx.media3.common.util.ParsableByteArray
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.extractor.DefaultExtractorsFactory
import androidx.media3.extractor.ExtractorOutput
import androidx.media3.extractor.ExtractorsFactory
import androidx.media3.extractor.TrackOutput
import androidx.media3.extractor.mkv.MatroskaExtractor
import androidx.media3.extractor.text.CuesWithTiming
import androidx.media3.extractor.text.SubtitleParser
import app.harbor.core.subtitles.styledEventWithoutNotes
import app.harbor.core.subtitles.styledFileWithoutNotes
import io.github.peerless2012.ass.AssRender
import io.github.peerless2012.ass.media.AssHandler
import io.github.peerless2012.ass.media.AssHandlerConfig
import io.github.peerless2012.ass.media.extractor.AssMatroskaExtractor
import io.github.peerless2012.ass.media.parser.AssSubtitleParserFactory
import io.github.peerless2012.ass.media.text.AssSubtitleExtractorOutput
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

    /** Whether a subtitle's notes for the hard of hearing are to go. Asked while the file is read, on its thread. */
    @Volatile var bare: (Format) -> Boolean = { false }

    private val parsers = AssSubtitleParserFactory(handler)

    /** For subtitles that come as a file of their own. */
    val beside: SubtitleParser.Factory = object : SubtitleParser.Factory by parsers {
        override fun create(format: Format): SubtitleParser {
            val parser = parsers.create(format)
            return if (isStyled(format.sampleMimeType)) BareFile(parser) { bare(format) } else parser
        }
    }

    /** For those inside the film. */
    val files = ExtractorsFactory {
        DefaultExtractorsFactory().createExtractors().also { all ->
            for (i in all.indices) if (all[i] is MatroskaExtractor) all[i] = BareMatroska(parsers, handler) { bare(it) }
        }
    }

    companion object {
        fun isStyled(mime: String?) = mime == MimeTypes.TEXT_SSA
    }
}

@OptIn(UnstableApi::class)
private class BareFile(private val parser: SubtitleParser, private val bare: () -> Boolean) : SubtitleParser by parser {
    override fun parse(data: ByteArray, offset: Int, length: Int, options: SubtitleParser.OutputOptions, output: Consumer<CuesWithTiming>) {
        if (!bare()) return parser.parse(data, offset, length, options, output)
        val left = styledFileWithoutNotes(String(data, offset, length, Charsets.UTF_8)).toByteArray()
        parser.parse(left, 0, left.size, options, output)
    }
}

/** libass is handed each line as the film is read, so that is where the notes come out of it. */
@OptIn(UnstableApi::class)
private class BareMatroska(parsers: SubtitleParser.Factory, handler: AssHandler, private val bare: (Format) -> Boolean) : AssMatroskaExtractor(parsers, handler) {
    private val line = subtitleSampleField.get(this) as ParsableByteArray

    override fun startMasterElement(id: Int, contentPosition: Long, contentSize: Long) {
        val mine = extractorOutput.get(this) as? Bare
        // The library looks for its own output here, and would put a second one around this.
        if (mine != null) extractorOutput.set(this, mine.to)
        super.startMasterElement(id, contentPosition, contentSize)
        val now = extractorOutput.get(this)
        if (now is AssSubtitleExtractorOutput) extractorOutput.set(this, mine ?: Bare(now))
    }

    private inner class Bare(val to: ExtractorOutput) : ExtractorOutput by to {
        override fun track(id: Int, type: Int): TrackOutput = to.track(id, type).let { if (type == C.TRACK_TYPE_TEXT) Lines(it) else it }
    }

    private inner class Lines(private val to: TrackOutput) : TrackOutput by to {
        private var styled: Format? = null

        override fun format(format: Format) { styled = format.takeIf { Styled.isStyled(it.sampleMimeType) }; to.format(format) }

        override fun sampleMetadata(timeUs: Long, flags: Int, size: Int, offset: Int, cryptoData: TrackOutput.CryptoData?) {
            if (styled?.let(bare) == true) {
                val left = styledEventWithoutNotes(String(line.data, 0, line.limit(), Charsets.UTF_8), COMMAS).toByteArray()
                if (left.size < line.limit()) { left.copyInto(line.data); line.setLimit(left.size) }
            }
            to.sampleMetadata(timeUs, flags, size, offset, cryptoData)
        }
    }

    private companion object {
        /** Media3 writes "Dialogue: start,end," before the event's own eight fields. */
        const val COMMAS = 10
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
