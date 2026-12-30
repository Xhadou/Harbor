package app.harbor.core.subtitles

import app.harbor.core.base.trKey
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlin.math.roundToInt

/** How the profile wants its subtitles drawn (sub-style.ts), and where they sit while the player's controls are up. */
data class SubtitleLook(
    val size: Double = 32.0,
    val color: String = "#FFFFFF",
    val borderColor: String = "#000000",
    val borderSize: Double = 0.0,
    val marginY: Double = 12.0,
    /** "left", "center", "right": as the settings name them; a page reads them as start and end. */
    val alignX: String = "center",
    val style: String = "shadow",
    val bold: Boolean = false,
    val opacity: Double = 1.0,
    val boxColor: String = "#000000",
    val boxOpacity: Double = 0.6,
    val spacing: Double = 0.0,
    val hideSdh: Boolean = false,
    val liftsAboveControls: Boolean = true,
    /** By its stored name: "inter", "serif", "custom:…". */
    val font: String = "inter",
    /** What happens to a subtitle's own look: "no" keeps it, "font" changes only its typeface, "scale" its size too, "force" and "strip" put this look in its place. */
    val own: String = "no",
    val customFont: String? = null,
) {
    /** The part of the drawing area the video leaves above and below itself, in pixels. */
    data class Area(val height: Double, val top: Double, val bottom: Double)

    /** The family a stored font name stands for. */
    val family: String
        get() = when (font) {
            "arabic" -> "Vazirmatn"
            "serif" -> "serif"
            "rounded" -> "Fredoka"
            "system" -> "sans-serif"
            else -> customFont ?: "Inter"
        }

    /** Whether the notes for the hard of hearing can be told from what is said (sdh-filter.ts). */
    fun hidesNotes(lang: String?, forced: Boolean): Boolean = hideSdh && !forced && SubLang.base(SubLang.normalize(lang)) !in otherLetters

    /** Subtitles with a look of their own keep the size they were made in. */
    val keepsOwnSize: Boolean get() = own == "no" || own == "font"

    fun scale(share: Double): Double = (size / 32).coerceIn(0.4, 4.0) * share

    /**
     * Where the lines sit, percent from the top, with the lowest `coverShare` of the window under the controls.
     * Subtitles that carry their own layout (`styled`) stay where they were put unless the controls reach them.
     */
    fun position(coverShare: Double, area: Area?, styled: Boolean): Double {
        val base = if (styled) 100.0 else 100 - marginY
        val clear = if (liftsAboveControls) clearance(coverShare, area) else 0.0
        if (clear <= 0) return base
        // The margin (in 720-line pixels) is left below that place, so the lift covers the rest.
        val margin = minOf(marginY / 720, 0.9)
        val raise = (clear / 100 - margin) / (1 - margin)
        return minOf(base, (100 - raise * 100).coerceIn(0.0, 100.0))
    }

    /** Only those with a layout of their own that is put aside may use the black bars (sub-style.ts `subUsesMargins`). */
    fun usesBars(codec: String?): Boolean = (codec == "ass" || codec == "ssa") && own != "no" && own != "font"

    companion object {
        /** The faces to choose from; the viewer's own fonts come after them. */
        val fonts = listOf("inter" to trKey("Inter"), "system" to trKey("System"), "rounded" to trKey("Rounded"), "serif" to trKey("Serif"), "arabic" to trKey("Arabic"))

        private val otherLetters = "ar he iw fa ur ru uk bg sr mk be el hy ka th km lo ja zh yue ko hi bn ta te ml kn mr gu pa si am yi".split(' ').toSet()

        /** Percent of the video, from its bottom, that the controls cover. Letterbox bars already under them need no lift. */
        fun clearance(coverShare: Double, area: Area?): Double {
            if (coverShare <= 0) return 0.0
            if (area == null || area.height <= 0) return minOf(coverShare * 100 + 1, 100.0)
            val video = area.height - maxOf(0.0, area.top) - maxOf(0.0, area.bottom)
            val covered = coverShare * area.height - maxOf(0.0, area.bottom)
            if (video <= 0 || covered <= 0) return 0.0
            return minOf(covered / video * 100 + 1, 100.0)
        }

        /** #AARRGGBB as an Android colour. */
        fun color(hex: String, opacity: Double): Int {
            val rgb = hex.takeIf { it.startsWith("#") && it.length == 7 }?.substring(1)?.toIntOrNull(16) ?: 0xFFFFFF
            return ((opacity.coerceIn(0.0, 1.0) * 255).roundToInt() shl 24) or rgb
        }

        fun of(settings: JsonObject?): SubtitleLook {
            val d = SubtitleLook()
            if (settings == null) return d
            fun text(k: String) = (settings[k] as? JsonPrimitive)?.takeIf { it.isString }?.content
            fun flag(k: String) = (settings[k] as? JsonPrimitive)?.takeIf { !it.isString }?.content?.toBooleanStrictOrNull()
            fun between(k: String, low: Double, high: Double, fallback: Double) =
                ((settings[k] as? JsonPrimitive)?.takeIf { !it.isString }?.content?.toDoubleOrNull() ?: fallback).coerceIn(low, high)
            val font = text("subFontFamily") ?: d.font
            val custom = if (!font.startsWith("custom:")) null else {
                val mine = (settings["customFonts"] as? JsonArray)?.filterIsInstance<JsonObject>()
                    ?.firstOrNull { (it["id"] as? JsonPrimitive)?.content == font.drop(7) }
                ((mine?.get("family") ?: mine?.get("name")) as? JsonPrimitive)?.takeIf { it.isString }?.content
            }
            var own = text("subAssOverride")?.takeIf { it in listOf("no", "scale", "font", "force", "strip") } ?: d.own
            // The released app's "Match my size" beside the file's look.
            if (own == "no" && flag("subAssNormalizeSize") == true) own = "scale"
            return SubtitleLook(
                size = between("subFontSize", 1.0, 200.0, d.size),
                color = text("subFontColor") ?: d.color,
                borderColor = text("subBorderColor") ?: d.borderColor,
                borderSize = between("subBorderSize", 0.0, 20.0, d.borderSize),
                marginY = between("subMarginY", 0.0, 100.0, d.marginY),
                alignX = text("subAlignX")?.takeIf { it in listOf("left", "center", "right") } ?: d.alignX,
                style = text("subStyle") ?: d.style,
                bold = flag("subBold") ?: d.bold,
                opacity = between("subOpacity", 0.1, 1.0, d.opacity),
                boxColor = text("subBoxColor") ?: d.boxColor,
                boxOpacity = between("subBoxOpacity", 0.0, 1.0, d.boxOpacity),
                spacing = between("subLineSpacing", -10.0, 50.0, d.spacing),
                hideSdh = flag("subHideSdh") ?: d.hideSdh,
                liftsAboveControls = flag("subLiftAboveControls") ?: d.liftsAboveControls,
                font = font, own = own, customFont = custom,
            )
        }
    }
}

internal val bracketed = Regex("""\[[^\[\]]*]|\([^()a-z\p{Ll}]*\p{Lu}[^()a-z\p{Ll}]*\)""")
internal val speaker = Regex("""(?m)^(\s*(?:-\s*)?)\p{Lu}[\p{Lu}\d .'#&]+:[ \t]*""")

/** A line without its notes for the hard of hearing, by mpv's rules (`sub-filter-sdh`): brackets, capitals in round ones and who speaks. */
fun withoutNotes(text: String): String =
    text.replace(bracketed, "").replace(speaker, "$1").lines().map { it.trim() }.filter { l -> l.any { it != '-' && !it.isWhitespace() } }.joinToString("\n")
