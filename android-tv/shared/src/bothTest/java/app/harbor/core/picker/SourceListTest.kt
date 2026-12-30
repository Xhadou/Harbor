package app.harbor.core.picker

import app.harbor.core.Fixtures
import app.harbor.core.streams.CorpusFixture
import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.Differences
import app.harbor.core.streams.Resolution
import app.harbor.core.streams.ScoredStream
import app.harbor.core.streams.SourceSort
import app.harbor.core.streams.Tier
import app.harbor.core.streams.bool
import app.harbor.core.streams.get
import app.harbor.core.streams.int
import app.harbor.core.streams.ints
import app.harbor.core.streams.list
import app.harbor.core.streams.obj
import app.harbor.core.streams.string
import app.harbor.core.streams.texts
import kotlinx.serialization.json.JsonElement
import org.junit.Assert.assertEquals
import org.junit.Test

/** The List's menus and order against what the TypeScript made of the same sources (scripts/native-list-goldens.mjs). */
class SourceListTest {
    private val lists = Fixtures.json("picker-list")["lists"].list()

    private fun rows(g: JsonElement): List<TableSource> {
        val from = g["from"].int!!
        val names = g["names"].texts()
        val held = g["cached"].list()
        return SourceTable.readList(
            g["urls"].texts().mapIndexed { i, url ->
                // The parser knows the addon by the name it was read with.
                val p = CorpusFixture.parsed[from + i]
                val s = p.stream.copy(addonUrl = url, addonName = names[i])
                val cached = held[i].bool == true && !s.infoHash.isNullOrEmpty()
                ScoredStream(p.copy(stream = s, cached = if (cached) p.cached + (DebridSlug.tb to true) else p.cached), 0.0, emptyList(), Tier.sd)
            },
            isEpisode = false, isAnime = false,
        )
    }

    private fun key(k: String) = if (k == "cached") SourceTable.Dim.availability else SourceTable.Dim.valueOf(k)

    @Test fun menusAndChoicesAreTheReleasedOnes() {
        val d = Differences()
        for (g in lists) {
            val list = rows(g)
            val at = list.withIndex().associate { it.value.id to it.index }
            for (c in g["filters"].list()) {
                val filters = c["facet"].obj!!.map { key(it.key) to it.value.string!! }.toMap()
                d.check("shown with $filters", SourceTable.filter(list, filters).map { at[it.id] }, c["shown"].ints())
                d.check(
                    "from ${g["from"]} with $filters",
                    SourceTable.menus(list, filters).map { m -> "${m.key} ${m.total}: " + m.options.joinToString { "${it.value} ${it.count}" } },
                    c["menus"].list().map { m -> "${key(m["key"].string!!)} ${m["total"].int}: " + m["options"].list().joinToString { "${it["key"].string} ${it["count"].int}" } },
                )
            }
        }
        d.none()
    }

    @Test fun theOrderAndTheAddonsAreTheReleasedOnes() {
        val d = Differences()
        for (g in lists) {
            val list = rows(g)
            val at = list.withIndex().associate { it.value.id to it.index }
            val rank = g["installed"].texts().withIndex().associate { it.value to it.index }
            fun places(ranked: Boolean, by: SourceSort) = SourceTable.listed(list, emptyMap(), by, ranked = ranked, rank = rank).map { at[it.id] }
            d.check("order", places(false, SourceSort.default), g["order"].ints())
            d.check("sizes", places(false, SourceSort.sizeDesc), g["sizes"].ints())
            d.check("ranked", places(true, SourceSort.default), list.indices.toList())
            d.check("addons", SourceTable.addons(list, rank).map { "${it.key} ${it.count}" }, g["addons"].list().map { "${it[0].string} ${it[1].int}" })
            val one = list[0].addonKey
            d.check("one addon", SourceTable.listed(list, emptyMap(), SourceSort.default, addon = one, ranked = false, rank = rank), list.filter { it.addonKey == one })
        }
        d.none()
    }

    @Test fun aChoiceThatNamesNothingAnyMoreIsLetGo() {
        val list = rows(lists[0])
        val fourK = mapOf(SourceTable.Dim.resolution to "4K")
        assertEquals(fourK, SourceTable.holding(fourK, list))
        assertEquals(emptyMap<SourceTable.Dim, String>(), SourceTable.holding(fourK, list.filter { it.source.parsed.resolution != Resolution.k4 }))
        val sdr = mapOf(SourceTable.Dim.hdr to "SDR")
        assertEquals(sdr, SourceTable.holding(sdr + (SourceTable.Dim.codec to "none"), list))
    }

    /** Rows under the finger keep their places while answers come: what is new goes underneath. */
    @Test fun whatIsNewGoesUnderTheRowsInUse() {
        fun grow(a: String, b: String, holding: Boolean) =
            SourcePick.growing(a.map { "$it" }, b.map { "$it" }, holding) { it }.let { it.rows.joinToString("") to it.changed }
        assertEquals("bdac" to true, grow("bd", "abcd", true))
        assertEquals("bde" to false, grow("bd", "bde", true))
        assertEquals("abcd" to false, grow("bd", "abcd", false))
        assertEquals("bd" to true, grow("bd", "d", true))
    }
}
