package app.harbor.core.browse

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.JsonObject

/** Someone a prize went to, as TMDB knows them. */
data class AwardFace(val number: Int, val name: String, val photo: String?, val wins: Int, val work: String)

val AwardWinner.known: String get() = "$role$name"

/** Those of a role TMDB knows, each once, in the order given. */
fun awardFaces(people: List<AwardWinner>, role: AwardWinner.Role, found: Map<String, JsonObject?>): List<AwardFace> {
    val seen = HashSet<Int>()
    return people.filter { it.role == role }.mapNotNull { w ->
        val o = found[w.known] ?: return@mapNotNull null
        val number = o.int("id")?.takeIf { seen.add(it) } ?: return@mapNotNull null
        AwardFace(number, o.content("name") ?: w.name, o.content("profile_path")?.let { tmdbImage(it, "w185") }, w.wins, w.work)
    }
}

/** Asked a few at a time, in the order they are shown; `tell` hears what there is after each few. */
suspend fun learnFaces(people: List<AwardWinner>, ask: suspend (AwardWinner) -> JsonObject?, tell: (Map<String, JsonObject?>) -> Unit) {
    val found = HashMap<String, JsonObject?>()
    for (few in people.chunked(8)) {
        coroutineScope {
            few.map { w ->
                async {
                    try {
                        w.known to ask(w)
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        null
                    }
                }
            }.awaitAll().filterNotNull().forEach { found[it.first] = it.second }
        }
        tell(HashMap(found))
    }
}
