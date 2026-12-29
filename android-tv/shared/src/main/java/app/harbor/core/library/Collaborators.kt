package app.harbor.core.library

import app.harbor.core.base.tr
import app.harbor.core.base.trKey
import java.text.Collator
import kotlinx.serialization.json.JsonElement

/** Someone a person has worked with more than once (collaborator-rank.ts). */
data class Collaborator(
    val id: Int,
    val name: String,
    val photo: String?,
    /** How many of the titles looked at they share. */
    val titles: Int,
    /** Null for a fellow actor. */
    val role: Role?,
    val popularity: Double,
) {
    enum class Role(private val key: String) {
        director(trKey("Director")), writer(trKey("Writer"));

        val label: String get() = tr(key)
    }

    companion object {
        const val billed = 15
        const val atLeast = 2
        const val fewest = 3
        const val most = 18
        private const val CREW_COUNTED = 10

        private class Tally(var member: TitlePeople.Member) {
            val titles = HashSet<String>()
            var acted = false
            var directed = 0
            var wrote = 0
            val role: Role? get() = if (acted || directed + wrote == 0) null else if (directed >= wrote) Role.director else Role.writer
        }

        /** Those who share two titles or more, the most first; at the same count cast before crew, then the better known. */
        fun ranked(titles: List<TitlePeople>, person: Int): List<Collaborator> {
            val tallies = LinkedHashMap<Int, Tally>()
            fun count(m: TitlePeople.Member, change: (Tally) -> Unit) {
                val t = tallies.getOrPut(m.id) { Tally(m) }
                t.member = t.member.copy(photo = t.member.photo ?: m.photo, popularity = maxOf(t.member.popularity, m.popularity))
                change(t)
            }
            for (title in titles.distinctBy { it.key }) {
                for (m in title.cast.sortedBy { it.order ?: Int.MAX_VALUE }.filter { it.id != person }.distinctBy { it.id }.take(billed)) {
                    count(m) { it.titles.add(title.key); it.acted = true }
                }
                val jobs = setOf("Director", "Writer", "Screenplay", "Story", "Teleplay")
                for (m in title.crew.filter { it.id != person && it.job in jobs }.take(CREW_COUNTED)) {
                    count(m) { it.titles.add(title.key); if (m.job == "Director") it.directed++ else it.wrote++ }
                }
            }
            val names = Collator.getInstance()
            return tallies.values.filter { it.titles.size >= atLeast }
                .map { Collaborator(it.member.id, it.member.name, it.member.photo, it.titles.size, it.role, it.member.popularity) }
                .sortedWith(
                    compareByDescending<Collaborator> { it.titles }.thenBy { it.role != null }.thenByDescending { it.popularity }.thenComparator { a, b -> names.compare(a.name, b.name) },
                ).take(most)
        }
    }
}

/** A title's people, as far as this asks (tmdb-title-credits.ts). `key` is "movie:603". */
class TitlePeople(val key: String, val cast: List<Member>, val crew: List<Member> = emptyList()) {
    data class Member(val id: Int, val name: String, val photo: String? = null, val popularity: Double = 0.0, val order: Int? = null, val job: String? = null)

    companion object {
        /** `english` holds the names of those whose own TMDB writes in another script. */
        fun from(key: String, o: JsonElement, english: Map<Int, String> = emptyMap()): TitlePeople {
            fun member(e: JsonElement): Member? {
                val id = e.jAt("id").jInt() ?: return null
                val name = e.jAt("name").jFull() ?: return null
                return Member(
                    id, if (isForeign(e)) english[id] ?: name else name, e.jAt("profile_path").jFull()?.let { imageUrl(it, "w185") },
                    e.jAt("popularity").jDouble() ?: 0.0, e.jAt("order").jInt(), e.jAt("job").jFull(),
                )
            }
            val cast = o.jAt("cast").jList().mapNotNull(::member).sortedBy { it.order ?: Int.MAX_VALUE }.take(24)
            val crew = o.jAt("crew").jList().filter { it.jAt("department").jText() in setOf("Directing", "Writing") }.mapNotNull(::member).take(12)
            return TitlePeople(key, cast, crew)
        }

        /** TMDB gives a name as its owner writes it where it has no translation; only another script is worth asking again for. */
        fun isForeign(o: JsonElement): Boolean {
            val name = o.jAt("name").jFull() ?: return false
            val original = o.jAt("original_name").jFull() ?: return false
            return name == original && name.codePoints().anyMatch { Character.isAlphabetic(it) && it > 0x24F }
        }
    }
}
