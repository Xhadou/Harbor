package app.harbor.core.titles

/** How sharp posters are drawn (poster-card-section.tsx). `share` is of the size it is shown at. */
enum class PosterQuality(val share: Double) {
    balanced(0.7), high(1.0), max(1.6);

    /** TMDB keeps each poster in several sizes. */
    fun address(url: String?): String? = when (this) {
        balanced -> tmdbSize(url, "w342")
        high -> url
        max -> tmdbSize(url, "original")
    }
}

/** A TMDB picture at another of its sizes; any other address as it is. */
fun tmdbSize(url: String?, size: String): String? = url?.replaceFirst(Regex("/t/p/[^/]+/"), "/t/p/$size/")

/** The picture behind a featured title (use-stable-asset.ts). */
fun heroArt(url: String?, full: Boolean): String? = tmdbSize(url, if (full) "original" else "w1280")
