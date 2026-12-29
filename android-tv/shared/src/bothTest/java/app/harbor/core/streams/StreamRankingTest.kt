package app.harbor.core.streams

import app.harbor.core.Fixtures
import kotlinx.serialization.json.JsonElement
import org.junit.Assert.assertTrue
import org.junit.Test

/** Reads the options a golden scenario was run with, as the TypeScript received them. */
object ScenarioOptions {
    private fun kind(j: JsonElement?): MediaKind? = MediaKind.entries.firstOrNull { it.name == j.string }

    fun trust(j: JsonElement?): TrustOptions? = j.obj?.let {
        TrustOptions(
            kind(it["kind"]), it["expectedTitle"].string, it["expectedYear"].int, it["expectedSeason"].int, it["expectedEpisode"].int,
            it["releaseDate"].string, it["allowSeasonPacks"].bool, it["allowCam"].bool, it["strict"].bool, it["disabled"].bool, it["isAnime"].bool,
            it["expectedTitles"].array?.mapNotNull { t -> t.string },
        )
    }

    fun score(j: JsonElement?): ScoreOptions = ScoreOptions(
        activeDebrids = j!!["activeDebrids"].array.orEmpty().map { DebridSlug.valueOf(it.string!!) },
        preferredLanguages = j["preferredLanguages"].array?.mapNotNull { it.string },
        bandwidthMbps = j["bandwidthMbps"].double,
        releaseDate = j["releaseDate"].string,
        mediaKind = kind(j["mediaKind"]),
        runtimeMinutes = j["runtimeMinutes"].double,
        preferSingleAudioTrack = j["preferSingleAudioTrack"].bool,
        preferAddonId = j["preferAddonId"].string,
        preferredReleaseGroup = j["preferredReleaseGroup"].string,
        respectAddonOrder = j["respectAddonOrder"].bool,
    )
}

class StreamRankingTest {
    private val addonURLs = listOf("https://addon-a.example.com/manifest.json", "https://addon-b.example.com/x/manifest.json", null)

    private fun scenarioStreams(sc: JsonElement): List<AddonStream> = sc["s"].list().mapIndexed { pos, item ->
        val s = CorpusFixture.raw[item.int ?: item[0].int!!].copy(availability = pos.toDouble())
        val mods = item[1] ?: return@mapIndexed s
        s.copy(
            infoHash = if (mods["h"] != null) s.infoHash?.let(JS::uppercased) else s.infoHash,
            addonUrl = mods["u"].int?.let(addonURLs::get),
            addonPriority = mods["p"].double,
            addonReturnIdx = mods["r"].double,
            sources = mods["src"].array?.mapNotNull { it.string } ?: s.sources,
        )
    }

    @Test fun everyRankingMatchesTheTypeScript() {
        val scenarios = Fixtures.json("streams-rank")["scenarios"].list()
        val d = Differences()
        for ((n, sc) in scenarios.withIndex()) {
            val streams = scenarioStreams(sc)
            val library = sc["lib"].array.orEmpty().mapIndexed { k, raw -> AddonStream.of(raw).copy(availability = 1000.0 + k) }
            fun hash(pos: Int): String? = streams[pos].infoHash?.let(JS::lowercased)
            val holdings = sc["d"].list().map { h ->
                DebridHoldings(
                    DebridSlug.valueOf(h["slug"].string!!),
                    if (h["f"] == null) h["c"].ints().mapNotNull(::hash).toSet() else emptySet(),
                    if (h["lf"] == null) h["l"].list().mapNotNull { l -> l.int?.let(::hash) ?: l.string?.let(JS::lowercased) }.toSet() else emptySet(),
                )
            }
            val anime = sc["an"]
            val input = PipelineInput(
                trust = ScenarioOptions.trust(sc["t"]), score = ScenarioOptions.score(sc["o"]), debrids = holdings, isAnime = sc["isAnime"] != null,
                animeAbsoluteEpisode = anime?.get("abs").double,
                animeEpisodeAliases = anime?.get("al").array?.mapNotNull { it.double },
                animeEpisodeCoordinates = anime?.get("co").array?.map { it[0].double!! to it[1].double!! },
                animeSplitPart = anime?.get("sp").int,
                priorityActive = sc["pr"] != null, preferAAC = sc["aac"].int == 1,
            )
            val result = StreamPipeline.run(library, streams, input, Golden.clock)

            fun tag(s: ParsedStream): Int = s.stream.availability!!.toInt()
            val out = sc["out"]!!
            val name = "scenario $n (${sc["w"]!!["t"].string})"
            d.check("$name order", result.picker.all.map { tag(it.parsed) }, out["all"].list().map { it[0].int })
            for ((s, row) in result.picker.all.zip(out["all"].list())) {
                d.check("$name stream ${row[0]} score", s.score, row[1].double)
                d.check("$name stream ${row[0]} tier", s.tier.text, row[2].string)
                d.check("$name stream ${row[0]} reasons", s.reasons, row[3].list().map { ScoreReason(it[0].string!!, it[1].double!!) })
                d.check("$name stream ${row[0]} sources", s.stream.sources, row[4].array?.mapNotNull { it.string })
            }
            d.check("$name primary", result.picker.primary?.let { tag(it.parsed) }, out["primary"].int)
            d.check("$name tiers", result.picker.byTier.entries.associate { it.key.text to tag(it.value.parsed) }, out["byTier"].obj!!.mapValues { it.value.int })
            d.check("$name rejected", result.rejected.map { "${tag(it.stream)}:${it.reason}" }, out["rejected"].list().map { "${it[0].int}:${it[1].string}" })
        }
        assertTrue(scenarios.size >= 190)
        assertTrue(d.checked > 4 * 1200)
        d.none()
    }
}
