package app.harbor.phone.base

import androidx.compose.runtime.staticCompositionLocalOf
import app.harbor.core.base.tr
import app.harbor.phone.look.backdrop
import app.harbor.tv.Meta

/** A picture without lettering, for where the title's name stands on it: a standing one, or a lying one. */
data class HeroPicture(val url: String?, val tall: Boolean)

/** What a hero's line says beyond what the card knows. */
data class HeroKnown(val years: String? = null, val length: String? = null, val genres: List<String> = emptyList())

/** One of the profile's collections, and whether the title is in it. */
data class CollectionMark(val id: String, val name: String, val has: Boolean)

/**
 * What cards, menus and big pictures ask of the app, and what they have it do. The app's own joins it to
 * the model; as it stands here nothing is known and nothing done, which is what the gallery uses.
 */
open class CardDesk {
    open val kid: Boolean get() = false
    /** The profile wants "Watched" said under posters. */
    open val tellsWatched: Boolean get() = true
    open fun isWatched(title: Meta): Boolean = false
    open fun isSaved(title: Meta): Boolean = false
    /** Every episode that is out was seen. */
    open fun isShowSeen(title: Meta): Boolean = false
    /** "Play", "Resume", "Play S1 E2". */
    open fun playWord(title: Meta): String = tr("Play")
    open fun play(title: Meta) {}
    open fun save(title: Meta, on: Boolean) {}
    /** A film, or all of a show that is out. */
    open fun mark(title: Meta, seen: Boolean) {}
    open fun collections(title: Meta): List<CollectionMark> = emptyList()
    open fun put(title: Meta, collection: String, on: Boolean) {}
    open fun newCollection(title: Meta) {}
    open fun share(title: Meta) {}
    /** Null while it isn't known, empty where there are none. */
    open fun trailers(title: Meta): List<String>? = emptyList()
    open fun playTrailer(title: Meta) {}
    /** The poster in the language Settings ask artwork in; null for the title's own. */
    open fun poster(title: Meta): String? = null
    /** Asks for what [poster] says. */
    open fun seekPoster(title: Meta) {}
    /** Null until it is known which it is: one doesn't turn into the other before anybody's eyes. */
    open fun portrait(title: Meta): HeroPicture? = null
    /** A lying picture without lettering; null until it is known. */
    open fun wide(title: Meta): String? = title.backdrop
    /** Asks for what [wide] says, and is back when it is known. */
    open suspend fun seek(title: Meta) {}
    open fun known(title: Meta): HeroKnown? = null
    /** Asks for what [portrait] and [known] say; `next`: it isn't on screen yet. */
    open suspend fun learn(title: Meta, next: Boolean = false) {}
}

val LocalCardDesk = staticCompositionLocalOf { CardDesk() }
