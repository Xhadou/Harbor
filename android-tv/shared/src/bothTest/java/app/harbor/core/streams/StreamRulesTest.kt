package app.harbor.core.streams

import app.harbor.core.Fixtures
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class StreamRulesTest {
    private val raw = CorpusFixture.raw
    private val parsed = CorpusFixture.parsed

    @Test fun titlesMatchAsTheTypeScriptDecides() {
        val g = Fixtures.json("streams-titles")
        val expected = g["e"].texts()
        val names = g["p"].texts()
        val d = Differences()
        for (pair in g["pairs"].list()) {
            val e = expected[pair[0].int!!]
            val p = names[pair[1].int!!]
            d.check("titleMatches($e, $p, ${pair[2]}, ${pair[3]})", StreamTrust.titleMatches(e, p, pair[2].int, pair[3].int, Golden.clock), pair[4].int == 1)
            d.check("titleTokensPresent($e, $p)", StreamTrust.titleTokensPresent(e, p), pair[5].int == 1)
        }
        assertTrue(d.checked > 1600)
        d.none()
    }

    @Test fun markersTransportAndEvidenceMatch() {
        val flags = Fixtures.json("streams-modes")["flags"].string!!.split(",").map { it.toInt() }
        assertEquals(flags.size, raw.size)
        val d = Differences()
        for (i in raw.indices) {
            val r = raw[i]
            val p = parsed[i]
            val marks = listOf(
                StreamCached.hasUncachedMarker(r), StreamCached.hasCachedMarker(r), StreamCached.hasDebridMarker(r), StreamCached.isP2p(p.stream, p.cached),
                StreamCached.isP2p(r, null), StreamModes.hasDirectMediaEvidence(p), StreamModes.hasDirectMediaEvidence(r),
                StreamCached.isCached(p, listOf(DebridSlug.rd)), StreamCached.isCached(p, listOf(DebridSlug.tb, DebridSlug.rd, DebridSlug.ad)),
                StreamCached.isCached(p, emptyList()), StreamModes.hasVideoFileExtension(r.url),
            )
            d.check("#$i ${r.title ?: r.name}", marks.foldRightIndexed(0) { bit, on, sum -> if (on) sum or (1 shl bit) else sum }, flags[i])
        }
        d.none()
    }

    @Test fun modesKeepWhatTheTypeScriptKept() {
        val g = Fixtures.json("streams-modes")
        val d = Differences()
        for (row in g["subsets"].list()) {
            val asked = row[0].ints()
            val mode = row[1].string
            d.check("parsed, mode $mode", StreamModes.filter(asked.map(parsed::get), mode).map { it.ordinal }, row[2].ints())
            val marked = asked.map { raw[it].copy(availability = it.toDouble()) }
            d.check("raw, mode $mode", StreamModes.filter(marked, mode).map { it.availability!!.toInt() }, row[3].ints())
        }
        for (row in g["ranges"].list()) d.check("hasVideoFileExtension(${row[0]})", StreamModes.hasVideoFileExtension(row[0].string), row[1].bool)
        d.none()
    }

    @Test fun filtersSummarizeAndMatchAsTheTypeScriptDid() {
        val d = Differences()
        for (row in Fixtures.json("streams-filters")["filters"].list()) {
            val j = row["f"]!!
            fun words(key: String) = j[key].array?.mapNotNull { it.string }
            val f = CustomStreamFilter(
                j["id"].string!!, j["name"].string!!, words("resolution"), words("source"), words("codec"), words("audio"), j["requireHdr"].bool,
                j["cachedOnly"].bool, j["minSeeders"].double, j["maxSizeGb"].double,
            )
            d.check("summary $j", CustomStreamFilters.summary(f), row["sum"].string)
            d.check("isEmpty $j", CustomStreamFilters.isEmpty(f), row["empty"].bool)
            d.check("matches $j", row["idx"].ints().filter { CustomStreamFilters.matches(parsed[it], f) }, row["m"].ints())
        }
        d.none()
    }

    @Test fun factsSizesChannelsAndSortsMatch() {
        val g = Fixtures.json("streams-facts")
        val d = Differences()
        for (row in g["facts"].list()) d.check("facts ${row[0]}", SourceDescription.facts(parsed[row[0].int!!]), SourceFacts(row[1].string!!, row[2].texts()))
        for (row in g["sizes"].list()) d.check("formatSize(${row[0]})", SourceDescription.formatSize(row[0].double), row[1].string)
        for (row in g["channels"].list()) d.check("channelLabel(${row[0]}, ${row[1]})", TrackLabels.channelLabel(row[0].string, row[1].double), row[2].string)
        for (row in g["sorts"].list()) {
            val order = SourceSort.entries.first { it.text == row[1].string }
            d.check("sort $order", SourceDescription.sort(row[0].ints().map(parsed::get), order).map { it.ordinal }, row[2].ints())
        }
        d.none()
    }

    private fun fnv(s: String): String {
        var h = 0x811c9dc5.toInt()
        for (b in s.toByteArray()) h = (h xor (b.toInt() and 255)) * 0x01000193
        return h.toUInt().toString(16).padStart(8, '0')
    }

    @Test fun playbackKeysMatch() {
        val g = Fixtures.json("streams-identity")
        val keys = g["keys"].string!!.split(",")
        assertEquals(keys.size, raw.size)
        fun key(i: Int): String? = (StreamIdentity.key(raw[i]) as? StreamKey.Key)?.text
        val d = Differences()
        for (i in raw.indices) d.check("#$i", key(i)?.let(::fnv) ?: "-", keys[i])
        for (row in g["full"].list()) d.check("#${row[0]} full", key(row[0].int!!), row[1].string)
        d.none()
    }
}
