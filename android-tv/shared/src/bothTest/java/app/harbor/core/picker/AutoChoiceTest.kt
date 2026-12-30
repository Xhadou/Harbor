package app.harbor.core.picker

import app.harbor.core.Fixtures
import app.harbor.core.debrid.TorrentRules
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.Codec
import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.Differences
import app.harbor.core.streams.ScoredStream
import app.harbor.core.streams.StreamParser
import app.harbor.core.streams.StreamScoring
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
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Answers in auto-choice.json are the released app's, over 240 lists (scripts/native-auto-choice.mjs). */
class AutoChoiceTest {
    @Test fun startsWhatTheReleasedAppStarts() {
        val file = Fixtures.json("auto-choice")
        val streams = file["streams"].list().mapIndexed { i, j -> StreamParser.parse(AddonStream.of(j)).copy(ordinal = i) }
        val older = file["older"].list().map { StreamParser.parse(AddonStream.of(it)) }
        val names = file["names"].obj!!
        val hosts = file["hosts"].list().map { h ->
            h.obj?.let { RoomSource(it["title"].string, RoomSource.tidy(it["resolution"].string), it["sizeBytes"].double, it["infoHash"].string) }
        }
        val graveyard = DeadSources(MemoryStore())
        graveyard.mark(streams[file["dead"].int!!].stream, reason = "test")
        val d = Differences()
        file["cases"].list().forEachIndexed { n, c ->
            val list = streams.mapIndexed { i, p ->
                ScoredStream(if (i == c["held"].int) p.copy(cached = mapOf(DebridSlug.rd to true)) else p, 0.0, emptyList(), Tier.p1080)
            }
            val anime = c["anime"].bool!!
            val ep = c["ep"].obj ?: c["ep"]
            val a = AutoChoice(
                name = "Severance", isAnime = anime, titles = if (anime) listOf("Another Show", "Severance") else emptyList(),
                season = ep?.get(0).int, episode = ep?.get(1).int, unchecked = c["off"].bool!!, languages = c["langs"].texts(),
                prefers1080 = c["kid"].bool!!, prefersPacks = c["packs"].bool!!, played = c["played"].int?.let { PlayedSource.of(streams[it]) },
                series = c["series"].int?.let { PlayedSource.of(older[it]) }, locked = c["locked"].bool!!, torrents = TorrentRules(enabled = true),
                host = hosts[c["host"].int!!], dead = graveyard.list,
            ).taking(c["addons"].texts().map { Addon(base = "", name = names[it].string!!, resources = emptyList(), id = it) })
            val got = a.candidates(c["all"].ints().map(list::get), raw = c["raw"].ints().map(list::get))
                .map { if (it.stream.addonName == "Host") -1 else it.parsed.ordinal }
            d.check("case $n: $c", got, c["out"].ints())
        }
        assertEquals(240, d.checked)
        d.none()
    }

    @Test fun theLanguagesASourceIsBestIn() {
        val mine = settings("""{"preferredLanguages":["English","Japanese"],"preferredAudioLangs":["Original","eng","German"]}""")
        assertEquals(listOf("English", "Korean", "German"), AutoChoice.languages(mine, anime = false, original = "ko"))
        assertEquals(listOf("English", "German"), AutoChoice.languages(mine, anime = false, original = null))
        assertEquals(listOf("English", "Japanese", "German"), AutoChoice.languages(mine, anime = true, original = null))
        assertEquals(emptyList<String>(), AutoChoice.languages(null, anime = false, original = "en"))
        assertEquals(listOf("fr", "fr", "pt-BR", "und"), listOf("French", "fre", "Portuguese (Brazil)", null).map(::langKey))
    }
}

/** When Play stops waiting for more addons (use-auto-fire.ts). */
class AutoSettleTest {
    private fun source(title: String, addon: String = "a", url: String? = "https://x.test/1", hash: String? = null, group: String? = null): ScoredStream {
        val hints = group?.let { AddonStream.BehaviorHints(bingeGroup = it) }
        val p = StreamParser.parse(AddonStream(addon, addon, title = title, url = url, infoHash = hash, behaviorHints = hints))
        return ScoredStream(p, 0.0, emptyList(), StreamScoring.tier(p))
    }

    private val show = AutoChoice(name = "Severance", season = 2, episode = 3)

    private fun ready(
        first: Double?, order: List<ScoredStream>, c: AutoChoice = show, start: Double? = null, answered: String = "a", resumes: Boolean = false,
    ): Boolean = AutoSettle().ready(AutoSettle.Now(start ?: first ?: 0.0, first, "abcde".map { "$it" }, answered.map { "$it" }, resumes), c, order).go

    @Test fun waitsForTheRestOnlySoLong() {
        val exact = source("Severance.S02E03.1080p.WEB-DL.H264-NTb")
        val vague = source("Severance 1080p WEB-DL")
        val quick = source("⚡ Severance.S02E03.1080p.WEB-DL.H264-NTb")
        assertFalse(ready(null, emptyList()))
        assertFalse(ready(1.4, listOf(exact)))
        assertTrue(ready(1.6, listOf(exact)))
        assertFalse(ready(0.2, listOf(quick)))
        assertTrue(ready(0.4, listOf(quick)))
        // Nothing says it is this episode: four seconds, or nearly all addons, or ten seconds in all.
        assertFalse(ready(3.9, listOf(vague)))
        assertTrue(ready(1.6, listOf(vague), answered = "abcd"))
        assertTrue(ready(2.0, listOf(vague), start = 10.0))
        assertTrue(ready(0.0, emptyList(), answered = "abcde"))
        // A torrent nobody holds can't start: nothing is settled by it.
        assertFalse(ready(9.0, listOf(source("Severance.S02E03.1080p.WEB-DL", url = null, hash = "a".repeat(40))), start = 11.0))
    }

    @Test fun saysWhenToAskAgain() {
        val now = AutoSettle.Now(sinceStart = 1.0, sinceFirst = 0.5, asked = listOf("a", "b"), answered = listOf("a"))
        assertEquals(1.0, AutoSettle().ready(now, show, listOf(source("Severance.S02E03.1080p.WEB-DL"))).again!!, 0.001)
    }

    @Test fun waitsForTheAddonOfLastTime() {
        val mine = source("Severance.S02E03.1080p.WEB-DL.H264-FLUX", "e", group = "g")
        val other = source("Severance.S02E03.1080p.WEB-DL.H264-NTb", url = "https://x.test/2")
        val c = show.copy(played = PlayedSource.of(mine.parsed))
        assertFalse(ready(4.9, listOf(other), c, start = 5.0))
        assertFalse(ready(4.9, listOf(other), c, start = 12.0))
        assertTrue(ready(5.0, listOf(other), c, start = 6.0))
        assertTrue(ready(2.0, listOf(other), c, start = 3.0, answered = "ae"))
        assertTrue(ready(0.0, listOf(mine), c, answered = "e", resumes = true))
        assertFalse(ready(0.0, listOf(mine), c, answered = "e"))
    }

    @Test fun waitsForTheAddonOfLastTimeOnlySoLong() {
        val last = PlayedSource.of(source("Severance.S02E03.1080p.WEB-DL.H264-FLUX", "e", group = "g").parsed)
        val c = show.copy(played = last)
        val other = listOf(source("Severance.S02E03.1080p.WEB-DL.H264-NTb", url = "https://x.test/2"))
        val dead = listOf(source("Severance.S02E03.1080p.WEB-DL", url = null, hash = "a".repeat(40)))
        fun now(first: Double, vararg answered: String = arrayOf("a")) = AutoSettle.Now(first + 1, first, listOf("a", "b", "c", "e"), answered.toList())
        val s = AutoSettle()
        assertTrue(s.awaitsLast(now(4.9), c, other))
        assertFalse(s.awaitsLast(now(5.0), c, other))
        assertTrue(s.ready(now(5.0), c, other).go)
        assertEquals(3.0, s.ready(now(2.0), c, other).again!!, 0.001)
        // Started without it, and it is known that it was.
        assertTrue(s.lacksLast(now(5.0), c, other))
        assertFalse(s.lacksLast(now(5.0, "a", "e"), c, other))
        // Nothing else could start, or be shown here: then it is waited for as long as it takes.
        assertTrue(s.awaitsLast(now(20.0), c, dead) && s.awaitsLast(now(20.0), c, emptyList()))
        assertTrue(s.awaitsLast(now(20.0), c.copy(here = PlayableHere(listOf(VideoDecoder(Codec.hevc, 8, 1920, 1080)))), other))
        // The same release from another addon is as good.
        val same = listOf(source("⚡ Severance.S02E03.1080p.WEB-DL.H264-FLUX"))
        assertFalse(s.awaitsLast(now(0.5), c, same))
        assertTrue(s.ready(now(1.6), c, same).go)
        // A season that keeps to its source is given longer.
        val locked = c.copy(series = last, locked = true)
        assertTrue(s.awaitsLast(now(9.9), locked, other))
        assertFalse(s.awaitsLast(now(10.0), locked, other))
    }

    @Test fun waitsForWhatTheServicesHoldOnlyWhereItIsNeeded() {
        val mine = source("Severance.S02E03.1080p.WEB-DL.H264-FLUX", "e")
        val c = show.copy(played = PlayedSource.of(mine.parsed))
        val s = AutoSettle()
        assertEquals(0.0, s.restForServices(c, listOf(mine))!!, 0.0)
        assertEquals(AutoSettle.servicesGrace, s.restForServices(c, listOf(source("Severance.S02E03.1080p.WEB-DL.H264-NTb", url = "https://x.test/2")))!!, 0.0)
        assertEquals(null, s.restForServices(c, emptyList()))
        assertEquals(null, s.restForServices(c, listOf(source("Severance 1080p WEB-DL"))))
    }

    @Test fun onlyWhatIsKnownWhereTheRestIsPickedByHand() {
        val a = source("Severance.S02E03.1080p.WEB-DL.H264-NTb")
        val b = source("Severance.S02E03.720p.WEB-DL.H264-FLUX", url = "https://x.test/2")
        val byHand = show.copy(knownOnly = true)
        assertEquals(emptyList<ScoredStream>(), byHand.candidates(listOf(a, b)))
        val played = byHand.copy(played = PlayedSource.of(b.parsed))
        assertEquals(listOf(b), played.candidates(listOf(a, b)))
        assertEquals(listOf(b, a), played.copy(knownOnly = false).candidates(listOf(a, b)))
        assertEquals(listOf(a), played.copy(knownOnly = false, failed = setOf(b.stream.sourceKey!!)).candidates(listOf(a, b)))
    }
}
