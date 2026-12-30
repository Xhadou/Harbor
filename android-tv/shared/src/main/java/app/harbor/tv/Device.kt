package app.harbor.tv

import android.app.ActivityManager
import android.content.Context
import android.hardware.display.DisplayManager
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.os.Build
import android.view.Display
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/** How much visual work this TV can take. The UI reads [Fx], never the tier directly. */
enum class Tier { LITE, STANDARD, PREMIUM }

/** What the UI is allowed to do at a tier. Each switch costs real GPU time on old Mali chips. */
data class Fx(
    val shadows: Boolean,
    val homeBackdrop: Boolean,
    val backdropGradients: Boolean,
    val crossfadeMs: Int,
    val lift: Float,
    val liftMs: Int,
    val imageScale: Float,
    /** Posters behind the opening mark. */
    val introWall: Boolean,
    /** Those posters drift, as on the Mac. */
    val introScroll: Boolean,
    /** The open rail fades off into the page instead of ending in a straight edge (a full-height gradient). */
    val railEdge: Boolean,
    /** Fade-through between screens: the old one out, then the new one in; they never overlap. */
    val fadeOutMs: Int,
    val fadeInMs: Int,
    /** Tallest trailer to fetch for a card ([Trailers.bigHeight] for larger ones). Every tier plays them (the owner's choice, 2026-12-09): a hardware decoder and one textured quad, which the oldest TV here affords. */
    val trailerHeight: Int,
    /** A poster opening wide into its preview, and closing back (the Mac's 680 and 560 ms at the top). */
    val previewOpenMs: Int,
    val previewCloseMs: Int,
    /** A new picture on the stage fading in over the last. */
    val stageFadeMs: Int = 420,
    /** The stage's picture settles from slightly large as it fades in. */
    val stageDrift: Boolean = false,
    /** The step that leaves a sign-in page and the one that comes are on the move together. Otherwise one waits for the other: half the drawing, and building the new one costs the old one no frames. */
    val stepsOverlap: Boolean = true,
)

fun fxFor(tier: Tier): Fx = when (tier) {
    Tier.LITE -> Fx(shadows = false, homeBackdrop = false, backdropGradients = false, crossfadeMs = 150, lift = 1.1f, liftMs = 170, imageScale = 1f, introWall = false, introScroll = false, railEdge = false, fadeOutMs = 120, fadeInMs = 200, trailerHeight = 720, previewOpenMs = 300, previewCloseMs = 240, stageFadeMs = 260, stepsOverlap = false)
    Tier.STANDARD -> Fx(shadows = true, homeBackdrop = true, backdropGradients = true, crossfadeMs = 220, lift = 1.1f, liftMs = 220, imageScale = 1f, introWall = true, introScroll = false, railEdge = true, fadeOutMs = 160, fadeInMs = 280, trailerHeight = 720, previewOpenMs = 440, previewCloseMs = 360, stageFadeMs = 480, stageDrift = true)
    Tier.PREMIUM -> Fx(shadows = true, homeBackdrop = true, backdropGradients = true, crossfadeMs = 360, lift = 1.1f, liftMs = 260, imageScale = 1.25f, introWall = true, introScroll = true, railEdge = true, fadeOutMs = 180, fadeInMs = 320, trailerHeight = 1080, previewOpenMs = 540, previewCloseMs = 440, stageFadeMs = 560, stageDrift = true)
}

class DeviceProfile(
    val tier: Tier,
    val ramMb: Int,
    val cores: Int,
    val sdk: Int,
    val glEs: Int,
    val displayHeight: Int,
    val refreshHz: Int,
    /** Largest frame height a hardware decoder takes for H.264/HEVC. */
    val maxVideoHeight: Int,
    val hevc: Boolean,
    val hevc10: Boolean,
    val av1: Boolean,
    val dolbyVision: Boolean,
    val displayHdr10: Boolean,
    val displayDolbyVision: Boolean,
    val passthroughEac3: Boolean,
    val passthroughAc3: Boolean,
    val passthroughDts: Boolean,
    val passthroughTrueHd: Boolean,
    /** Tallest VP9 a hardware decoder takes, or 0. YouTube has nothing above 1080p in H.264. */
    val vp9Height: Int = 0,
) {
    val fx: Fx get() = fxFor(tier)

    /** Tallest picture worth asking for on this TV. */
    val targetHeight: Int
        get() = when (tier) {
            Tier.LITE -> minOf(1080, maxVideoHeight)
            else -> minOf(maxOf(displayHeight, 1080), maxVideoHeight)
        }

    fun describe() = "${tier.name.lowercase()} · ${ramMb} MB · ${cores} cores · GLES ${glEs shr 16}.${glEs and 0xFFFF} · " +
        "${maxVideoHeight}p hevc=$hevc hevc10=$hevc10 av1=$av1 dv=$dolbyVision hdr10=$displayHdr10"
}

object Device {
    var profile by mutableStateOf<DeviceProfile?>(null)
        private set
    private var prefsKey = "tier_override"
    private const val CHOICE_KEY = "look_choice"

    /** For previews: `adb shell am start -n app.harbor.tv/.MainActivity --es tier premium`. Not saved. */
    fun preview(tier: Tier) {
        profile = profile?.copy(tier)
        previewing = true
    }
    /** A previewed tier is held: the emulator's slow frames would otherwise step it down at once. */
    private var previewing = false

    /** The look picked in Settings; null: Auto, what the TV can take. */
    var chosen by mutableStateOf<Tier?>(null)
        private set
    private var detectedTier = Tier.LITE
    /** What Auto gives: the detected tier, or lower after slow frames. */
    var auto by mutableStateOf(Tier.LITE)
        private set

    fun init(context: Context) {
        if (profile != null) return
        val prefs = context.getSharedPreferences("harbor", 0)
        val detected = detect(context)
        detectedTier = detected.tier
        val forced = prefs.getString(prefsKey, null)?.let { runCatching { Tier.valueOf(it) }.getOrNull() }
        // A saved demotion only ever lowers the tier: a TV that proved slow stays on the lighter look.
        auto = if (forced != null && forced.ordinal < detected.tier.ordinal) forced else detected.tier
        chosen = prefs.getString(CHOICE_KEY, null)?.let { runCatching { Tier.valueOf(it) }.getOrNull() }
        profile = detected.copy(chosen ?: auto)
    }

    /**
     * The look from Settings. A chosen look holds even if frames are slow; going back to Auto
     * forgets past demotions, so the TV is measured afresh.
     */
    fun choose(context: Context, tier: Tier?) {
        val p = profile ?: return
        val prefs = context.getSharedPreferences("harbor", 0).edit()
        if (tier == null) {
            prefs.remove(CHOICE_KEY).remove(prefsKey)
            auto = detectedTier
        } else {
            prefs.putString(CHOICE_KEY, tier.name)
        }
        prefs.apply()
        chosen = tier
        previewing = false
        profile = p.copy(tier ?: auto)
    }

    /** One step down when measured frames say the TV cannot keep up; remembered for next launch. */
    fun demote(context: Context): Boolean {
        val p = profile ?: return false
        if (p.tier == Tier.LITE || previewing || chosen != null) return false
        val lower = Tier.entries[p.tier.ordinal - 1]
        context.getSharedPreferences("harbor", 0).edit().putString(prefsKey, lower.name).apply()
        auto = lower
        profile = p.copy(lower)
        return true
    }

    private fun DeviceProfile.copy(tier: Tier) = DeviceProfile(
        tier, ramMb, cores, sdk, glEs, displayHeight, refreshHz, maxVideoHeight, hevc, hevc10, av1,
        dolbyVision, displayHdr10, displayDolbyVision, passthroughEac3, passthroughAc3, passthroughDts, passthroughTrueHd, vp9Height,
    )

    private fun detect(context: Context): DeviceProfile {
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val mem = ActivityManager.MemoryInfo().also { am.getMemoryInfo(it) }
        val ramMb = (mem.totalMem / (1024 * 1024)).toInt()
        val cores = Runtime.getRuntime().availableProcessors()
        val glEs = am.deviceConfigurationInfo.reqGlEsVersion

        val dm = context.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
        val display = dm.getDisplay(Display.DEFAULT_DISPLAY)
        val mode = display.mode
        @Suppress("DEPRECATION")
        val hdrTypes = display.hdrCapabilities?.supportedHdrTypes ?: IntArray(0)

        val codecs = MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.filter { !it.isEncoder && !isSoftware(it) }
        fun decoders(mime: String) = codecs.filter { c -> c.supportedTypes.any { it.equals(mime, true) } }
        fun height(c: MediaCodecInfo, mime: String) =
            runCatching { c.getCapabilitiesForType(mime).videoCapabilities.supportedHeights.upper }.getOrDefault(0)

        val hevcDecoders = decoders("video/hevc")
        val avcDecoders = decoders("video/avc")
        val maxHeight = (hevcDecoders.map { height(it, "video/hevc") } + avcDecoders.map { height(it, "video/avc") })
            .maxOrNull()?.coerceAtLeast(720)?.let { if (it >= 2160) 2160 else if (it >= 1080) 1080 else 720 } ?: 720
        val hevc10 = hevcDecoders.any { c ->
            runCatching {
                c.getCapabilitiesForType("video/hevc").profileLevels.any { it.profile == MediaCodecInfo.CodecProfileLevel.HEVCProfileMain10 }
            }.getOrDefault(false)
        }

        val vp9Height = decoders("video/x-vnd.on2.vp9").maxOfOrNull { height(it, "video/x-vnd.on2.vp9") } ?: 0

        val am2 = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val encodings = am2.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
            .filter { it.type == AudioDeviceInfo.TYPE_HDMI || it.type == AudioDeviceInfo.TYPE_HDMI_ARC }
            .flatMap { it.encodings.toList() }.toSet()

        val tier = when {
            am.isLowRamDevice || ramMb < 2300 || glEs < 0x30000 || (cores <= 4 && Build.VERSION.SDK_INT <= 28) -> Tier.LITE
            ramMb >= 3500 && cores >= 6 && glEs >= 0x30002 && Build.VERSION.SDK_INT >= 30 -> Tier.PREMIUM
            else -> Tier.STANDARD
        }
        return DeviceProfile(
            tier = tier, ramMb = ramMb, cores = cores, sdk = Build.VERSION.SDK_INT, glEs = glEs,
            displayHeight = mode.physicalHeight, refreshHz = mode.refreshRate.toInt(), maxVideoHeight = maxHeight,
            hevc = hevcDecoders.isNotEmpty(), hevc10 = hevc10, av1 = decoders("video/av01").isNotEmpty(),
            dolbyVision = decoders("video/dolby-vision").isNotEmpty(),
            displayHdr10 = hdrTypes.contains(Display.HdrCapabilities.HDR_TYPE_HDR10),
            displayDolbyVision = hdrTypes.contains(Display.HdrCapabilities.HDR_TYPE_DOLBY_VISION),
            passthroughEac3 = AudioFormat.ENCODING_E_AC3 in encodings,
            passthroughAc3 = AudioFormat.ENCODING_AC3 in encodings,
            passthroughDts = AudioFormat.ENCODING_DTS in encodings || AudioFormat.ENCODING_DTS_HD in encodings,
            passthroughTrueHd = AudioFormat.ENCODING_DOLBY_TRUEHD in encodings,
            vp9Height = vp9Height,
        )
    }

    private fun isSoftware(c: MediaCodecInfo): Boolean =
        if (Build.VERSION.SDK_INT >= 29) c.isSoftwareOnly
        else c.name.startsWith("OMX.google.") || c.name.startsWith("c2.android.")
}
