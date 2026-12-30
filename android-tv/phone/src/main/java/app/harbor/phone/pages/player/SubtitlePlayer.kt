package app.harbor.phone.pages.player

import app.harbor.core.subtitles.SubtitleDeck
import app.harbor.core.subtitles.SubtitleLook
import kotlinx.serialization.json.JsonElement

/**
 * What the subtitles' panel needs of the player. [tracks], [delay] and [look] are read while drawing,
 * so they are to be snapshot state.
 */
interface SubtitlePlayer : SubtitleDeck {
    /** How much later than the picture the lines show, in seconds. */
    val delay: Double
    fun shift(to: Double)
    /** As the film draws them now. */
    val look: SubtitleLook
    /** Writes profile settings and draws by them at once; a null value puts that one back to its default. */
    fun change(settings: Map<String, JsonElement?>)
    /** The film rests while a page of Android's stands over it, and goes on after. */
    fun aside(on: Boolean)
}
