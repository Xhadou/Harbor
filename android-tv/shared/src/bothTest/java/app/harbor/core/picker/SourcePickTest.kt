package app.harbor.core.picker

import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.Differences
import app.harbor.core.streams.bool
import app.harbor.core.streams.get
import app.harbor.core.streams.int
import app.harbor.core.streams.list
import app.harbor.core.streams.obj
import app.harbor.core.streams.string
import app.harbor.core.streams.texts
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Harbor's pick and its reasons, against modern-rules.ts and picker-utils.ts (scripts/native-picker-goldens.mjs). */
class SourcePickTest {
    private val golden = TableFixture.file

    private fun words(r: PickReason): String = when (r) {
        PickReason.PlayedLast -> "played-last"
        is PickReason.Library -> "library ${r.services.joinToString("+")}"
        is PickReason.Cached -> "cached ${r.services.joinToString("+")}"
        PickReason.AddonCached -> "addon-cached"
        is PickReason.NotCached -> "not-cached ${r.service ?: "-"}"
        PickReason.Peers -> "peers"
        is PickReason.MostSeeders -> "most-seeders ${r.resolution.text}"
        PickReason.ExactEpisode -> "exact-episode"
        PickReason.Batch -> "batch"
        is PickReason.Hdr -> "hdr ${r.formats.joinToString("+")}"
    }

    private fun words(j: JsonElement): String {
        val kind = j["kind"].string!!
        val more = j["providers"] as? JsonArray ?: j["formats"] as? JsonArray
        if (more != null) return "$kind ${more.texts().joinToString("+")}"
        if (kind == "not-cached") return "not-cached ${j["provider"].string ?: "-"}"
        return j["resolution"].string?.let { "$kind $it" } ?: kind
    }

    @Test fun picksAndExplainsAsTheTypeScriptDoes() {
        val d = Differences()
        val services = mapOf("tb" to PickDebrid(DebridSlug.tb, "TorBox", queues = true), "rd" to PickDebrid(DebridSlug.rd, "Real-Debrid", queues = false))
        golden["picks"].list().forEachIndexed { w, g ->
            val from = g["from"].int!!
            val list = TableFixture.sources.subList(from, minOf(from + 60, TableFixture.sources.size)).mapIndexed { i, s ->
                if (s.stream.infoHash.isNullOrEmpty()) return@mapIndexed s
                var p = s.parsed
                if (i % 5 == 0) p = p.copy(cached = p.cached + (DebridSlug.tb to true))
                if (i % 15 == 0) p = p.copy(inLibrary = mapOf(DebridSlug.tb to true))
                s.copy(parsed = p)
            }
            val failed = list.filterIndexed { i, _ -> i % 4 == w % 4 }.toSet()
            val episode = g["episode"].obj?.let { WantedEpisode(it["season"].int, it["episode"].int!!, it["absolute"].int, it["anySeason"].bool!!) }
            val debrids = g["debrids"].texts().map { services[it]!! }
            val pick = SourcePick.pick(list, preferred = g["preferred"].int?.let(list::get), ranked = list.reversed(), failed = failed)
            d.check("pick from $from", pick, g["pick"].int?.let(list::get))
            g["reasons"].list().forEachIndexed { i, want ->
                val got = SourcePick.reasons(list[i], list, episode, playedLast = i % 9 == 0, debrids = debrids, streamsPeers = w % 2 == 0)
                d.check("#${from + i}", got.map(::words), want.list().map(::words))
            }
        }
        d.none()
    }

    @Test fun holdsRowsUnderTheFinger() {
        for (g in golden["held"].list()) {
            val got = SourcePick.hold(g["shown"].texts(), g["incoming"].texts(), g["holding"].bool!!) { it.take(1) }
            assertEquals(g["rows"].texts() to g["changed"].bool, got.rows to got.changed)
        }
    }

    @Test fun groupsWhatWasLeftOut() {
        val g = golden["leftOut"]!!
        assertEquals(g["groups"].list().map { "${it["label"].string} ${it["count"].int}" }, SourcePick.leftOut(g["reasons"].texts()).map { "${it.label} ${it.count}" })
        assertTrue(SourcePick.stillInCinemas(10.0, listOf("cinema-window-cam", "size-too-small-x", "scam-score-4"), 5))
        assertFalse(SourcePick.stillInCinemas(120.0, listOf("cinema-window-cam", "size-too-small-x", "scam-score-4"), 5))
        assertFalse(SourcePick.stillInCinemas(10.0, listOf("cinema-window-cam", "year-mismatch", "scam-score-4"), 5))
    }
}
