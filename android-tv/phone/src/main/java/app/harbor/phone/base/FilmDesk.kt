package app.harbor.phone.base

import androidx.compose.runtime.staticCompositionLocalOf
import app.harbor.phone.player.FilmHost

/** What the player asks of the app; null in the gallery, where nothing plays. */
val LocalFilmHost = staticCompositionLocalOf<FilmHost?> { null }
