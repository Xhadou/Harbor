import Foundation
import Testing
@testable import HarborKit

// The unit tests the TypeScript has for these rules, written again over the Swift, for what the goldens do
// not state as plainly: tests/stream-transport-classification, multilingual-stream-regressions,
// arabic-stream-trust, stream-ids-tmdb, source-sort, source-facts, stream-mode-filter and episode-span.

private let hash = "0123456789abcdef0123456789abcdef01234567"
private let GB = 1024.0 * 1024 * 1024
private let MB = 1024.0 * 1024

private func addon(_ json: String) -> AddonStream {
    var o = try! JSON(parsing: Data(json.utf8)).object!
    o["addonId"] = o["addonId"] ?? "fixture"
    o["addonName"] = o["addonName"] ?? "Fixture"
    return AddonStream(json: .object(o))
}

private func release(_ title: String, _ url: String = "https://example.invalid/video.m3u8", size: Double = 2 * GB) -> ParsedStream {
    var s = AddonStream(addonId: "fixture", addonName: "Fixture")
    s.title = title
    s.url = url
    var hints = AddonStream.BehaviorHints()
    hints.videoSize = size
    s.behaviorHints = hints
    return StreamParser.parse(s)
}

struct StreamLanguageTests {
    @Test(arguments: ["Spider-Man.Brand.New.Day.2026.2160p.WEB-DL.DDP5.1.Atmos-FLUX.mkv", "Iron Man 3 2013 1080p BluRay x264", "SPIDER-MAN.NO.WAY.HOME.2021.1080p.WEB-DL"])
    func theWordManIsNoLanguage(_ name: String) {
        #expect(!StreamLanguages.parse(JSHaystack(name)).contains("Chinese"))
    }

    @Test func mandarinIsStillChinese() {
        #expect(StreamLanguages.parse(JSHaystack("Hero 2002 1080p BluRay MANDARIN x264")).contains("Chinese"))
    }
}

struct TransportClassificationTests {
    @Test func aRawTorrentWithAFallbackUrlStaysP2p() {
        let s = addon(#"{"infoHash":"\#(hash)","url":"https://addon.example/resolve","name":"Torrentio"}"#)
        #expect(StreamCached.isP2p(s, cached: [:]))
    }

    @Test func debridTaggedOrConfirmedTorrentsAreNotP2p() {
        let tagged = addon(#"{"infoHash":"\#(hash)","url":"https://addon.example/resolve","name":"[TB+] Torrentio"}"#)
        #expect(!StreamCached.isP2p(tagged, cached: [:]))
        let plain = addon(#"{"infoHash":"\#(hash)","url":"https://addon.example/resolve","name":"Torrentio"}"#)
        #expect(!StreamCached.isP2p(plain, cached: [.tb: true]))
    }

    @Test func aDirectOnlyResultIsNeverP2p() {
        #expect(!StreamCached.isP2p(addon(#"{"url":"https://addon.example/video.mkv","name":"Direct"}"#), cached: [:]))
    }
}

struct MultilingualTrustTests {
    private func check(_ title: String, _ kind: MediaKind, _ expected: String, _ aliases: [String] = []) -> (keep: [ParsedStream], rejected: [Rejection]) {
        var t = TrustOptions(kind: kind, expectedTitle: expected, strict: true, expectedTitles: aliases)
        t.expectedSeason = kind == .series ? 1 : nil
        t.expectedEpisode = kind == .series ? 1 : nil
        t.allowSeasonPacks = false
        return StreamTrust.apply([release(title)], t, clock: Golden.clock)
    }

    @Test func eachLanguageMatchesItsOwnSeriesOnly() {
        for (release, title) in [
            ("Breaking.Bad.S01E01.1080p.WEB-DL.mkv", "Breaking Bad"), ("La Casa de Papel S01E01 1080p WEB-DL", "La Casa de Papel"),
            ("Le Bureau des Légendes S01E01 1080p WEB-DL", "Le Bureau des Légendes"), ("البيت بيتي S01E01 1080p WEB-DL", "البيت بيتي"),
        ] {
            #expect(check(release, .series, title).keep.count == 1, "\(title)")
            #expect(check(release, .series, "Totally Different Show").keep.isEmpty, "\(title)")
        }
    }

    @Test func englishMoviesRejectUnrelatedReleases() {
        #expect(check("The.Matrix.1999.1080p.BluRay.mkv", .movie, "The Matrix").keep.count == 1)
        #expect(check("The.Matrix.1999.1080p.BluRay.mkv", .movie, "Inception").keep.isEmpty)
    }

    @Test func anArabicFilmNeedsItsOriginalTitleOrAVerifiedAlias() {
        let name = "[1080p][WEB] فيلم عربي جميل"
        #expect(check(name, .movie, "Completely Unrelated").keep.isEmpty)
        #expect(check(name, .movie, "An Arabic Film", ["فيلم عربي جميل"]).keep.count == 1)
    }

    @Test func nonLatinSeriesNeverPassOnAnEnglishTitleAlone() {
        for name in ["魔法少女", "어느 날", "中文电视剧", "بيت عربي"] {
            #expect(check("\(name) S01E01 1080p WEB", .series, "An English Title").keep.isEmpty, "\(name)")
        }
    }

    @Test func animeSkipsTheLiveActionSeasonPackGuard() {
        var t = TrustOptions(kind: .series, expectedTitle: "One Piece", expectedSeason: 1, expectedEpisode: 1, allowSeasonPacks: false, strict: true, isAnime: true)
        t.expectedTitles = nil
        let r = StreamTrust.apply([release("One.Piece.S01.1080p.WEB-DL")], t, clock: Golden.clock)
        #expect(!r.rejected.contains { $0.reason == "season-pack-not-episode" })
    }

    @Test func englishSeasonPacksAreBlockedForSingleEpisodes() {
        #expect(check("Breaking.Bad.S01.1080p.WEB-DL", .series, "Breaking Bad").rejected.first?.reason == "season-pack-not-episode")
    }
}

struct ArabicTrustTests {
    @Test func titlesAreComparedAsWords() {
        let c = Golden.clock
        #expect(StreamTrust.titleMatches("طالع نازل", "طالع نازل", nil, nil, clock: c))
        #expect(!StreamTrust.titleMatches("طالع نازل", "مسلسل مختلف تماما", nil, nil, clock: c))
        #expect(!StreamTrust.titleMatches("طالع نازل", "Tale3 NazeI", nil, nil, clock: c))
        #expect(!StreamTrust.titleMatches("When Nora Sees Us", "حين لا يرانا أحد", nil, nil, clock: c))
        #expect(!StreamTrust.titleMatches("Up and Down", "تحت السن", nil, nil, clock: c))
    }

    @Test func aVerifiedAliasKeepsTheRightReleaseOnly() {
        let right = release("[H265][2160p][SHAHID][S01][2026] حين لا يرانا أحد", "https://example.org/right.m3u8")
        let wrong = release("[H265][2160p][SHAHID][S01][2026] تحت السن", "https://example.org/wrong.m3u8")
        let t = TrustOptions(kind: .series, expectedTitle: "When No One Sees Us", expectedSeason: 1, expectedEpisode: 1, allowSeasonPacks: true, strict: true, expectedTitles: ["حين لا يرانا أحد"])
        let r = StreamTrust.apply([right, wrong], t, clock: Golden.clock)
        #expect(r.keep.count == 1)
        #expect(r.rejected.count == 1)
        #expect(r.rejected.first?.reason == "title-mismatch")
    }

    @Test func strictEpisodeSelectionRejectsSeasonOnlyPacks() {
        let pack = release("[H265][2160p][SHAHID][S01][2026] تحت السن", "https://example.org/season.m3u8")
        let t = TrustOptions(kind: .series, expectedTitle: "Underage", expectedSeason: 1, expectedEpisode: 1, allowSeasonPacks: false, strict: true, expectedTitles: ["تحت السن"])
        let r = StreamTrust.apply([pack], t, clock: Golden.clock)
        #expect(r.keep.isEmpty)
        #expect(r.rejected.first?.reason == "season-pack-not-episode")
    }

    @Test func crossScriptResultsStillRejectAWrongEpisode() {
        let one = release("طالع نازل S01E01 720p HDTV", "https://example.org/1.m3u8", size: 600 * MB)
        let eight = release("طالع نازل S01E08 720p HDTV", "https://example.org/8.m3u8", size: 600 * MB)
        let t = TrustOptions(kind: .series, expectedTitle: "When Nora Sees Us", expectedSeason: 1, expectedEpisode: 1, strict: true, expectedTitles: ["طالع نازل"])
        let r = StreamTrust.apply([one, eight], t, clock: Golden.clock)
        #expect(r.keep.count == 1)
        #expect(r.rejected.count == 1)
        #expect(r.rejected.first?.reason.contains("episode-mismatch") == true)
    }
}

struct StreamIdsUnitTests {
    @Test func tmdbMoviesQueryTheBareIdFirst() {
        #expect(StreamIds.build(metaId: "tmdb:movie:123", episode: nil, imdbId: nil, defaultVideoId: nil) == ["tmdb:123", "tmdb:movie:123"])
        #expect(StreamIds.build(metaId: "tmdb:789", episode: nil, imdbId: nil, defaultVideoId: nil) == ["tmdb:789"])
    }

    @Test func tmdbEpisodesQueryBareAndScopedIds() {
        let ids = StreamIds.build(metaId: "tmdb:tv:456", episode: StreamEpisode(season: 2, episode: 3), imdbId: "tt1234567", defaultVideoId: nil)
        #expect(Array(ids.prefix(2)) == ["tmdb:456:2:3", "tmdb:tv:456:2:3"])
        #expect(ids.contains("tt1234567:2:3"))
    }

    @Test func catalogEpisodesKeepTheirCoordinates() {
        let episode = StreamEpisode(season: 1, episode: 3)
        let ids = StreamIds.build(metaId: "tmdb:326565", episode: episode, imdbId: nil, defaultVideoId: nil)
        #expect(StreamIds.catalogEpisodeStreamId(metaId: "tmdb:326565", episode: episode, streamIds: ids) == "tmdb:326565:1:3")
        #expect(StreamIds.catalogEpisodeStreamId(metaId: "tt44899966", episode: StreamEpisode(season: 2, episode: 8), streamIds: ["tt44899966:2:8"]) == "tt44899966:2:8")
        #expect(StreamIds.catalogEpisodeStreamId(metaId: "tt44899966", episode: nil, streamIds: ["tt44899966"]) == "tt44899966")
    }

    @Test func aProvidersExactVideoIdIsKept() {
        var e = StreamEpisode(season: 1, episode: 1)
        e.videoId = "special:play:1"
        #expect(StreamIds.catalogEpisodeStreamId(metaId: "tt48434821", episode: e, streamIds: ["special:play:1", "tt48434821:1:1"]) == "special:play:1")
    }
}

private struct Row: SourceSortable {
    var id: String
    var size: Double?
    var seeders: Double?
}

struct SourceSortTests {
    private func ids(_ rows: [Row]) -> [String] { rows.map(\.id) }
    private func row(_ id: String, _ size: Double?, _ seeders: Double? = nil) -> Row { Row(id: id, size: size, seeders: seeders) }

    @Test func largestAndSmallestFirstSortBySize() {
        let rows = [row("mid", 2 * GB), row("big", 20 * GB), row("small", 700 * MB)]
        #expect(ids(SourceDescription.sort(rows, by: .sizeDesc)) == ["big", "mid", "small"])
        #expect(ids(SourceDescription.sort(rows, by: .sizeAsc)) == ["small", "mid", "big"])
        #expect(ids(SourceDescription.sort(rows, by: .default)) == ["mid", "big", "small"])
    }

    @Test func sourcesWithoutASizeStayAtTheEnd() {
        let rows = [row("none", nil), row("a", 5 * GB), row("zero", 0), row("b", 1 * GB)]
        #expect(ids(SourceDescription.sort(rows, by: .sizeDesc)) == ["a", "b", "none", "zero"])
        #expect(ids(SourceDescription.sort(rows, by: .sizeAsc)) == ["b", "a", "none", "zero"])
    }

    @Test func zeroSeedersRankAheadOfUnknown() {
        let rows = [row("unknown", 1, nil), row("zero", 1, 0), row("many", 1, 812), row("few", 1, 3)]
        #expect(ids(SourceDescription.sort(rows, by: .seedersDesc)) == ["many", "few", "zero", "unknown"])
    }

    @Test func equalValuesKeepTheirOrder() {
        let rows = [row("first", GB, 5), row("second", GB, 5), row("third", GB, 5)]
        for order in [SourceSort.sizeDesc, .sizeAsc, .seedersDesc] {
            #expect(ids(SourceDescription.sort(rows, by: order)) == ["first", "second", "third"])
        }
    }

    private func size(_ text: String, _ hint: Double? = nil) -> Double? { StreamParser.parseSize(JSHaystack(text), hint) }

    @Test func sizesAreReadInEveryNotation() {
        #expect(size("700MB") == 700 * MB)
        #expect(size("12.5 GB") == JS.round(12.5 * GB))
        #expect(size("Inception.2010.DUAL.BDRip.2,91Gb.XviD.avi") == JS.round(2.91 * GB))
        #expect(size("12,5 GB") == JS.round(12.5 * GB))
        #expect(size("1,024 MB") == 1024 * MB)
        #expect(size("1,234.5 MB") == JS.round(1234.5 * MB))
        #expect(size("1.5 TB") == JS.round(1.5 * 1024 * GB))
        #expect(size("1.234,56 GB") == JS.round(1234.56 * GB))
        #expect(size("💾 2.048,5 MB") == JS.round(2048.5 * MB))
        #expect(size("1.234 GB") == JS.round(1.234 * GB))
        #expect(size("Movie.2024.123,45GB") == JS.round(123.45 * GB))
        #expect(size("Movie.2024,123 MB") == 123 * MB)
    }

    @Test func theAddonsOwnSizeBeatsTheOneInTheName() {
        #expect(size("Movie.2010.1080p.1.0GB.x264\n💾 1.07 GB 👤 12") == JS.round(1.07 * GB))
        #expect(size("Movie.800MB.mkv\n💾 594.75 MB") == JS.round(594.75 * MB))
        #expect(size("💾 1.07 GB", 42) == 42)
        #expect(size("Movie.2010.1080p.WEB-DL") == nil)
    }
}

struct SourceFactsUnitTests {
    private func stream(_ edit: (inout ParsedStream) -> Void = { _ in }) -> ParsedStream {
        var p = StreamParser.parse(AddonStream(addonId: "comet", addonName: "Comet"))
        p.parsedTitle = "The Odyssey"
        p.resolution = .k4
        p.hdrFormat = .dv
        p.codec = .hevc
        p.source = .bluRay
        p.remux = true
        p.audio = AudioInfo(codec: .dtsHDMA, channels: 6)
        p.audioLanguages = []
        p.size = 92.7 * GB
        p.edition = nil
        edit(&p)
        return p
    }

    @Test func aSourceReadsAsItsQualityThenWhatSetsItApart() {
        let f = SourceDescription.facts(stream())
        #expect(f.quality == "4K Remux")
        #expect(f.facts == ["Dolby Vision", "HEVC", "DTS-HD MA 5.1", "92.7 GB"])
    }

    @Test func theKindOfReleaseIsNamedAsPeopleSayIt() {
        func q(_ edit: @escaping (inout ParsedStream) -> Void) -> String { SourceDescription.facts(stream(edit)).quality }
        #expect(q { $0.remux = false } == "4K Blu-ray")
        #expect(q { $0.remux = false; $0.source = .remux } == "4K Remux")
        #expect(q { $0.remux = false; $0.source = .webDL; $0.resolution = .p1080 } == "1080p WEB-DL")
        #expect(q { $0.remux = false; $0.source = .other; $0.resolution = .p720 } == "720p")
        #expect(q { $0.remux = false; $0.source = .cam; $0.resolution = .sd } == "SD CAM")
    }

    @Test func unstatedFactsAreLeftOut() {
        let bare = SourceDescription.facts(stream {
            $0.remux = false; $0.source = .webRip; $0.resolution = .p1080; $0.hdrFormat = nil; $0.codec = .other
            $0.audio = AudioInfo(codec: .other, channels: 2); $0.size = nil
        })
        #expect(bare == SourceFacts(quality: "1080p WEBRip", facts: []))
        let nothing = SourceDescription.facts(stream {
            $0.remux = false; $0.source = .other; $0.resolution = .sd; $0.hdrFormat = nil; $0.codec = .other
            $0.audio = AudioInfo(codec: .other, channels: 2); $0.size = 700 * MB
        })
        #expect(nothing == SourceFacts(quality: "Unknown quality", facts: ["700 MB"]))
    }

    @Test func hdrAndAudioFormatsCarryTheirFullNames() {
        func facts(_ edit: @escaping (inout ParsedStream) -> Void) -> [String] {
            SourceDescription.facts(stream { $0.size = nil; edit(&$0) }).facts
        }
        #expect(Array(facts { $0.hdrFormat = .dvHDR10 }.prefix(1)) == ["Dolby Vision"])
        #expect(Array(facts { $0.hdrFormat = .hdr10Plus }.prefix(1)) == ["HDR10+"])
        #expect(facts { $0.hdrFormat = nil; $0.codec = .avc } == ["H.264", "DTS-HD MA 5.1"])
        #expect(facts { $0.audio = AudioInfo(codec: .atmos, channels: 8) }.last == "Dolby Atmos 7.1")
        #expect(facts { $0.audio = AudioInfo(codec: .trueHD, channels: 8) }.last == "Dolby TrueHD 7.1")
        #expect(facts { $0.audio = AudioInfo(codec: .ddPlus, channels: 6) }.last == "Dolby Digital+ 5.1")
        #expect(facts { $0.audio = AudioInfo(codec: .ac3, channels: 6) }.last == "Dolby Digital 5.1")
        #expect(facts { $0.audio = AudioInfo(codec: .aac, channels: 2) }.last == "AAC")
        #expect(facts { $0.audio = AudioInfo(codec: .other, channels: 6) }.last == "5.1")
        #expect(SourceDescription.facts(stream { $0.edition = "Extended" }).facts.contains("Extended"))
    }

    @Test func sizesAreWrittenToAUsefulPrecision() {
        #expect(SourceDescription.formatSize(92.7 * GB) == "92.7 GB")
        #expect(SourceDescription.formatSize(2 * GB) == "2 GB")
        #expect(SourceDescription.formatSize(1.46 * GB) == "1.5 GB")
        #expect(SourceDescription.formatSize(850.4 * MB) == "850 MB")
        #expect(SourceDescription.formatSize(0) == nil)
        #expect(SourceDescription.formatSize(nil) == nil)
    }
}

struct StreamModeUnitTests {
    private let torrent = addon(#"{"infoHash":"\#(hash)"}"#)
    private let direct = addon(#"{"url":"https://example.test/movie.mp4"}"#)

    @Test func bothAndUnknownModesKeepEverything() {
        let streams = [direct, torrent]
        #expect(StreamModes.filter(streams, mode: "both") == streams)
        #expect(StreamModes.filter(streams, mode: "future-mode") == streams)
        #expect(StreamModes.filter(streams, mode: nil) == streams)
    }

    @Test func p2pPrefersTorrentsAndFallsBackToEverything() {
        #expect(StreamModes.filter([direct, torrent], mode: "p2p") == [torrent])
        #expect(StreamModes.filter([direct], mode: "p2p") == [direct])
    }

    @Test func addonsModeDoesNotLetWebRowsSuppressTorrents() {
        let streams = [
            addon(#"{"url":"https://example.test/watch/123"}"#), addon(#"{"externalUrl":"https://service.example/title/123"}"#),
            addon(#"{"ytId":"video-id"}"#), addon(#"{"nzbUrl":"https://usenet.example/file.nzb"}"#), torrent,
        ]
        #expect(StreamModes.filter(streams, mode: "addons") == streams)
    }

    @Test func addonsModeDropsP2pOnceAPlayableCandidateExists() {
        let external = addon(#"{"externalUrl":"https://service.example/title/123"}"#)
        let web = addon(#"{"url":"https://example.test/watch/123"}"#)
        let file = addon(#"{"url":"https://cdn.example.test/movie.MKV?token=abc"}"#)
        #expect(StreamModes.filter([external, torrent, file, web], mode: "addons") == [external, file, web])
    }

    @Test func directMediaEvidenceRecognisesPlaybackSignals() {
        let yes = [
            #"{"url":"https://cdn.example.test/movie.mp4"}"#,
            #"{"url":"https://cdn.example.test/play","behaviorHints":{"filename":"Movie.webm"}}"#,
            #"{"url":"https://cdn.example.test/play","behaviorHints":{"fileName":"Movie.m3u8"}}"#,
            #"{"url":"https://cdn.example.test/play","behaviorHints":{"videoSize":1}}"#,
            #"{"url":"https://cdn.example.test/play","behaviorHints":{"notWebReady":true}}"#,
            #"{"url":"https://cdn.example.test/play","behaviorHints":{"proxyHeaders":{"request":{"Authorization":"token"}}}}"#,
            #"{"url":"https://cdn.example.test/play","behaviorHints":{"headers":{"Referer":"https://provider.example"}}}"#,
            #"{"url":"C:\\Videos\\Movie.mkv"}"#, #"{"url":"/mnt/media/Movie"}"#,
            #"{"infoHash":"\#(hash)","name":"[RD+] Movie"}"#,
        ]
        for j in yes { #expect(StreamModes.hasDirectMediaEvidence(addon(j)), "\(j)") }
        var cachedTorrent = StreamParser.parse(torrent)
        cachedTorrent.cached = [.rd: true]
        #expect(StreamModes.hasDirectMediaEvidence(cachedTorrent))
        let no = [
            #"{"url":"https://example.test/watch/123"}"#, #"{"url":"http://example.test/play"}"#, #"{"url":"//example.test/watch/123"}"#,
            ##"{"url":"#"}"##, #"{"externalUrl":"https://service.example/title/123"}"#, #"{"ytId":"video-id"}"#,
            #"{"nzbUrl":"https://usenet.example/file.nzb"}"#, #"{"infoHash":"\#(hash)"}"#,
            #"{"url":"https://example.test/play","behaviorHints":{"videoSize":0}}"#,
            #"{"url":"https://example.test/play","behaviorHints":{"proxyHeaders":{}}}"#,
        ]
        for j in no { #expect(!StreamModes.hasDirectMediaEvidence(addon(j)), "\(j)") }
    }

    @Test func videoExtensionsAcceptQueriesButNotWebPaths() {
        #expect(StreamModes.hasVideoFileExtension("Movie.MP4?token=abc"))
        #expect(StreamModes.hasVideoFileExtension("https://cdn.example/movie.m3u8#quality"))
        #expect(!StreamModes.hasVideoFileExtension("https://example.test/movie.mp4/details"))
        #expect(!StreamModes.hasVideoFileExtension("https://example.test/watch/123"))
        #expect(!StreamModes.hasVideoFileExtension(nil))
    }
}

struct EpisodeSpanUnitTests {
    @Test func dualEpisodeFilenamesParse() {
        for name in ["Show.S01E01E02.mkv", "Show S1E1-E2.mp4", "Show.S01E01-02.mkv", "Show.1x01-02.mkv"] {
            #expect(EpisodeSpan.parse(name) == EpisodeSpan(season: 1, episode: 1, episodeEnd: 2), "\(name)")
        }
        #expect(EpisodeSpan.parse("Show.S02E007.1080p.mkv") == EpisodeSpan(season: 2, episode: 7, episodeEnd: 7))
    }

    @Test func reversedGappedCrossSeasonAndBareRangesAreRefused() {
        for name in ["S01E02-E01.mkv", "S01E01-E03.mkv", "S01E01-S02E02.mkv", "Show.01-02.1080p.mkv", "Show.2025-2026.mkv"] {
            #expect(EpisodeSpan.parse(name) == nil, "\(name)")
        }
    }

    @Test func containmentAndFileSelectionIncludeEitherCoveredEpisode() throws {
        let span = try #require(EpisodeSpan.parse("Show.S01E01-E02.mkv"))
        #expect(span.contains(season: 1, episode: 1))
        #expect(span.contains(season: 1, episode: 2))
        #expect(!span.contains(season: 1, episode: 3))
        #expect(EpisodeFile.variantMatch("Show.S01E01-E02.mkv", season: 1, episode: 2))
        #expect(EpisodeFile.matchIndex(["Show.S01E01-E02.mkv", "Show.S01E03.mkv"], hint: EpisodeHint(season: 1, episode: 2)) == 0)
        #expect(span.label == "S01E01–E02")
    }

    private let pack = (1...4).map { "The.Summer.I.Turned.Pretty.S02E0\($0).1080p.AMZN.WEBRip.x265-edge2020.mkv" }

    @Test func aWrongFileIndexIsCorrectedAndARightOneKept() {
        #expect(EpisodeFile.correctedIndex(pack, chosen: 0, hint: EpisodeHint(season: 2, episode: 3)) == 2)
        #expect(EpisodeFile.correctedIndex(pack, chosen: 2, hint: EpisodeHint(season: 2, episode: 3)) == 2)
        #expect(EpisodeFile.correctedIndex(pack, chosen: 0, hint: EpisodeHint(season: 1, episode: 15)) == 0)
        #expect(EpisodeFile.correctedIndex(["Show.Part.One.mkv"], chosen: 0, hint: EpisodeHint(season: 2, episode: 3)) == 0)
        #expect(EpisodeFile.correctedIndex(pack, chosen: 0, hint: nil) == 0)
        let folders = ["Show/Season 1/01.mkv", "Show/Season 2/01.mkv", "Show/Season 2/02.mkv"]
        #expect(EpisodeFile.correctedIndex(folders, chosen: 0, hint: EpisodeHint(season: 2, episode: 2)) == 2)
        #expect(EpisodeFile.correctedIndex(folders, chosen: 2, hint: EpisodeHint(season: 2, episode: 2)) == 2)
    }

    @Test func subtitlesAreNeverPicked() {
        #expect(EpisodeFile.matchIndex(["Show.S02E03.srt", "Show.S02E04.mkv"], hint: EpisodeHint(season: 2, episode: 3)) == -1)
        #expect(EpisodeFile.matchIndex(["Show.S02E03.srt", "Show.S02E03.mkv"], hint: EpisodeHint(season: 2, episode: 3)) == 1)
    }

    @Test func aBareNumberCountsOnlyDirectlyInsideASeasonFolder() {
        let names = ["Show/Season 1/03.mkv", "Show/S02/E03.mkv", "Show/Season 2/Extras/03.mkv", "Show/Season 2/Episode 04.mkv"]
        #expect(EpisodeFile.matchIndex(names, hint: EpisodeHint(season: 2, episode: 3)) == 1)
        #expect(EpisodeFile.matchIndex(names, hint: EpisodeHint(season: 2, episode: 4)) == 3)
        #expect(EpisodeFile.matchIndex(names, hint: EpisodeHint(season: 1, episode: 3)) == 0)
        #expect(EpisodeFile.matchIndex(["Show/Extras/03.mkv"], hint: EpisodeHint(season: 1, episode: 3)) == -1)
        let folderPack = ["Show.S02E01-E02/Show.S02E01.mkv", "Show.S02E01-E02/Show.S02E02.mkv"]
        #expect(EpisodeFile.matchIndex(folderPack, hint: EpisodeHint(season: 2, episode: 2)) == 1)
    }
}
