package app.harbor.core.titles

import app.harbor.core.base.trKey
import kotlinx.serialization.json.JsonObject
import kotlin.math.roundToInt

/** A list of titles that a name under Information opens. */
data class FactLink(val name: String, val kind: Kind, val id: String) {
    enum class Kind { network, studio, country, language, genre }
}

/** Who made a title, and the facts under Information on its page (tmdb-details.ts, info-block.tsx). */
data class TitleFacts(
    /** "movie" or "tv": what the links list. */
    val kind: String,
    val credits: List<Credit>,
    val lines: List<Line>,
    val services: List<Service>,
    /** Animation from Japan. */
    val isAnime: Boolean,
) {
    /** People who did one job: "Director" with one of them, "Writers" with several. */
    data class Credit(val label: String, val people: List<Named>)

    /** A person or company; number 0 where only the name is known. */
    data class Named(val number: Int, val name: String, val photo: String? = null)

    sealed interface Value {
        data class Text(val text: String) : Value
        /** Shown with "{n} episodes" after it. */
        data class Seasons(val number: Int, val episodes: Int) : Value
        data class Votes(val score: String, val count: Int) : Value
        data class Links(val links: List<FactLink>) : Value
        /** The work it is based on. */
        data class Source(val adaptation: Adaptation) : Value
        /** What it was made with; the first of these lines names the page it is from. */
        data class Made(val words: List<String>, val page: String?) : Value
        data class Talks(val talks: List<PodcastTalk>) : Value
    }

    data class Line(val label: String, val value: Value)

    /** A streaming service that has the title in the profile's country. */
    data class Service(
        val id: Int,
        val name: String,
        val logo: String? = null,
        /** TMDB's page that leads to the service. */
        val link: String? = null,
        /** A file in "Lists/services", for one that Kitsu names. */
        val mark: String? = null,
    )

    /** Information with the rest in it, where the released app has it (info-block.tsx). */
    fun lines(b: TitleBackground?): List<Line> {
        if (b == null) return lines
        val out = lines.toMutableList()
        fun put(new: List<Line>, vararg before: String) {
            val at = out.indexOfFirst { it.label in before }
            out.addAll(if (at < 0) out.size else at, new)
        }
        b.adaptation?.let { put(listOf(Line(trKey("Based on"), Value.Source(it))), "Genres", "Budget", "Revenue", "Rating") }
        var rest = b.production?.lines.orEmpty().mapIndexed { i, l -> Line(l.first, Value.Made(l.second, if (i == 0) b.production?.page else null)) }
        if (b.talks.isNotEmpty()) rest = rest + Line(trKey("Discussed on"), Value.Talks(b.talks))
        put(rest, "Rating")
        return out
    }

    /** What TMDB's visitors gave it. */
    val vote: Double? get() = lines.firstNotNullOfOrNull { (it.value as? Value.Votes)?.score?.toDoubleOrNull() }

    companion object {
        private val writing = setOf("Writer", "Screenplay", "Story", "Teleplay", "Author", "Novel", "Original Story", "Original Series Creator")

        /** Who directed, created and wrote it, without the rest of the crew. */
        fun makers(all: List<Credit>): List<Credit> =
            all.filter { it.label in setOf("Director", "Directors", "Creator", "Creators", "Writer", "Writers") }

        /** From TMDB's answer for the title, with its credits and watch/providers. */
        fun from(raw: JsonObject, kind: String, region: String) = TitleFacts(
            kind, credits(raw), lines(raw, kind), services(raw["watch/providers"], region),
            raw["original_language"].content == "ja" && raw.objects("genres").any { it["id"].int == 16 },
        )

        private fun credits(raw: JsonObject): List<Credit> {
            // A series' crew over all its seasons, where there is one; each with several jobs.
            val crew = raw["aggregate_credits"].objects("crew").ifEmpty { raw["credits"].objects("crew") }
            fun who(o: JsonObject) = o["name"].content?.let { Named(o["id"].int ?: 0, it, o["profile_path"].content?.let { p -> tmdbImage(p, "w185") }) }
            fun did(job: (String) -> Boolean) = crew.filter { c ->
                c.objects("jobs").mapNotNull { it["job"].content }.ifEmpty { listOfNotNull(c["job"].content) }.any(job)
            }.mapNotNull(::who).distinctBy { it.name }
            val directors = did { it == "Director" }
            val writers = did { it in writing }
            val editors = did { it == "Editor" }
            val creators = raw.objects("created_by").mapNotNull(::who)
            // Producers and the rest stand beside those who made it, never alone.
            if (directors.isEmpty() && creators.isEmpty() && writers.isEmpty()) return emptyList()
            return listOf(
                Credit(if (directors.size == 1) trKey("Director") else trKey("Directors"), directors),
                Credit(if (creators.size == 1) trKey("Creator") else trKey("Creators"), creators),
                Credit(if (writers.size == 1) trKey("Writer") else trKey("Writers"), writers.take(6)),
                Credit(trKey("Producers"), did { it == "Producer" || it == "Executive Producer" }.take(6)),
                Credit(trKey("Cinematography"), did { it == "Director of Photography" || it == "Cinematography" }),
                Credit(trKey("Music"), did { it == "Original Music Composer" || it == "Music" }),
                Credit(if (editors.size == 1) trKey("Editor") else trKey("Editors"), editors),
            ).filter { it.people.isNotEmpty() }
        }

        private fun lines(raw: JsonObject, kind: String): List<Line> {
            val out = mutableListOf<Line>()
            fun say(label: String, text: String?) { if (text != null) out.add(Line(label, Value.Text(text))) }
            fun list(label: String, links: List<FactLink>) { if (links.isNotEmpty()) out.add(Line(label, Value.Links(links))) }
            fun companies(key: String, most: Int, opens: FactLink.Kind) = raw.objects(key).mapNotNull { o ->
                val n = o["name"].content ?: return@mapNotNull null
                o["id"].int?.let { FactLink(n, opens, it.toString()) }
            }.take(most)
            say(trKey("Status"), raw["status"].content)
            if (kind == "tv") {
                val seasons = raw.objects("seasons").count { (it["season_number"].int ?: 0) > 0 && (it["episode_count"].int ?: 0) > 0 }
                val number = raw["number_of_seasons"].int ?: seasons
                if (number > 0) out.add(Line(trKey("Seasons"), Value.Seasons(number, raw["number_of_episodes"].int ?: 0)))
                say(trKey("First aired"), raw["first_air_date"].content)
                say(trKey("Last aired"), raw["last_air_date"].content)
                list(trKey("Networks"), companies("networks", 4, FactLink.Kind.network))
            }
            list(trKey("Studio"), companies("production_companies", 3, FactLink.Kind.studio))
            list(trKey("Country"), raw.objects("production_countries").mapNotNull { c ->
                val iso = c["iso_3166_1"].content ?: return@mapNotNull null
                c["name"].content?.let { FactLink(it, FactLink.Kind.country, iso) }
            })
            // The one it was made in. The list of those spoken comes in TMDB's order, and stands in only where that isn't said.
            val spoken = raw.objects("spoken_languages")
            val made = raw["original_language"].content
            val tongue = if (made == null) spoken.firstOrNull() else spoken.firstOrNull { it["iso_639_1"].content == made }
            list(trKey("Original language"), listOfNotNull((made ?: tongue?.get("iso_639_1").content)?.let { iso ->
                val name = tongue?.get("english_name").content ?: tongue?.get("name").content
                    ?: java.util.Locale.forLanguageTag(iso).getDisplayLanguage(java.util.Locale.ENGLISH).takeIf { it.isNotEmpty() && it != iso }
                name?.let { FactLink(it, FactLink.Kind.language, iso) }
            }))
            val first = raw["original_title"].content ?: raw["original_name"].content
            if (first != (raw["title"].content ?: raw["name"].content)) say(trKey("Original title"), first)
            list(trKey("Genres"), companies("genres", 20, FactLink.Kind.genre))
            say(trKey("Budget"), dollars(raw["budget"].num?.toLong()))
            say(trKey("Revenue"), dollars(raw["revenue"].num?.toLong()))
            raw["vote_average"].num?.takeIf { it > 0 }?.let { out.add(Line(trKey("Rating"), Value.Votes(oneDecimal(it), raw["vote_count"].int ?: 0))) }
            return out
        }

        /** "$1.8B", "$250M", "$750K" (format-money.ts). */
        fun dollars(n: Long?): String? {
            if (n == null || n <= 0) return null
            val d = n.toDouble()
            return when {
                n >= 1_000_000_000 -> "$" + oneDecimal(d / 1e9) + "B"
                n >= 1_000_000 -> "$${(d / 1e6).roundToInt()}M"
                else -> "$${(d / 1e3).roundToInt()}K"
            }
        }

        /** What streams it there, else in the US: by subscription, free or with ads (tmdb-watch.ts). */
        private fun services(raw: kotlinx.serialization.json.JsonElement?, region: String): List<Service> {
            val all = raw["results"]
            val r = all[region.ifEmpty { "US" }.uppercase()].obj ?: all["US"].obj ?: return emptyList()
            return listOf("flatrate", "free", "ads").flatMap { r.objects(it) }
                .sortedBy { it["display_priority"].int ?: 99 }
                .mapNotNull { p ->
                    val id = p["provider_id"].int ?: return@mapNotNull null
                    val name = p["provider_name"].content ?: return@mapNotNull null
                    val logo = p["logo_path"].content ?: return@mapNotNull null
                    Service(id, name, tmdbImage(logo, "w92"), r["link"].content)
                }.distinctBy { it.id }.take(8)
        }
    }
}
