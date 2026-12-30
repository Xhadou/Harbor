package app.harbor.core.streams

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

// What the goldens do not state as plainly, one rule at a time.

private const val hash = "0123456789abcdef0123456789abcdef01234567"
private const val GB = 1024.0 * 1024 * 1024
private const val MB = 1024.0 * 1024

private fun addon(json: String): AddonStream =
    AddonStream.of(Json.parseToJsonElement(json) as JsonObject).let { it.copy(addonId = it.addonId.ifEmpty { "fixture" }, addonName = it.addonName.ifEmpty { "Fixture" }) }

private fun release(title: String, url: String = "https://example.invalid/video.m3u8", size: Double = 2 * GB): ParsedStream =
    StreamParser.parse(AddonStream("fixture", "Fixture", title = title, url = url, behaviorHints = AddonStream.BehaviorHints(videoSize = size)))

class StreamLanguageTest {
    @Test fun theWordManIsNoLanguage() {
        for (name in listOf("Spider-Man.Brand.New.Day.2026.2160p.WEB-DL.DDP5.1.Atmos-FLUX.mkv", "Iron Man 3 2013 1080p BluRay x264", "SPIDER-MAN.NO.WAY.HOME.2021.1080p.WEB-DL"))
            assertFalse(name, "Chinese" in StreamLanguages.parse(Hay(name)))
    }

    @Test fun mandarinIsStillChinese() = assertTrue("Chinese" in StreamLanguages.parse(Hay("Hero 2002 1080p BluRay MANDARIN x264")))
}

class TransportClassificationTest {
    @Test fun aRawTorrentWithAFallbackUrlStaysP2p() {
        assertTrue(StreamCached.isP2p(addon("""{"infoHash":"$hash","url":"https://addon.example/resolve","name":"Torrentio"}"""), emptyMap()))
    }

    @Test fun debridTaggedOrConfirmedTorrentsAreNotP2p() {
        assertFalse(StreamCached.isP2p(addon("""{"infoHash":"$hash","url":"https://addon.example/resolve","name":"[TB+] Torrentio"}"""), emptyMap()))
        assertFalse(StreamCached.isP2p(addon("""{"infoHash":"$hash","url":"https://addon.example/resolve","name":"Torrentio"}"""), mapOf(DebridSlug.tb to true)))
    }

    @Test fun aDirectOnlyResultIsNeverP2p() {
        assertFalse(StreamCached.isP2p(addon("""{"url":"https://addon.example/video.mkv","name":"Direct"}"""), emptyMap()))
    }
}

class MultilingualTrustTest {
    private fun check(title: String, kind: MediaKind, expected: String, aliases: List<String> = emptyList()): TrustResult {
        val one = if (kind == MediaKind.series) 1 else null
        val opts = TrustOptions(
            kind, expected, expectedSeason = one, expectedEpisode = one, allowSeasonPacks = false, strict = true, expectedTitles = aliases,
        )
        return StreamTrust.apply(listOf(release(title)), opts, Golden.clock)
    }

    @Test fun eachLanguageMatchesItsOwnSeriesOnly() {
        for ((name, title) in listOf(
            "Breaking.Bad.S01E01.1080p.WEB-DL.mkv" to "Breaking Bad", "La Casa de Papel S01E01 1080p WEB-DL" to "La Casa de Papel",
            "Le Bureau des Légendes S01E01 1080p WEB-DL" to "Le Bureau des Légendes", "البيت بيتي S01E01 1080p WEB-DL" to "البيت بيتي",
            "Слово пацана S01E01 1080p WEB-DL" to "Слово пацана", "鬼滅の刃 S01E01 1080p WEB-DL" to "鬼滅の刃",
        )) {
            assertEquals(title, 1, check(name, MediaKind.series, title).keep.size)
            assertEquals(title, 0, check(name, MediaKind.series, "Totally Different Show").keep.size)
        }
    }

    @Test fun englishMoviesRejectUnrelatedReleases() {
        assertEquals(1, check("The.Matrix.1999.1080p.BluRay.mkv", MediaKind.movie, "The Matrix").keep.size)
        assertEquals(0, check("The.Matrix.1999.1080p.BluRay.mkv", MediaKind.movie, "Inception").keep.size)
    }

    @Test fun anArabicFilmNeedsItsOriginalTitleOrAVerifiedAlias() {
        val name = "[1080p][WEB] فيلم عربي جميل"
        assertEquals(0, check(name, MediaKind.movie, "Completely Unrelated").keep.size)
        assertEquals(1, check(name, MediaKind.movie, "An Arabic Film", listOf("فيلم عربي جميل")).keep.size)
    }

    @Test fun nonLatinSeriesNeverPassOnAnEnglishTitleAlone() {
        for (name in listOf("魔法少女", "어느 날", "中文电视剧", "بيت عربي")) {
            assertEquals(name, 0, check("$name S01E01 1080p WEB", MediaKind.series, "An English Title").keep.size)
        }
    }

    @Test fun animeSkipsTheLiveActionSeasonPackGuard() {
        val opts = TrustOptions(
            MediaKind.series, "One Piece", expectedSeason = 1, expectedEpisode = 1, allowSeasonPacks = false, strict = true, isAnime = true,
        )
        val r = StreamTrust.apply(listOf(release("One.Piece.S01.1080p.WEB-DL")), opts, Golden.clock)
        assertTrue(r.rejected.none { it.reason == "season-pack-not-episode" })
    }

    @Test fun englishSeasonPacksAreBlockedForSingleEpisodes() {
        assertEquals("season-pack-not-episode", check("Breaking.Bad.S01.1080p.WEB-DL", MediaKind.series, "Breaking Bad").rejected.first().reason)
    }
}

class ArabicTrustTest {
    private fun matches(expected: String, parsed: String) = StreamTrust.titleMatches(expected, parsed, null, null, Golden.clock)
    private fun episodeOne(title: String, alias: String, packs: Boolean? = null) = TrustOptions(
        MediaKind.series, title, expectedSeason = 1, expectedEpisode = 1, allowSeasonPacks = packs, strict = true, expectedTitles = listOf(alias),
    )

    @Test fun titlesAreComparedAsWords() {
        assertTrue(matches("طالع نازل", "طالع نازل"))
        assertFalse(matches("طالع نازل", "مسلسل مختلف تماما"))
        assertFalse(matches("طالع نازل", "Tale3 NazeI"))
        assertFalse(matches("When Nora Sees Us", "حين لا يرانا أحد"))
        assertFalse(matches("Up and Down", "تحت السن"))
    }

    @Test fun aVerifiedAliasKeepsTheRightReleaseOnly() {
        val right = release("[H265][2160p][SHAHID][S01][2026] حين لا يرانا أحد", "https://example.org/right.m3u8")
        val wrong = release("[H265][2160p][SHAHID][S01][2026] تحت السن", "https://example.org/wrong.m3u8")
        val r = StreamTrust.apply(listOf(right, wrong), episodeOne("When No One Sees Us", "حين لا يرانا أحد", packs = true), Golden.clock)
        assertEquals(listOf(right), r.keep)
        assertEquals(listOf("title-mismatch"), r.rejected.map { it.reason })
    }

    @Test fun strictEpisodeSelectionRejectsSeasonOnlyPacks() {
        val pack = release("[H265][2160p][SHAHID][S01][2026] تحت السن", "https://example.org/season.m3u8")
        val r = StreamTrust.apply(listOf(pack), episodeOne("Underage", "تحت السن", packs = false), Golden.clock)
        assertEquals(listOf("season-pack-not-episode"), r.rejected.map { it.reason })
    }

    @Test fun crossScriptResultsStillRejectAWrongEpisode() {
        val one = release("طالع نازل S01E01 720p HDTV", "https://example.org/1.m3u8", 600 * MB)
        val eight = release("طالع نازل S01E08 720p HDTV", "https://example.org/8.m3u8", 600 * MB)
        val r = StreamTrust.apply(listOf(one, eight), episodeOne("When Nora Sees Us", "طالع نازل"), Golden.clock)
        assertEquals(listOf(one), r.keep)
        assertEquals(listOf("episode-mismatch:8-vs-1"), r.rejected.map { it.reason })
    }
}

class StreamIdsUnitTest {
    @Test fun tmdbMoviesQueryTheBareIdFirst() {
        assertEquals(listOf("tmdb:123", "tmdb:movie:123"), StreamIds.build("tmdb:movie:123", null, null))
        assertEquals(listOf("tmdb:789"), StreamIds.build("tmdb:789", null, null))
    }

    @Test fun tmdbEpisodesQueryBareAndScopedIds() {
        val ids = StreamIds.build("tmdb:tv:456", StreamEpisode(2, 3), "tt1234567")
        assertEquals(listOf("tmdb:456:2:3", "tmdb:tv:456:2:3", "tt1234567:2:3"), ids)
    }

    @Test fun catalogEpisodesKeepTheirCoordinates() {
        val episode = StreamEpisode(1, 3)
        assertEquals("tmdb:326565:1:3", StreamIds.catalogEpisodeStreamId("tmdb:326565", episode, StreamIds.build("tmdb:326565", episode, null)))
        assertEquals("tt44899966:2:8", StreamIds.catalogEpisodeStreamId("tt44899966", StreamEpisode(2, 8), listOf("tt44899966:2:8")))
        assertEquals("tt44899966", StreamIds.catalogEpisodeStreamId("tt44899966", null, listOf("tt44899966")))
    }

    @Test fun aProvidersExactVideoIdIsKept() {
        val e = StreamEpisode(1, 1, videoId = "special:play:1")
        assertEquals("special:play:1", StreamIds.catalogEpisodeStreamId("tt48434821", e, listOf("special:play:1", "tt48434821:1:1")))
    }
}

class SourceSortTest {
    private class Row(val id: String, override val size: Double?, override val seeders: Double? = null) : SourceSortable
    private fun sorted(order: SourceSort, vararg rows: Row) = SourceDescription.sort(rows.asList(), order).map { it.id }

    @Test fun largestAndSmallestFirstSortBySize() {
        val rows = arrayOf(Row("mid", 2 * GB), Row("big", 20 * GB), Row("small", 700 * MB))
        assertEquals(listOf("big", "mid", "small"), sorted(SourceSort.sizeDesc, *rows))
        assertEquals(listOf("small", "mid", "big"), sorted(SourceSort.sizeAsc, *rows))
        assertEquals(listOf("mid", "big", "small"), sorted(SourceSort.default, *rows))
    }

    @Test fun sourcesWithoutASizeStayAtTheEnd() {
        val rows = arrayOf(Row("none", null), Row("a", 5 * GB), Row("zero", 0.0), Row("b", 1 * GB))
        assertEquals(listOf("a", "b", "none", "zero"), sorted(SourceSort.sizeDesc, *rows))
        assertEquals(listOf("b", "a", "none", "zero"), sorted(SourceSort.sizeAsc, *rows))
    }

    @Test fun zeroSeedersRankAheadOfUnknown() {
        val rows = arrayOf(Row("unknown", 1.0, null), Row("zero", 1.0, 0.0), Row("many", 1.0, 812.0), Row("few", 1.0, 3.0))
        assertEquals(listOf("many", "few", "zero", "unknown"), sorted(SourceSort.seedersDesc, *rows))
    }

    @Test fun equalValuesKeepTheirOrder() {
        val rows = arrayOf(Row("first", GB, 5.0), Row("second", GB, 5.0), Row("third", GB, 5.0))
        for (order in SourceSort.entries) assertEquals(listOf("first", "second", "third"), sorted(order, *rows))
    }

    private fun size(text: String, hint: Double? = null): Double? = StreamParser.parseSize(Hay(text), hint)

    @Test fun sizesAreReadInEveryNotation() {
        for ((text, bytes) in listOf(
            "700MB" to 700 * MB, "12.5 GB" to 12.5 * GB, "Inception.2010.DUAL.BDRip.2,91Gb.XviD.avi" to 2.91 * GB, "12,5 GB" to 12.5 * GB,
            "1,024 MB" to 1024 * MB, "1,234.5 MB" to 1234.5 * MB, "1.5 TB" to 1.5 * 1024 * GB, "1.234,56 GB" to 1234.56 * GB,
            "💾 2.048,5 MB" to 2048.5 * MB, "1.234 GB" to 1.234 * GB, "Movie.2024.123,45GB" to 123.45 * GB, "Movie.2024,123 MB" to 123 * MB,
            "Movie.2010.1080p.1.0GB.x264\n💾 1.07 GB 👤 12" to 1.07 * GB, "Movie.800MB.mkv\n💾 594.75 MB" to 594.75 * MB,
        )) assertEquals(text, JS.round(bytes), size(text))
        assertEquals(42.0, size("💾 1.07 GB", 42.0))
        assertNull(size("Movie.2010.1080p.WEB-DL"))
    }
}

class SourceFactsUnitTest {
    private val film = StreamParser.parse(AddonStream("comet", "Comet")).copy(
        parsedTitle = "The Odyssey", resolution = Resolution.k4, hdrFormat = HDRFormat.dv, codec = Codec.hevc, source = Source.bluRay, remux = true,
        audio = AudioInfo(AudioCodec.dtsHDMA, 6), size = 92.7 * GB,
    )

    @Test fun aSourceReadsAsItsQualityThenWhatSetsItApart() {
        assertEquals(SourceFacts("4K Remux", listOf("Dolby Vision", "HEVC", "DTS-HD MA 5.1", "92.7 GB")), SourceDescription.facts(film))
    }

    @Test fun theKindOfReleaseIsNamedAsPeopleSayIt() {
        fun quality(source: Source, resolution: Resolution) = SourceDescription.facts(film.copy(remux = false, source = source, resolution = resolution)).quality
        assertEquals("4K Blu-ray", quality(Source.bluRay, Resolution.k4))
        assertEquals("4K Remux", quality(Source.remux, Resolution.k4))
        assertEquals("1080p WEB-DL", quality(Source.webDL, Resolution.p1080))
        assertEquals("720p", quality(Source.other, Resolution.p720))
        assertEquals("SD CAM", quality(Source.cam, Resolution.sd))
    }

    @Test fun unstatedFactsAreLeftOut() {
        val bare = film.copy(remux = false, source = Source.webRip, resolution = Resolution.p1080, hdrFormat = null, codec = Codec.other, audio = AudioInfo(AudioCodec.other, 2), size = null)
        assertEquals(SourceFacts("1080p WEBRip", emptyList()), SourceDescription.facts(bare))
        val nothing = bare.copy(source = Source.other, resolution = Resolution.sd, size = 700 * MB)
        assertEquals(SourceFacts("Unknown quality", listOf("700 MB")), SourceDescription.facts(nothing))
    }

    @Test fun hdrAndAudioFormatsCarryTheirFullNames() {
        val s = film.copy(size = null)
        assertEquals("Dolby Vision", SourceDescription.facts(s.copy(hdrFormat = HDRFormat.dvHDR10)).facts[0])
        assertEquals("HDR10+", SourceDescription.facts(s.copy(hdrFormat = HDRFormat.hdr10Plus)).facts[0])
        assertEquals(listOf("H.264", "DTS-HD MA 5.1"), SourceDescription.facts(s.copy(hdrFormat = null, codec = Codec.avc)).facts)
        for ((audio, name) in listOf(
            AudioInfo(AudioCodec.atmos, 8) to "Dolby Atmos 7.1", AudioInfo(AudioCodec.trueHD, 8) to "Dolby TrueHD 7.1",
            AudioInfo(AudioCodec.ddPlus, 6) to "Dolby Digital+ 5.1", AudioInfo(AudioCodec.ac3, 6) to "Dolby Digital 5.1",
            AudioInfo(AudioCodec.aac, 2) to "AAC", AudioInfo(AudioCodec.other, 6) to "5.1",
        )) assertEquals(name, SourceDescription.facts(s.copy(audio = audio)).facts.last())
        assertTrue("Extended" in SourceDescription.facts(s.copy(edition = "Extended")).facts)
    }

    @Test fun sizesAreWrittenToAUsefulPrecision() {
        assertEquals(
            listOf("92.7 GB", "2 GB", "1.5 GB", "850 MB", null, null),
            listOf(92.7 * GB, 2 * GB, 1.46 * GB, 850.4 * MB, 0.0, null).map(SourceDescription::formatSize),
        )
    }
}

class StreamModeUnitTest {
    private val torrent = addon("""{"infoHash":"$hash"}""")
    private val direct = addon("""{"url":"https://example.test/movie.mp4"}""")

    @Test fun bothAndUnknownModesKeepEverything() {
        for (mode in listOf("both", "future-mode", null)) assertEquals(listOf(direct, torrent), StreamModes.filter(listOf(direct, torrent), mode))
    }

    @Test fun p2pPrefersTorrentsAndFallsBackToEverything() {
        assertEquals(listOf(torrent), StreamModes.filter(listOf(direct, torrent), "p2p"))
        assertEquals(listOf(direct), StreamModes.filter(listOf(direct), "p2p"))
    }

    @Test fun addonsModeDoesNotLetWebRowsSuppressTorrents() {
        val streams = listOf(
            addon("""{"url":"https://example.test/watch/123"}"""), addon("""{"externalUrl":"https://service.example/title/123"}"""),
            addon("""{"ytId":"video-id"}"""), addon("""{"nzbUrl":"https://usenet.example/file.nzb"}"""), torrent,
        )
        assertEquals(streams, StreamModes.filter(streams, "addons"))
    }

    @Test fun addonsModeDropsP2pOnceAPlayableCandidateExists() {
        val external = addon("""{"externalUrl":"https://service.example/title/123"}""")
        val web = addon("""{"url":"https://example.test/watch/123"}""")
        val file = addon("""{"url":"https://cdn.example.test/movie.MKV?token=abc"}""")
        assertEquals(listOf(external, file, web), StreamModes.filter(listOf(external, torrent, file, web), "addons"))
    }

    @Test fun directMediaEvidenceRecognisesPlaybackSignals() {
        for (j in listOf(
            """{"url":"https://cdn.example.test/movie.mp4"}""",
            """{"url":"https://cdn.example.test/play","behaviorHints":{"filename":"Movie.webm"}}""",
            """{"url":"https://cdn.example.test/play","behaviorHints":{"fileName":"Movie.m3u8"}}""",
            """{"url":"https://cdn.example.test/play","behaviorHints":{"videoSize":1}}""",
            """{"url":"https://cdn.example.test/play","behaviorHints":{"notWebReady":true}}""",
            """{"url":"https://cdn.example.test/play","behaviorHints":{"proxyHeaders":{"request":{"Authorization":"token"}}}}""",
            """{"url":"https://cdn.example.test/play","behaviorHints":{"headers":{"Referer":"https://provider.example"}}}""",
            """{"url":"C:\\Videos\\Movie.mkv"}""", """{"url":"/mnt/media/Movie"}""", """{"infoHash":"$hash","name":"[RD+] Movie"}""",
        )) assertTrue(j, StreamModes.hasDirectMediaEvidence(addon(j)))
        assertTrue(StreamModes.hasDirectMediaEvidence(StreamParser.parse(torrent).copy(cached = mapOf(DebridSlug.rd to true))))
        for (j in listOf(
            """{"url":"https://example.test/watch/123"}""", """{"url":"http://example.test/play"}""", """{"url":"//example.test/watch/123"}""",
            """{"url":"#"}""", """{"externalUrl":"https://service.example/title/123"}""", """{"ytId":"video-id"}""",
            """{"nzbUrl":"https://usenet.example/file.nzb"}""", """{"infoHash":"$hash"}""",
            """{"url":"https://example.test/play","behaviorHints":{"videoSize":0}}""",
            """{"url":"https://example.test/play","behaviorHints":{"proxyHeaders":{}}}""",
        )) assertFalse(j, StreamModes.hasDirectMediaEvidence(addon(j)))
    }

    @Test fun videoExtensionsAcceptQueriesButNotWebPaths() {
        assertTrue(StreamModes.hasVideoFileExtension("Movie.MP4?token=abc"))
        assertTrue(StreamModes.hasVideoFileExtension("https://cdn.example/movie.m3u8#quality"))
        assertFalse(StreamModes.hasVideoFileExtension("https://example.test/movie.mp4/details"))
        assertFalse(StreamModes.hasVideoFileExtension("https://example.test/watch/123"))
        assertFalse(StreamModes.hasVideoFileExtension(null))
    }
}

class EpisodeSpanUnitTest {
    private fun index(names: List<String>, season: Int, episode: Int) = EpisodeFile.matchIndex(names, EpisodeHint(season, episode))
    private fun corrected(names: List<String>, chosen: Int, season: Int, episode: Int) = EpisodeFile.correctedIndex(names, chosen, EpisodeHint(season, episode))

    @Test fun dualEpisodeFilenamesParse() {
        for (name in listOf("Show.S01E01E02.mkv", "Show S1E1-E2.mp4", "Show.S01E01-02.mkv", "Show.1x01-02.mkv")) {
            assertEquals(name, EpisodeSpan(1, 1, 2), EpisodeSpan.parse(name))
        }
        assertEquals(EpisodeSpan(2, 7, 7), EpisodeSpan.parse("Show.S02E007.1080p.mkv"))
    }

    @Test fun reversedGappedCrossSeasonAndBareRangesAreRefused() {
        for (name in listOf("S01E02-E01.mkv", "S01E01-E03.mkv", "S01E01-S02E02.mkv", "Show.01-02.1080p.mkv", "Show.2025-2026.mkv")) {
            assertNull(name, EpisodeSpan.parse(name))
        }
    }

    @Test fun containmentAndFileSelectionIncludeEitherCoveredEpisode() {
        val span = EpisodeSpan.parse("Show.S01E01-E02.mkv")!!
        assertEquals(listOf(true, true, false), listOf(1, 2, 3).map { span.contains(1, it) })
        assertTrue(EpisodeFile.variantMatch("Show.S01E01-E02.mkv", 1, 2))
        assertEquals(0, index(listOf("Show.S01E01-E02.mkv", "Show.S01E03.mkv"), 1, 2))
        assertEquals("S01E01–E02", span.label)
    }

    @Test fun aWrongFileIndexIsCorrectedAndARightOneKept() {
        val pack = (1..4).map { "The.Summer.I.Turned.Pretty.S02E0$it.1080p.AMZN.WEBRip.x265-edge2020.mkv" }
        assertEquals(2, corrected(pack, 0, 2, 3))
        assertEquals(2, corrected(pack, 2, 2, 3))
        assertEquals(0, corrected(pack, 0, 1, 15))
        assertEquals(0, corrected(listOf("Show.Part.One.mkv"), 0, 2, 3))
        assertEquals(0, EpisodeFile.correctedIndex(pack, 0, null))
        val folders = listOf("Show/Season 1/01.mkv", "Show/Season 2/01.mkv", "Show/Season 2/02.mkv")
        assertEquals(2, corrected(folders, 0, 2, 2))
        assertEquals(2, corrected(folders, 2, 2, 2))
    }

    @Test fun subtitlesAreNeverPicked() {
        assertEquals(-1, index(listOf("Show.S02E03.srt", "Show.S02E04.mkv"), 2, 3))
        assertEquals(1, index(listOf("Show.S02E03.srt", "Show.S02E03.mkv"), 2, 3))
    }

    @Test fun aBareNumberCountsOnlyDirectlyInsideASeasonFolder() {
        val names = listOf("Show/Season 1/03.mkv", "Show/S02/E03.mkv", "Show/Season 2/Extras/03.mkv", "Show/Season 2/Episode 04.mkv")
        assertEquals(1, index(names, 2, 3))
        assertEquals(3, index(names, 2, 4))
        assertEquals(0, index(names, 1, 3))
        assertEquals(-1, index(listOf("Show/Extras/03.mkv"), 1, 3))
        assertEquals(1, index(listOf("Show.S02E01-E02/Show.S02E01.mkv", "Show.S02E01-E02/Show.S02E02.mkv"), 2, 2))
    }
}
