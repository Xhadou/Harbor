package app.harbor.core.library

import app.harbor.core.base.tr
import app.harbor.core.base.trKey
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

internal val movieGenreNames = listOf(
    "Action" to 28, "Adventure" to 12, "Animation" to 16, "Comedy" to 35, "Crime" to 80, "Documentary" to 99, "Drama" to 18,
    "Family" to 10751, "Fantasy" to 14, "History" to 36, "Horror" to 27, "Music" to 10402, "Mystery" to 9648, "Romance" to 10749,
    "Sci-Fi" to 878, "Thriller" to 53, "War" to 10752, "Western" to 37,
)
internal val showGenreNames = listOf(
    "Action & Adventure" to 10759, "Animation" to 16, "Comedy" to 35, "Crime" to 80, "Documentary" to 99, "Drama" to 18,
    "Mystery" to 9648, "Sci-Fi & Fantasy" to 10765, "War" to 10768,
)

/** `customCalendar` as the Calendar's filters read and change it (calendar/config); whatever else stands in it stays. */
data class CalendarChoices(val json: JsonObject = JsonObject(emptyMap())) {
    enum class Kind { movie, tv, anime }
    enum class Group(val key: String) { genres("genres"), services("watchProviders"), countries("originCountries"), people("trackedPeople") }
    enum class Trakt(val key: String) { anticipated("includeTraktAnticipated"), watchlist("includeTraktWatchlist") }

    data class Genre(val number: Int, val name: String, val kind: Kind) { val id: String get() = "${kind.name}:$number" }
    /** `photo` is TMDB's path of a person's photo, or its whole address. */
    data class Named(val number: Int, val name: String, val photo: String? = null) { val id: String get() = number.toString() }
    data class Country(val id: String, val name: String)

    fun shows(k: Kind): Boolean = json["mediaTypes"].jAt(k.name).jBool() != false
    fun has(t: Trakt): Boolean = json[t.key].jBool() ?: false
    fun has(g: Genre): Boolean = objects(Group.genres).any { it["id"].jInt() == g.number && it["mediaType"].jText() == g.kind.name }
    fun hasService(id: Int): Boolean = objects(Group.services).any { it["id"].jInt() == id }
    fun hasCountry(code: String): Boolean = code in (json[Group.countries.key].jStrings() ?: emptyList())
    val people: List<Named>
        get() = objects(Group.people).mapNotNull { o -> o["id"].jInt()?.let { Named(it, o["name"].jText().orEmpty(), o["profile"].jFull()) } }

    fun count(g: Group): Int = json[g.key].jList().size
    /** How many filters are on: what is shown of films, shows and anime isn't one. */
    val active: Int get() = Group.entries.sumOf { count(it) } + Trakt.entries.count { has(it) }

    /** The names of what is chosen in a group, as they were stored. */
    fun names(g: Group): List<String> =
        if (g == Group.countries) (json[g.key].jStrings() ?: emptyList()).map { c -> countries.firstOrNull { it.id == c }?.let { tr(it.name) } ?: c }
        else objects(g).mapNotNull { it["name"].jText() }

    private fun objects(g: Group): List<JsonObject> = json[g.key].jList().mapNotNull { it.jObj() }

    private fun with(key: String, value: JsonElement) = CalendarChoices(JsonObject(json + (key to value)))

    fun toggle(k: Kind): CalendarChoices {
        // All three are written, as the other apps expect to find them.
        val kinds = (json["mediaTypes"].jObj() ?: emptyMap<String, JsonElement>()) +
            Kind.entries.associate { it.name to JsonPrimitive(if (it == k) !shows(it) else shows(it)) }
        return with("mediaTypes", JsonObject(kinds))
    }

    fun toggle(t: Trakt): CalendarChoices = with(t.key, JsonPrimitive(!has(t)))

    fun toggle(g: Genre): CalendarChoices = flip(
        Group.genres, has(g),
        JsonObject(mapOf("id" to JsonPrimitive(g.number), "name" to JsonPrimitive(g.name), "mediaType" to JsonPrimitive(g.kind.name))),
    ) { it.jAt("id").jInt() == g.number && it.jAt("mediaType").jText() == g.kind.name }

    fun toggleService(s: Named): CalendarChoices = flip(
        Group.services, hasService(s.number), JsonObject(mapOf("id" to JsonPrimitive(s.number), "name" to JsonPrimitive(s.name))),
    ) { it.jAt("id").jInt() == s.number }

    fun toggleCountry(c: String): CalendarChoices = flip(Group.countries, hasCountry(c), JsonPrimitive(c)) { it.jText() == c }

    /** `photo` is kept as TMDB's path, without the address in front. */
    fun follow(p: PersonHit): CalendarChoices {
        if (people.any { it.number == p.id }) return this
        val path = p.photo?.let { "/" + it.substringAfterLast('/') }
        return flip(
            Group.people, false,
            JsonObject(mapOf("id" to JsonPrimitive(p.id), "name" to JsonPrimitive(p.name), "profile" to (path?.let(::JsonPrimitive) ?: JsonNull), "role" to JsonPrimitive("any"))),
        ) { false }
    }

    fun unfollow(number: Int): CalendarChoices = flip(Group.people, true, JsonNull) { it.jAt("id").jInt() == number }

    fun clear(g: Group): CalendarChoices = with(g.key, JsonArray(emptyList()))

    fun clear(): CalendarChoices {
        var out = this
        for (g in Group.entries) out = out.clear(g)
        for (t in Trakt.entries) out = out.with(t.key, JsonPrimitive(false))
        return out
    }

    private fun flip(g: Group, on: Boolean, new: JsonElement, same: (JsonElement) -> Boolean): CalendarChoices {
        val now = json[g.key].jList()
        return with(g.key, JsonArray(if (on) now.filterNot(same) else now + new))
    }

    companion object {
        fun from(settings: JsonObject?) = CalendarChoices(settings?.get("customCalendar").jObj() ?: JsonObject(emptyMap()))

        /** The films' genres, and the shows' that films have no name for. */
        val genres: List<Genre> = movieGenreNames.map { Genre(it.second, it.first, Kind.movie) } +
            showGenreNames.filter { t -> movieGenreNames.none { it.first == t.first } }.map { Genre(it.second, it.first, Kind.tv) }

        val services: List<Named> = listOf(
            8 to "Netflix", 9 to "Prime Video", 337 to "Disney+", 384 to "Max", 15 to "Hulu", 350 to "Apple TV+", 531 to "Paramount+", 386 to "Peacock", 257 to "FuboTV", 283 to "Crunchyroll",
        ).map { Named(it.first, it.second) }

        /** Names are keys: shown through `tr`. */
        val countries: List<Country> = listOf(
            Country("US", trKey("United States")), Country("GB", trKey("United Kingdom")), Country("CA", trKey("Canada")), Country("AU", trKey("Australia")),
            Country("JP", trKey("Japan")), Country("KR", trKey("South Korea")), Country("CN", trKey("China")), Country("FR", trKey("France")),
            Country("DE", trKey("Germany")), Country("ES", trKey("Spain")), Country("IT", trKey("Italy")), Country("IN", trKey("India")),
            Country("MX", trKey("Mexico")), Country("BR", trKey("Brazil")),
        )
    }
}
