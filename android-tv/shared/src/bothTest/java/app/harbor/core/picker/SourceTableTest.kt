package app.harbor.core.picker

import app.harbor.core.streams.Differences
import app.harbor.core.streams.Tier
import app.harbor.core.streams.bool
import app.harbor.core.streams.double
import app.harbor.core.streams.get
import app.harbor.core.streams.int
import app.harbor.core.streams.ints
import app.harbor.core.streams.list
import app.harbor.core.streams.obj
import app.harbor.core.streams.string
import app.harbor.core.streams.texts
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The Table's rules against what modern-rules.ts made of the same sources (scripts/native-picker-goldens.mjs). */
class SourceTableTest {
    private val golden = TableFixture.file
    private val sources = TableFixture.sources

    @Test fun readsEverySourceAsTheTypeScriptDoes() {
        val d = Differences()
        val facts = golden["facts"].list()
        assertEquals(facts.size, sources.size)
        assertTrue(sources.size > 1100)
        facts.forEachIndexed { i, want ->
            val p = sources[i].parsed
            fun check(what: String, got: Any?, expected: Any?) = d.check("#$i ${p.name} // ${p.title} // ${p.description}\n   $what", got, expected)
            val title = SourceNames.title(p)
            val line = SourceNames.line(p.stream)
            check("title", "${title.kind} ${title.text}", "${want["title"]!!["kind"].string} ${want["title"]!!["text"].string}")
            check("line", line?.let { "${it.kind} ${it.text}" }, want["line"].obj?.let { "${it["kind"].string} ${it["text"].string}" })
            check("words", SourceNames.words(p), want["words"].texts())
            check("first", SourceNames.words(p, all = false), want["first"].texts())
            check("resolution", SourceTable.resolution(p)?.text, want["resolution"].string)
            check("atmos", SourceTable.hasAtmos(p), want["atmos"].bool)
            check("ready", SourceTable.startsAtOnce(p), want["ready"].bool)
            val row = SourceTable.read(listOf(sources[i]), isEpisode = false, isAnime = false)[0]
            check("seeders", row.seeders, want["seeders"].double)
            check("size", row.size, want["size"].double)
        }
        d.none()
    }

    @Test fun sortsByEveryHeading() {
        val d = Differences()
        for (g in golden["orders"].list()) {
            val list = TableFixture.rows(g)
            val sort = TableSort.of(g)!!
            val at = list.withIndex().associate { it.value.id to it.index }
            d.check("$sort from ${g["from"]}", SourceTable.sort(list, sort).map { at[it.id] }, g["order"].ints())
        }
        d.none()
    }

    @Test fun filtersAndCountsAsTheTypeScriptDoes() {
        val d = Differences()
        for (g in golden["groups"].list()) {
            val list = TableFixture.rows(g)
            val filters = g["filters"].obj!!.map { SourceTable.Dim.valueOf(it.key) to it.value.string!! }.toMap()
            val at = list.withIndex().associate { it.value.id to it.index }
            d.check("shown", SourceTable.filter(list, filters).map { at[it.id] }, g["shown"].ints())
            val got = SourceTable.groups(list, filters)
            for ((side, have) in listOf("main" to got.main, "more" to got.more)) {
                d.check(
                    "$side from ${g["from"]} with $filters", have.map { "${it.key}: " + it.options.joinToString { o -> "${o.value} ${o.count}" } },
                    g[side].list().map { "${it["key"].string}: " + it["options"].list().joinToString { o -> "${o["value"].string} ${o["count"].int}" } },
                )
            }
        }
        d.none()
    }

    @Test fun everyQualityHasItsBestSource() {
        val list = TableFixture.rows(golden["groups"].list()[0])
        val steps = SourceTable.steps(list)
        assertTrue(steps.isNotEmpty())
        assertEquals(Tier.entries.filter { t -> list.any { !it.opensPage && it.source.tier == t } }, steps.map { it.tier })
        for (step in steps) {
            val here = list.filter { !it.opensPage && it.source.tier == step.tier }
            assertEquals(here.firstOrNull { it.startsAtOnce } ?: here.first(), step.source)
        }
        val addons = SourceTable.addons(list)
        assertEquals(list.size, addons.sumOf { it.count })
        assertEquals(addons.size, addons.map { it.key }.toSet().size)
        assertEquals(list.first().addonKey, addons.first().key)
    }

    @Test fun aHeadingGoesItsWayThenTheOtherThenBack() {
        val down = TableSort.next(null, TableSort.Key.seeders)
        assertEquals(TableSort(TableSort.Key.seeders, TableSort.Direction.desc), down)
        val up = TableSort.next(down, TableSort.Key.seeders)
        assertEquals(TableSort(TableSort.Key.seeders, TableSort.Direction.asc), up)
        assertNull(TableSort.next(up, TableSort.Key.seeders))
        assertEquals(TableSort(TableSort.Key.title, TableSort.Direction.asc), TableSort.next(up, TableSort.Key.title))
        assertNull(TableSort.of(json("""{"key":"name","dir":"up"}""")))
        assertNull(TableSort.of(JsonPrimitive("name")))
        val size = TableSort(TableSort.Key.size, TableSort.Direction.asc)
        assertEquals(size, TableSort.of(size.stored))
    }

    /** Names in other alphabets, numbers by their value, and the two capitals of one letter together. */
    @Test fun namesAreOrderedAsAReaderWould() {
        val sorted = listOf("", "[A] x", "2.mkv", "10.mkv", "Émile 2", "emile 10", "EMILE 11", "Ночной дозор 2", "ночной дозор 10", "مسلسل 3", "かな", "進撃の巨人")
        assertEquals(sorted, sorted.reversed().sortedWith(NameOrder))
        assertEquals(0, NameOrder.compare("Film 007", "film 7"))
        assertTrue(NameOrder.compare("Emile", "Émile") < 0)
    }
}
