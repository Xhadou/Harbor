package app.harbor.core.streams

import app.harbor.core.Fixtures
import kotlinx.serialization.json.JsonElement
import org.junit.Test

class StreamLookupTest {
    private fun episode(j: JsonElement?): StreamEpisode? = j.obj?.let {
        StreamEpisode(
            it["season"].int!!, it["episode"].int!!, it["imdbId"].string, it["imdbSeason"].int, it["imdbEpisode"].int, it["kitsuStreamId"].string,
            it["videoId"].string,
        )
    }

    private fun hint(j: JsonElement?): EpisodeHint? = j.obj?.let { EpisodeHint(it["season"].int, it["episode"].int) }

    @Test fun idsAreBuiltAsTheTypeScriptBuiltThem() {
        val g = Fixtures.json("streams-ids")
        val d = Differences()
        for (c in g["cases"].list()) d.check("build $c", StreamIds.build(c[0].string!!, episode(c[1]), c[2].string, c[3].string), c[4].texts())
        for (c in g["preferred"].list()) {
            d.check("preferred $c", StreamIds.preferredAnimeImdbStreamId(c[0].string!!, episode(c[1]), c[2].string, c[3].int == 1, c[4].texts()), c[5].string)
        }
        for (c in g["unverified"].list()) d.check("unverified $c", StreamIds.unverifiedAnimeSeasonId(c[0].string!!, episode(c[1])), c[2].string)
        for (c in g["catalog"].list()) d.check("catalog $c", StreamIds.catalogEpisodeStreamId(c[0].string!!, episode(c[1]), c[2].texts()), c[3].string)
        d.none()
    }

    @Test fun spansFilesAndPicksMatch() {
        val g = Fixtures.json("streams-episodes")
        val d = Differences()
        for (row in g["spans"].list()) {
            val got = EpisodeFile.span(row[0].string!!)
            d.check("span(${row[0]})", got?.let { listOf(it.season, it.episode, it.episodeEnd, it.label) }, row[1].array?.map { it.int ?: it.string })
        }
        for ((text, row) in g["texts"].texts().zip(g["textSpans"].list())) {
            d.check("parse($text)", EpisodeSpan.parse(text)?.let { listOf(it.season, it.episode, it.episodeEnd) }, row.array?.take(3)?.map { it.int })
        }
        for (row in g["matches"].list()) d.check("matchIndex $row", EpisodeFile.matchIndex(row[0].texts(), hint(row[1])), row[2].int)

        val videoName = Rx("""\.(mkv|mp4|avi|mov|m4v|webm|ts)$""", "i")
        val fields = EpisodeFileFields<Pair<String, Double>>({ it.first }, { it.second }, videoName::test)
        for (row in g["picks"].list()) {
            val files = row[0].list().map { it[0].string!! to it[1].double!! }
            val got: Any = when (val r = EpisodeFile.pick(files, row[1].int, hint(row[2]), fields)) {
                is EpisodeFilePick.File -> r.file
                is EpisodeFilePick.Failure -> r.reason.text
            }
            d.check("pick $row", got, row[3].string ?: files[row[3].int!!])
        }
        for (row in g["corrected"].list()) d.check("corrected $row", EpisodeFile.correctedIndex(row[0].texts(), row[1].int!!, hint(row[2])), row[3].int)
        for (row in g["variants"].list()) d.check("variant $row", EpisodeFile.variantMatch(row[0].string!!, row[1].int, row[2].int!!), row[3].int == 1)
        d.none()
    }

    @Test fun familiesKeysAndRanksMatch() {
        val g = Fixtures.json("streams-addons")
        val d = Differences()
        val addons = g["addons"].list().map { j ->
            val m = j["manifest"]!!
            AddonDescriptor(m["id"].string, m["name"].string, m["resources"].list().mapNotNull { it.string ?: it["name"].string }, j["transportUrl"].string!!)
        }
        for ((a, info) in addons.zip(g["info"].list())) {
            d.check("family $a", AddonRanking.family(a).name, info["fam"].string)
            d.check("ranked $a", AddonRanking.isRanked(a), info["ranked"].bool)
            d.check("status $a", AddonRanking.isStatusOnly(a), info["status"].bool)
            d.check("local $a", AddonRanking.isStremioLocal(a), info["local"].bool)
            d.check("retired $a", AddonRanking.isRetiredTorbox(a), info["retired"].bool)
            d.check("key $a", AddonRanking.key(a), info["key"].string)
            d.check("declares $a", AddonRanking.declaresStream(a), info["declares"].bool)
        }
        for (row in g["ranks"].list()) {
            val asked = row[0].ints().map { addons[it] }
            val ranker = AddonRanking.resolveRanks(asked, row[1].texts())
            d.check("ranks $row", ranker?.let { r -> asked.mapIndexed { i, a -> r.rank(i, a) } }, row[2].array?.map { it.int })
        }
        for (row in g["hosts"].list()) d.check("hostOf(${row[0]})", AddonRanking.hostOf(row[0].string!!), row[1].string)
        d.none()
    }
}
