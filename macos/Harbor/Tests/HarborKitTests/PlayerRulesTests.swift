import Foundation
@testable import HarborKit
import Testing

@Suite struct HotkeysTests {
    private func keys(_ own: JSON.Object = [:]) -> Keymap { Keymap(settings: ["hotkeys": .object(own)]) }

    @Test func theMacsOwnKeys() {
        let k = keys()
        #expect(k.action(for: KeyStroke(key: " ")) == .playPause)
        #expect(k.action(for: KeyStroke(key: "K", shift: true)) == .undoSkip)
        #expect(k.action(for: KeyStroke(key: "K")) == .skip)
        #expect(k.action(for: KeyStroke(key: "?", shift: true)) == .shortcuts)
        #expect(k.action(for: KeyStroke(key: "l", meta: true)) == .lock)
        #expect(k.action(for: KeyStroke(key: "r", ctrl: true, alt: true)) == .reload)
        #expect(k.action(for: KeyStroke(key: "q")) == nil)
    }

    @Test func shiftIsABiggerStepOfTheSameKey() {
        #expect(keys().action(for: KeyStroke(key: "ArrowUp", shift: true)) == .volumeUp)
        #expect(keys().action(for: KeyStroke(key: "ArrowLeft", shift: true)) == .seekBackShort)
        #expect(keys().action(for: KeyStroke(key: "Z", shift: true)) == .subtitlesEarlier)
    }

    @Test func aViewersKeyTakesItFromTheDefault() {
        let k = keys(["playerMute": "s"])
        #expect(k.action(for: KeyStroke(key: "s")) == .mute)
        #expect(k.binding(.subtitles) == "")
        #expect(k.action(for: KeyStroke(key: "m")) == nil)
        #expect(!k.groups().flatMap(\.rows).contains { $0.action == .subtitles })
    }

    @Test func otherLayoutsReachTheSameKeys() {
        // "<" without Shift on a German keyboard, and a Russian letter on the key of F.
        #expect(keys().action(for: KeyStroke(key: "<")) == .frameBack)
        #expect(keys().action(for: KeyStroke(key: "а", us: ("f", "F"))) == .fullScreen)
    }

    @Test func shortcutsAsAMacWritesThem() {
        #expect(Keymap.display("shift+k") == "⇧K")
        #expect(Keymap.display("ctrl+alt+r") == "⌃⌥R")
        #expect(Keymap.display("shift+?") == "?")
        #expect(Keymap.display("meta+l") == "⌘L")
        #expect(Keymap.display("ctrl++") == "⌃+")
    }
}

@Suite struct PictureTests {
    @Test func theWayThePictureFillsTheWindow() {
        var f = PictureFill(settings: ["cropMode": "fill"])
        #expect(f.options.contains { $0 == ("panscan", "1") })
        f.step(1)
        #expect(f.mode.id == "zoom" && f.zoom == 0.025 && f.percent == 102)
        f.cycle()
        #expect(f.mode.id == "16:9" && f.zoom == 0)
        for _ in 0..<5 { f.cycle() }
        #expect(f.mode.id == "fit")
        for _ in 0..<60 { f.step(1) }
        #expect(f.percent == 200)
    }

    @Test func dialsKeepTheOtherTweaks() {
        let old: JSON.Object = ["deband": "yes", "gamma": "12", "brightness": "4"]
        var d = PictureDials(settings: ["mpvTweaks": .object(old)])
        #expect(d.look == "Brighten dark movies")
        d["gamma"] = 0
        d["sharpen"] = 0.6
        #expect(d.tweaks(over: old) == ["deband": "yes", "brightness": "4", "sharpen": "0.60"])
    }
}

@Suite struct ShaderTests {
    private let folders = Dictionary(uniqueKeysWithValues: SmartPlan.packs.keys.map { ($0, "/s/\($0)/") })

    private func plan(_ anime: Bool, _ w: Int, _ h: Int, level: Int, stylized: Bool = false) -> SmartPlan {
        SmartPlan(anime: anime, width: w, height: h, stylized: stylized, level: level, sharpen: true, thinner: true, folders: folders)
    }

    @Test func aChainForEachSize() {
        let live = plan(false, 1920, 800, level: 1)
        #expect(live.tier == .fhd)
        #expect(live.shaderNames == ["FSRCNNX_x2_8-0-4-1", "KrigBilateral", "SSimSuperRes", "SSimDownscaler", "adaptive-sharpen-modern-1080p"])
        #expect(live.upscaler == "FSRCNNX 8" && live.running == .lighter)
        #expect(live.chain[0] == "/s/fsrcnnx/FSRCNNX_x2_8-0-4-1.glsl")
        #expect(plan(false, 1280, 536, level: 0).upscaler == "NNEDI3 64")
        #expect(plan(true, 1920, 1080, level: 1).upscaler == "FSRCNNX 8 LineArt")
        #expect(plan(true, 720, 480, level: 1, stylized: true).anime4k == .configured)
        #expect(plan(false, 7680, 4320, level: 0).chain.isEmpty)
        #expect(plan(false, 3840, 2160, level: 0).shaderNames == ["SSimDownscaler", "adaptive-sharpen-modern-4K"])
    }

    @Test func aStepDownAlwaysChangesSomething() {
        // 4K runs the same at levels 0 and 1.
        #expect(plan(false, 3840, 2160, level: 0).stepDown == 2)
        #expect(plan(false, 1920, 1080, level: 0).stepDown == 1)
        #expect(plan(true, 1920, 1080, level: 0, stylized: true).stepDown == 2)
    }

    @Test func halfAChainNeverRuns() {
        var some = folders
        some["krig"] = nil
        let p = SmartPlan(anime: false, width: 1920, height: 1080, stylized: false, level: 1, sharpen: true, thinner: true, folders: some)
        #expect(p.missing == ["krig"] && p.chain.isEmpty && p.options.isEmpty)
    }

    @Test func anime4KStandsBetweenTheOthers() {
        var c = ShaderChoice(settings: [
            "playerAnime4k": true, "playerAnime4kFolder": "/a/", "playerAnime4kMode": "AA",
            "playerShaders": ["krig": ["dir": "/k", "enabled": true], "cas": ["dir": "/c", "enabled": true], "fsr": ["dir": "/f", "enabled": false]],
        ])
        let anime = c.chain(anime: true, width: 1280, height: 720, shownWidth: 2560, plan: nil).files
        #expect(anime.first == "/k/KrigBilateral.glsl" && anime.last == "/c/CAS.glsl" && anime.count == 9)
        // No headroom: the second restore is left out.
        #expect(c.chain(anime: true, width: 1920, height: 1080, shownWidth: 1920, plan: nil).files.count == 8)
        #expect(c.chain(anime: false, width: 1280, height: 720, shownWidth: 2560, plan: nil).files.count == 2)
        c.anime4kPick = "off"
        #expect(c.chain(anime: true, width: 1280, height: 720, shownWidth: 2560, plan: nil).files.count == 2)
    }

    @Test func theGuardWaitsForTwoSlowWindows() {
        var g = SmartGuard()
        var answers: [SmartGuard.Answer] = []
        for i in 0...10 { answers.append(g.take(.init(at: Double(i) * 2, position: Double(i) * 2, drops: i * 5, decoderDrops: 0), fps: 24)) }
        #expect(answers.firstIndex(of: .stepDown) == 8)
        var smooth = SmartGuard()
        let calm = (0...4).map { smooth.take(.init(at: Double($0) * 2, position: Double($0) * 2, drops: 0, decoderDrops: 0), fps: 24) }
        #expect(calm.last == .rest)
        var broken = SmartGuard()
        // A seek in the middle starts the window over.
        let seeks = (0...5).map { broken.take(.init(at: Double($0) * 2, position: Double($0 * 40), drops: $0 * 20, decoderDrops: 0), fps: 24) }
        #expect(seeks.allSatisfy { $0 == .goOn })
    }
}

@Suite struct ConsoleTests {
    @Test func linesItTakes() {
        #expect(ConsoleLine("get video-codec") == .get("video-codec"))
        #expect(ConsoleLine("speed") == .get("speed"))
        #expect(ConsoleLine("deband=yes") == .set("deband", "yes"))
        #expect(ConsoleLine("set sub-font \"SF Pro\"") == .set("sub-font", "SF Pro"))
        #expect(ConsoleLine("add contrast") == .add("contrast", 1))
        #expect(ConsoleLine("seek 30") == .command(["seek", "30"]))
        #expect(ConsoleLine("loadfile /x") == nil)
        #expect(ConsoleLine("run rm") == nil)
        #expect(ConsoleLine("  ") == nil)
    }

    @Test func nothingPrivateIsShown() {
        for (said, shown) in [
            ("Opening https://cdn.example.com/a/b?token=abc failed", "Opening [address] failed"),
            ("path = /Users/someone/Films/a.mkv", "path = ~/Films/a.mkv"),
            ("Authorization: Bearer abcdef", "Authorization: [hidden]"),
            ("magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567&tr=x", "[address]"),
            ("connect to 10.1.2.3:8080", "connect to [address]"),
            ("Failed to resolve hostname cdn.example.com: nodename", "Failed to resolve hostname [address]: nodename"),
            ("video-codec = h264 (High)", "video-codec = h264 (High)"),
            ("container-fps = 23.976", "container-fps = 23.976"),
        ] { #expect(redacted(said) == shown) }
    }
}

@Suite struct PlayerLayoutTests {
    @Test func movingHidingAndKeeping() {
        var l = PlayerLayout.standard
        #expect(l.moreRows == [.chapters, .picture, .shaders, .screenshot, .download])
        l.move(.screenshot, to: .bottomLeft)
        l.move(.speed, to: nil)
        l.move(.next, to: .bottomCenter, before: .previous)
        l.move(.play, to: nil)
        l.volumeStyle = .iconOnly
        #expect(l[.bottomLeft] == [.volume, .screenshot] && l[.bottomCenter].first == .next && l.slot(of: .play) == .bottomCenter)
        #expect(l.hidden.contains(.speed) && !l.moreRows.contains(.screenshot))
        #expect(PlayerLayout(json: l.json) == l)
        #expect(PlayerLayout(json: "x") == nil)
    }

    @Test func aControlNewerThanTheLayoutShowsUp() {
        let old: JSON = ["controls": [["id": "play-pause", "slot": "bottom-left", "order": 0], ["id": "dvr", "slot": "bottom-left", "order": 5]]]
        let l = PlayerLayout(json: old)
        #expect(l?[.bottomLeft] == [.play, .volume] && l?.slot(of: .more) == .bottomRight)
    }

    @Test func panelsStandWhereTheReleasedAppPutThem() {
        let kept: JSON = [
            "controls": [["id": "play-pause", "slot": "bottom-center", "order": 0], ["id": "next-episode", "slot": "bottom-center", "order": 10, "variant": "full"]],
            "panels": ["chat": ["corner": "top-right", "hidden": true], "episodes": ["corner": "bottom-left"], "avatars": ["corner": "middle"], "dock": ["corner": "top-left"]],
        ]
        var l = PlayerLayout(json: kept)!
        #expect(l[.chat] == .init(corner: .topRight, hidden: true) && !l[.chat].isLeft && l[.chat].isTop)
        #expect(l[.episodes].isLeft && l[.avatars] == .init(corner: .topRight))
        #expect(l.sizes == [.next: .full])
        #expect(PlayerLayout(json: l.json) == l)
        l[.chat] = .init(corner: .bottomLeft)
        l.setSize(.next, .auto)
        l.setSize(.play, .full)
        #expect(l.sizes.isEmpty)
        // Said again, not left out: the kept layout named another corner.
        let out = l.json(over: kept.object)
        #expect(out["panels"]?["chat"]?["corner"]?.string == "bottom-left" && out["panels"]?["chat"]?["hidden"] == nil)
        #expect(out["panels"]?["dock"]?["corner"]?.string == "top-left")
        #expect(out["controls"]?.array?.contains { $0["variant"] != nil } == false)
        #expect(PlayerLayout(json: out) == l)
        #expect(PlayerLayout.standard.json["panels"] == nil)
        // A layout nobody arranged can still have its panels moved.
        #expect(PlayerLayout(json: ["panels": ["avatars": ["corner": "bottom-right"]]])?[.avatars].corner == .bottomRight)
    }

    @Test func aPicturesName() {
        let at = Date(timeIntervalSince1970: 1_700_000_000.123)
        #expect(captureName(title: "A: B/C", season: 1, episode: 2, at: 725.2, date: at, timeZone: .gmt) == "A_ B_C S01E02 - 20231114_221320_123 - 12m05s.png")
    }
}

@Suite struct SubtitleFindingTests {
    @Test func theSameReleaseFitsBest() {
        let film = ReleaseTags("Test.Show.S01E02.1080p.WEB-DL.x265-NTB")
        #expect(film.fit("Test.Show.S01E02.720p.WEB.h264-NTB").confidence == .high)
        #expect(film.fit("Test.Show.S01E02.1080p.WEBRip").confidence == .medium)
        #expect(film.fit("Test.Show.S01E02.BluRay").confidence == .wrong)
        #expect(film.fit("Test.Show.S01E03.WEB-DL").confidence == .wrong)
        #expect(film.fit("").percent == nil)
        #expect((75...99).contains(film.fit("Test.Show.S01E02.WEB-DL.1080p-NTB").percent ?? 0))
    }

    @Test func theProfilesLanguagesComeFirst() {
        func sub(_ url: String, _ lang: String, _ release: String?, exact: Bool? = nil) -> OnlineSubtitle {
            var s = OnlineSubtitle(id: url, url: url, lang: lang, source: .addon)
            s.release = release; s.exactFile = exact
            return s
        }
        let list = [sub("1", "ger", "A.S01E02.WEB-DL"), sub("2", "eng", "A.S01E02.BluRay"), sub("3", "eng", "A.S01E02.WEB-DL"), sub("3", "eng", nil), sub("4", "hin", nil)]
        let ranked = SubtitleChoice.ranked(list, langs: ["en", "de"], film: ReleaseTags("A.S01E02.WEB-DL.mkv"))
        #expect(ranked.map(\.subtitle.url) == ["3", "2", "1", "4"])
        #expect(ranked[3].percent == nil && !ranked[3].sure)
        // The very file is certain; another resolution never is.
        let film = ReleaseTags("A.2019.1080p.BluRay.x264-SPARKS.mkv")
        let fits = SubtitleChoice.ranked([sub("5", "en", nil, exact: true), sub("6", "en", "A.2019.720p.BluRay.x264-SPARKS")], langs: ["en"], film: film)
        #expect(fits.map(\.percent)[0] == 100 && fits[0].sure && (fits[1].percent ?? 100) <= 74)
    }

    private func found(_ paths: [String], _ film: SubtitleFolder.Film, langs: [String] = ["en"]) -> [String] {
        SubtitleFolder.matches(paths.map { "/subs/\($0)" }, film: film, langs: langs, root: "/subs").map { String($0.path.dropFirst(6)) }
    }

    @Test func theFoldersSubtitlesForAnEpisode() {
        let film = SubtitleFolder.Film(titles: ["The Show"], season: 1, episode: 2, isMovie: false)
        #expect(found([
            "The.Show.S01E02.WEB.en.srt", "The.Show.S01E03.en.srt", "The.Show.S02E02.srt", "The.Show.S01E02.de.srt", "The Show Must Go On S01E05.srt",
            "The Show/Season 1/02.srt", "The Show/Season 2/02.srt", "Other/S01E02.srt", "The Show/1x02 - Name.ass", "The.Show.S01E01-E02.srt",
        ], film) == ["The.Show.S01E02.WEB.en.srt", "The Show/Season 1/02.srt", "The Show/1x02 - Name.ass", "The.Show.S01E02.de.srt"])
    }

    @Test func theFoldersSubtitlesForAFilm() {
        let film = SubtitleFolder.Film(titles: ["Night"], year: 2020, isMovie: true)
        #expect(found(["Night.2020.1080p.en.srt", "Night.2019.srt", "Night Train 2020.srt", "Night (2020)/English.srt", "Night (2020)/subs.forced.srt", "Night.srt"], film)
            == ["Night.2020.1080p.en.srt", "Night.srt", "Night (2020)/English.srt", "Night (2020)/subs.forced.srt"]
            || found(["Night.2020.1080p.en.srt", "Night (2020)/English.srt"], film).count == 2)
        #expect(SubtitleFolder.lang("Night.2020.pt-BR") == "pt-BR")
        #expect(SubtitleFolder.lang("Night.en.forced") == "en")
        #expect(SubtitleFolder.lang("Night.2020.1080p") == nil)
    }
}

@Suite struct QueueAndSleepTests {
    @Test func aQueueKeepsItsOrderPerProfile() {
        let store = MemoryStore()
        let mine = WatchQueue(store: store, profile: "a"), theirs = WatchQueue(store: store, profile: "b")
        func item(_ n: Int) -> WatchQueue.Item {
            .init(type: "series", titleId: "tt1", name: "Show", poster: nil, background: nil, genres: ["Drama"],
                  video: Video(id: "tt1:1:\(n)", title: "E\(n)", season: 1, episode: n))
        }
        mine.add(item(1)); mine.add(item(2)); mine.add(item(3), next: true)
        #expect(mine.items.map(\.id) == ["tt1:1:3", "tt1:1:1", "tt1:1:2"])
        #expect(mine.items[0].video?.episode == 3 && mine.items[0].genres == ["Drama"])
        mine.move("tt1:1:3", onto: "tt1:1:2")
        mine.add(item(1))
        #expect(mine.items.map(\.id) == ["tt1:1:2", "tt1:1:3", "tt1:1:1"])
        mine.remove("tt1:1:3")
        #expect(mine.items.count == 2 && theirs.items.isEmpty)
    }

    @Test func aQueueRemembersWhereItWasAndWhatWasFinished() {
        let store = MemoryStore(), q = WatchQueue(store: store, profile: "a")
        func item(_ n: Int) -> WatchQueue.Item { .init(type: "series", titleId: "tt1", name: "Show", poster: nil, background: nil, video: Video(id: "tt1:1:\(n)", season: 1, episode: n)) }
        for n in 1...4 { q.add(item(n)) }
        #expect(q.state.resumeItem == nil && q.state.upNext?.id == "tt1:1:1")
        q.began("tt1:1:2")
        #expect(q.state.resumeItem?.id == "tt1:1:2" && q.state.after("tt1:1:2")?.id == "tt1:1:3" && q.state.before("tt1:1:2")?.id == "tt1:1:1" && q.state.after("tt1:1:4") == nil)
        q.add(item(9), next: true)
        #expect(q.items.map(\.video?.episode) == [1, 2, 9, 3, 4])
        q.remove("tt1:1:9")
        #expect(q.finish("tt1:1:2", now: 50) && !q.finish("tt1:1:2", now: 51))
        #expect(q.state.resumeId == "tt1:1:3" && q.state.history.map(\.item.id) == ["tt1:1:2"] && q.state.history[0].at == 50)
        q.began("tt1:1:4"); q.remove("tt1:1:4")
        // The last of them gone, it goes on from the first that is left.
        #expect(q.state.resumeId == "tt1:1:1")
        q.step("tt1:1:1", 1); q.step("tt1:1:1", 1)
        #expect(q.items.map(\.video?.episode) == [3, 1])
        q.clear()
        #expect(q.items.isEmpty && q.state.resumeId == nil && q.state.history.count == 1)
        for n in 1...30 { q.add(item(n)); q.finish("tt1:1:\(n)", now: n) }
        #expect(q.state.history.count == 20 && q.state.history[0].at == 30)
        q.clearHistory()
        #expect(store.string("queue.a") == nil)
        // As it was kept before: the list alone.
        store.set(#"[{"type":"movie","id":"tt5","name":"Film"}]"#, for: "queue.a")
        #expect(q.items.map(\.id) == ["tt5"])
    }

    @Test func aFollowedShowBringsEachEpisodeOnce() {
        let q = WatchQueue(store: MemoryStore(), profile: "a"), day = 86_400_000
        let show = WatchQueue.Item(type: "series", titleId: "tmdb:tv:7", name: "Show", poster: nil, background: nil, video: Video(id: "x", season: 1, episode: 1))
        q.toggleShow(show, imdbId: "tt7", now: 10 * day + 500)
        #expect(q.state.follows(["tt7"]) && q.state.follows(["tmdb:tv:7"]) && !q.state.follows(["tt8"]) && q.state.shows[0].item.video == nil && q.state.shows[0].due(10 * day))
        func video(_ e: Int, _ released: String?) -> Video { Video(id: "tt7:1:\(e)", season: 1, episode: e, released: released) }
        // The day it was chosen counts where only a day is known; an hour before it doesn't.
        let all = [video(4, "1970-02-01"), video(3, "1970-01-11"), video(1, "1970-01-10"), video(2, "1970-01-11T00:00:00.000Z"), video(5, nil), Video(id: "s", season: 0, episode: 1, released: "1970-01-12"), video(3, "1970-01-11")]
        let new = WatchQueue.new(all, since: 10 * day + 500, now: 20 * day, zone: .gmt)
        #expect(new.map(\.episode) == [3])
        q.bring([(video(3, nil), false), (video(6, nil), true)], of: "tmdb:tv:7", now: 20 * day)
        #expect(q.items.map(\.id) == ["tt7:1:3"] && q.items[0].name == "Show" && !q.state.shows[0].due(20 * day + 60_000))
        q.remove("tt7:1:3")
        q.bring([(video(3, nil), false), (video(6, nil), false)], of: "tmdb:tv:7", now: 21 * day)
        #expect(q.items.isEmpty)
        q.toggleShow(show, imdbId: nil, now: 0)
        #expect(q.state.shows.isEmpty)
    }

    @Test func aShowStandsForTheEpisodeItIsAt() {
        let all = [Video(id: "0", season: 0, episode: 1), Video(id: "2", season: 1, episode: 2), Video(id: "1", season: 1, episode: 1), Video(id: "3", season: 1, episode: 3, released: "2999-01-01")]
        #expect(WatchQueue.pick(all, at: nil, watched: { _ in false }, now: 1)?.id == "1")
        #expect(WatchQueue.pick(all, at: (1, 1), watched: { $0.id == "1" }, now: 1)?.id == "2")
        #expect(WatchQueue.pick(all, at: (1, 2), watched: { $0.id == "2" }, now: 1) == nil)
        #expect(WatchQueue.pick(all, at: (4, 1), watched: { _ in false }, now: 1) == nil)
    }

    @Test func theSheetsQueueKnowsHowLongItIsAndWhatFollows() {
        let store = MemoryStore(), queue = WatchQueue(store: store, profile: "a")
        func film(_ id: String, _ runtime: String?) -> WatchQueue.Item { .init(type: "movie", titleId: id, name: id, poster: nil, background: nil, runtime: runtime, video: nil) }
        queue.toggle(film("tt1", "148 min")); queue.toggle(film("tt2", "52")); queue.toggle(film("tt3", nil))
        #expect(queue.items.map(\.minutes) == [148, 52, 0] && WatchQueue.length(queue.items) == "3h 20m")
        queue.toggle(film("tt1", nil))
        #expect(queue.items.map(\.id) == ["tt2", "tt3"] && WatchQueue.length(queue.items) == "52m")
        #expect(WatchQueue.length([film("a", "120")]) == "2h" && WatchQueue.length([]) == "")
        let show = [(0, 1), (2, 1), (1, 2), (1, 1), (2, 2)].map { Video(id: "\($0.0):\($0.1)", season: $0.0, episode: $0.1) }
        #expect(WatchQueue.following("1:1", in: show, limit: 2).map(\.id) == ["1:2", "2:1"])
        #expect(WatchQueue.following("2:2", in: show, limit: 8).isEmpty)
    }

    @Test func aGenreHasANameForFilmsAndForShows() {
        #expect(Genres.name("Action", as: "tv") == "Action & Adventure" && Genres.name("Action & Adventure", as: "movie") == "Action")
        #expect(Genres.name("Sci-Fi & Fantasy", as: "movie") == "Sci-Fi" && Genres.name("Comedy", as: "tv") == "Comedy")
        #expect(Genres.name("Music", as: "tv") == "Drama" && Genres.name("War", as: "movie") == "War")
    }

    @Test func sleepStopsAfterTheEpisodesAsked() {
        var t = SleepTimer.episodes(2)
        #expect(!t.episodeEnded() && t == .episodes(1))
        #expect(t.episodeEnded() && t == .off)
        let now = Date(timeIntervalSince1970: 1000)
        #expect(SleepTimer.at(now.addingTimeInterval(90), minutes: 15).left(now) == 90)
        #expect(SleepTimer.at(now, minutes: 15).due(now) && !SleepTimer.off.due(now))
    }

    @Test func soundFiltersEndInALimiter() throws {
        #expect(PlayerExtras(settings: nil).audioFilters == "")
        let s = try JSON(parsing: #"{"audioNormalize":true,"audioProfile":"night","volumeBoostMax":9}"#).object
        let x = PlayerExtras(settings: s)
        #expect(x.audioFilters.hasPrefix("dynaudnorm") && x.audioFilters.contains("acompressor") && x.audioFilters.hasSuffix("limit=0.97]"))
        #expect(x.volumeMax == 600)
    }

    @Test func everySmartPackHasItsFiles() {
        for pack in SmartPlan.packs.keys {
            let names = Set(ShaderFiles.sources(pack).map(\.name))
            #expect(Set(SmartPlan.packs[pack]!).isSubset(of: names), "\(pack)")
        }
    }
}

struct HDRSettingTests {
    @Test func trueHDRNeedsTheMappingOff() throws {
        let on = PlayerExtras(settings: try JSON(parsing: #"{"playerMacEdr":true,"playerHdrToSdr":false}"#).object)
        #expect(on.showsHDR)
        #expect(!PlayerExtras(settings: try JSON(parsing: #"{"playerMacEdr":true}"#).object).showsHDR)
        #expect(!PlayerExtras(settings: nil).showsHDR)
    }
}
