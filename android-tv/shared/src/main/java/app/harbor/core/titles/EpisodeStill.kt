package app.harbor.core.titles

private val tmdbSize = Regex("(image\\.tmdb\\.org/t/p/)[^/]+")
private val metahubSize = Regex("(episodes\\.metahub\\.space/.+)/w\\d+\\.jpg$")

/** An episode's still at the size wanted: TMDB and Stremio's art service keep several. */
fun episodeStill(url: String?, sharp: Boolean): String? {
    val size = if (sharp) "w780" else "w300"
    return url?.replace(tmdbSize) { it.groupValues[1] + size }?.replace(metahubSize) { "${it.groupValues[1]}/$size.jpg" }
}
