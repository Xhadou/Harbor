package app.harbor.core.streams

import app.harbor.core.Fixtures
import kotlinx.serialization.json.JsonElement
import org.junit.Test

class StreamAnimeTest {
    private val g = Fixtures.json("streams-anime")
    private fun pairs(j: JsonElement?): List<Pair<Double, Double>> = j.list().map { it[0].double!! to it[1].double!! }

    @Test fun fansubNamesAreEnhancedAsTheTypeScriptDid() {
        val d = Differences()
        for ((n, row) in g["enhance"].list().withIndex()) {
            val raw = AddonStream.of(row["r"]!!)
            val got = AnimeFilenames.enhance(listOf(StreamParser.parse(raw))).single()
            Golden.difference(row["o"], Golden.fields(got))?.let { d.add("#$n ${raw.title ?: raw.name}: $it") }
        }
        d.none()
    }

    @Test fun exactEpisodePartitionDropsWhatTheTypeScriptDropped() {
        val d = Differences()
        for ((n, row) in g["partitions"].list().withIndex()) {
            val (_, drop) = AnimeCore.partitionByExactEpisode(
                row[0].ints().map { CorpusFixture.parsed[it] }, row[1].doubles().toSet(), row[2].array?.let { pairs(row[2]) }, row[3].int,
                row[4].array?.texts()?.takeIf { it.isNotEmpty() },
            )
            d.check("#$n", drop.map { it.ordinal }, row[5].ints())
        }
        d.none()
    }

    private fun List<JsonElement>.texts() = map { it.string!! }

    @Test fun coordinatesAndScopedIdsMatch() {
        val d = Differences()
        for (row in g["split"].list()) {
            val want = row[1].obj?.let { AnimeCore.SplitCoordinates(pairs(it["coordinates"]), it["absoluteNumbers"].doubles()) }
            d.check("split ${row[0]}", AnimeCore.splitStreamCoordinates(row[0].string), want)
        }
        for (row in g["scoped"].list()) d.check("scoped ${row[0]}", AnimeCore.absoluteFromScopedId(row[0].string), row[1].double)
        for (row in g["pairs"].list()) {
            val e = row[0]!!
            d.check("pairs $e", AnimeCore.coordPairs(e["season"].double, e["episode"].double, e["imdbSeason"].double, e["imdbEpisode"].double), pairs(row[1]))
        }
        d.none()
    }
}
