import Foundation
import Testing
@testable import HarborKit

func file(_ path: String, title: String = "The Thing", year: Int? = 1982, _ type: LocalFile.Kind = .movie, folder: String? = "/movies", at: Int = 1, _ more: (inout LocalFile) -> Void = { _ in }) -> LocalFile {
    var f = LocalFile(path: path, filename: (path as NSString).lastPathComponent, title: title, type: type, addedAt: at)
    f.year = year; f.folder = folder
    more(&f)
    return f
}

func episode(_ s: Int, _ e: Int, _ path: String? = nil, title: String = "Frasier", _ more: (inout LocalFile) -> Void = { _ in }) -> LocalFile {
    file(path ?? "/tv/\(title).S0\(s)E0\(e).mkv", title: title, year: nil, .show) { $0.season = s; $0.episode = e; more(&$0) }
}

@Suite struct FileNameTests {
    /// What parseFilename makes of them.
    @Test(arguments: [
        ("The.Thing.1982.1080p.BluRay.x264.mkv", "The Thing", 1982, false, nil, nil, nil, "1080p"),
        ("Frasier.S01E03-E04.720p.WEB-DL.mkv", "Frasier", nil, true, 1, 3, 4, "720p"),
        ("Frasier - 1x05 - Here's Looking at You.avi", "Frasier", nil, true, 1, 5, 5, nil),
        ("Season 2 Episode 7.mp4", "Season 2 Episode 7", nil, true, 2, 7, 7, nil),
        ("Show.Name.Season.2.Episode.07.mkv", "Show Name", nil, true, 2, 7, 7, nil),
        ("[Group] Cowboy Bebop - 05 [1080p].mkv", "Cowboy Bebop - 05", nil, false, nil, nil, nil, "1080p"),
        ("Breaking.Bad.S05.Extras.02.mkv", "Breaking Bad", nil, true, 0, 5, 5, nil),
        ("Dark S2 Bonus.mkv", "Dark", nil, true, 0, 2, 2, nil),
        ("Amélie (2001).mkv", "Amélie", 2001, false, nil, nil, nil, nil),
        ("Doctor.Who.2005.S01E01.Rose.mkv", "Doctor Who", 2005, true, 1, 1, 1, nil),
        ("The.Office.US.S03E10E11.mkv", "The Office US", nil, true, 3, 10, 11, nil),
        ("A.Film_with_underscores.1999.DVDRip.avi", "A Film with underscores", 1999, false, nil, nil, nil, nil),
        ("....mkv", "...", nil, false, nil, nil, nil, nil),
        ("2012.mkv", "2012", 2012, false, nil, nil, nil, nil),
        ("Mr. Robot S01E01 (2015).MKV", "Mr Robot", 2015, true, 1, 1, 1, nil),
        ("S01E02.mkv", "S01E02", nil, true, 1, 2, 2, nil),
        ("WALL-E (2008) {imdb-tt0910970}.mkv", "WALL-E", 2008, false, nil, nil, nil, nil),
        ("Spider-Man - No Way Home 2021 480p.m2ts", "Spider-Man - No Way Home", 2021, false, nil, nil, nil, "480p"),
        ("X-Men '97 S01E01.mkv", "X-Men '97", nil, true, 1, 1, 1, nil),
        ("千と千尋の神隠し (2001).mkv", "千と千尋の神隠し", 2001, false, nil, nil, nil, nil),
        ("Planet.Earth.II.2016.S01E01.2160p.mkv", "Planet Earth II", 2016, true, 1, 1, 1, "2160p"),
        ("Movie - Title - .mkv", "Movie - Title", nil, false, nil, nil, nil, nil),
    ] as [(String, String, Int?, Bool, Int?, Int?, Int?, String?)])
    func read(_ c: (String, String, Int?, Bool, Int?, Int?, Int?, String?)) {
        let n = FileName(c.0)
        #expect(n.title == c.1 && n.year == c.2 && n.isShow == c.3 && n.season == c.4 && n.episode == c.5 && n.episodeEnd == c.6 && n.resolution == c.7, "\(n)")
    }

    /// The current app takes the first year it sees for the film's, and finds nothing.
    @Test func aYearInTheNameIsNotTheFilms() {
        for (name, title, year) in [("Blade Runner 2049 (2017) [4K].mkv", "Blade Runner 2049", 2017), ("2001.A.Space.Odyssey.1968.mkv", "2001 A Space Odyssey", 1968), ("1917.2019.1080p.mkv", "1917", 2019)] {
            let n = FileName(name)
            #expect(n.title == title && n.year == year)
        }
    }

    @Test func idsAreTheCurrentApps() {
        #expect(LocalFile.id("/Users/a/Filme/Das Boot (1981).mkv") == "local-45qv1p" && LocalFile.id("/m/é.mkv") == "local-912dw5")
    }
}

// local-library-grouping.test.ts
@Suite struct LocalKeyTests {
    @Test func filesOfOneFilmShareItsKey() {
        let a = file("/a/The.Thing.1982.1080p.BluRay.x264.mkv") { $0.tmdbId = 1091 }, b = file("/b/The.Thing.1982.2160p.UHD.BluRay.REMUX.HDR.mkv") { $0.tmdbId = 1091 }
        #expect(a.versionKey == b.versionKey && a.versionKey == "tmdb:movie:1091")
        let c = file("/a/a.mkv") { $0.imdbId = "tt0084787" }, d = file("/b/b.mkv", title: "The Thing (1982)") { $0.imdbId = "tt0084787" }
        #expect(c.versionKey == d.versionKey && c.versionKey == "tt0084787")
    }

    @Test func unknownOnesGoByNameAndYear() {
        #expect(file("/a/a.mkv").versionKey == "title:movie:thething:1982" && file("/b/b.mkv", title: "the  thing.").versionKey == "title:movie:thething:1982")
        #expect(file("/b/b.mkv", year: 2011).versionKey != file("/a/a.mkv").versionKey)
        #expect(file("/a/a.mkv", title: "Some Rip", year: nil).versionKey == "title:movie:somerip:?")
        #expect(file("/a", title: "Fargo", year: 1996).titleKey != file("/b", title: "Fargo", year: 1996, .show).titleKey)
    }

    @Test func episodesAreKeptApart() {
        let a = episode(1, 1) { $0.tmdbId = 60622 }, b = episode(1, 1, "/b/b.mkv") { $0.tmdbId = 60622 }, c = episode(1, 2) { $0.tmdbId = 60622 }
        #expect(a.versionKey == b.versionKey && a.versionKey != c.versionKey && a.versionKey == "tmdb:tv:60622:s1e1")
    }

    @Test func theBestVersionComesFirst() {
        let names = ["x.720p.HDTV.mkv", "x.1080p.WEB-DL.mkv", "x.2160p.BluRay.REMUX.mkv", "x.2160p.WEB-DL.DV.mkv", "x.1080p.BluRay.mkv"]
        let sorted = LocalFile.best(names.map { file("/a/\($0)") }).map(\.filename)
        #expect(sorted == ["x.2160p.WEB-DL.DV.mkv", "x.2160p.BluRay.REMUX.mkv", "x.1080p.BluRay.mkv", "x.1080p.WEB-DL.mkv", "x.720p.HDTV.mkv"])
        #expect(LocalFile.best([file("/a.mkv") { $0.size = 1 }, file("/b.mkv") { $0.size = 2 }]).map(\.path) == ["/b.mkv", "/a.mkv"])
    }
}

// local-library-removals.test.ts, local-library-hydration.test.ts
@Suite struct LocalLibraryTests {
    private func paths(_ l: LocalLibrary) -> [String] { l.files.map(\.path) }

    @Test func whatWasTakenOutStaysOut() throws {
        let gone = file("/movies/removed.mkv"), kept = file("/movies/kept.mkv"), new = file("/movies/new.mkv")
        var l = LocalLibrary()
        l.add([gone, kept])
        l.remove([gone.id])
        #expect(l.add([gone, kept, new]) == 2 && paths(l) == [kept.path, new.path])
        var again = try JSONDecoder().decode(LocalLibrary.self, from: JSONEncoder().encode(l))
        #expect(again == l && again.add([gone]) == 0 && paths(again) == [kept.path, new.path])
    }

    @Test func addingByHandBringsBackOnlyItsOwn() {
        let a = file("/movies/a.mkv"), b = file("/elsewhere/b.mkv", folder: "/elsewhere")
        var l = LocalLibrary()
        l.add([a, b])
        l.removeFolder("/movies")
        l.remove([b.id])
        #expect(l.add([file("/movies/a.mkv", folder: "/"), b]) == 0)
        #expect(l.add([a], restoring: true) == 1 && l.add([b]) == 0 && paths(l) == [a.path])
    }

    @Test func aKeptListIsReadWithoutWhatWasTakenOut() {
        let l = LocalLibrary(files: [file("/movies/a.mkv"), file("/movies/b.mkv", at: 5)], removed: ["/movies/a.mkv"])
        #expect(paths(l) == ["/movies/b.mkv"] && l.removed == ["/movies/a.mkv"])
    }

    @Test func theNewestComeFirstAndOneIsReplacedByItself() {
        var l = LocalLibrary()
        l.add([file("/a", at: 1), file("/b", at: 3), file("/c", at: 2)])
        #expect(paths(l) == ["/b", "/c", "/a"])
        l.add([file("/a", title: "Other", at: 4)])
        #expect(paths(l) == ["/a", "/b", "/c"] && l.files[0].title == "Other" && l.folders == [.init(path: "/movies", count: 3)])
    }

    @Test func anUnreadableFileIsSetAside() async throws {
        let at = FileManager.default.temporaryDirectory.appending(path: "local-\(UUID().uuidString)/l.json"), store = LocalLibraryStore(file: at)
        defer { try? FileManager.default.removeItem(at: at.deletingLastPathComponent()) }
        #expect(await store.load() == nil)
        var l = LocalLibrary()
        l.add([file("/a")])
        try await store.save(l)
        #expect(await store.load() == l)
        try Data("{".utf8).write(to: at)
        #expect(await store.load() == nil)
        #expect(try Data(contentsOf: at.appendingPathExtension("unreadable")) == Data("{".utf8))
    }

    @Test func entriesOfTheCurrentAppAreRead() {
        let o = JSON.parse(#"{"id":"local-1","path":"/tv/Frasier.S01E03-E04.mkv","filename":"Frasier.S01E03-E04.mkv","title":"Frasier","year":null,"type":"movie","size":12,"rating":7.5,"runtime":22,"genres":["Comedy"],"tmdbId":3452,"imdbId":null,"season":null,"addedAt":9,"needsReview":true,"localArt":{"poster":"/tv/poster.jpg"},"folder":"/tv","more":1}"#).object!
        let f = LocalFile(o)!
        #expect(f.type == .show && f.season == 1 && f.episode == 3 && f.episodeEnd == 4 && f.tmdbId == 3452 && f.needsReview == true && f.id == "local-1")
        #expect(f.art == "file:///tv/poster.jpg" && f.titleId == "tmdb:tv:3452" && f.genres == ["Comedy"] && LocalFile([:]) == nil)
    }

    @Test func aTitlesFilesAreFound() {
        var l = LocalLibrary()
        l.add([file("/a.1080p.mkv") { $0.imdbId = "tt1"; $0.tmdbId = 1 }, file("/a.2160p.mkv") { $0.tmdbId = 1 },
               episode(1, 3, "/tv/F.S01E03-E04.mkv") { $0.imdbId = "tt2"; $0.episodeEnd = 4 }, episode(1, 5) { $0.imdbId = "tt2" }, episode(2, 1) { $0.imdbId = "tt2" }, file("/u.mkv", title: "Unknown")])
        #expect(l.files(of: ServerIdentity(tmdbId: 1, imdbId: "tt1"), .movie).map(\.path) == ["/a.2160p.mkv", "/a.1080p.mkv"])
        #expect(l.files(of: ServerIdentity(imdbId: "tt2", season: 1, episode: 4), .series).map(\.episode) == [3])
        #expect(l.files(of: ServerIdentity(imdbId: "tt2", season: 1, episode: 6), .series).isEmpty && l.files(of: ServerIdentity(tmdbId: 1), .series).isEmpty)
        let double = l.files.first { $0.episode == 3 }!, last = l.files.first { $0.season == 2 }!
        #expect(l.after(double)?.episode == 5 && l.after(l.after(double)!)?.season == 2 && l.after(last) == nil)
        let unknown = l.files.first { $0.title == "Unknown" }!
        #expect(LocalFile.isOwnId(unknown.titleId) && l.file(titleId: unknown.titleId) == unknown)
    }

    @Test func pickedByHand() {
        var l = LocalLibrary()
        l.add([episode(1, 1, title: "frsr") { $0.needsReview = true }, episode(1, 2, title: "frsr") { $0.needsReview = true }])
        l.identify(Set(l.files.map(\.id)), as: TitleMatch(id: 3452, name: "Frasier", year: 1993, poster: "p", overview: ""), ServerIdentity(tmdbId: 3452, imdbId: "tt0106004"), movie: false)
        #expect(l.groups.count == 1 && l.files.allSatisfy { $0.title == "Frasier" && $0.imdbId == "tt0106004" && $0.needsReview == nil && $0.year == 1993 })
    }

    @Test func whatToCarryOnWith() {
        var l = LocalLibrary()
        l.add([file("/a.mkv") { $0.tmdbId = 1 }, file("/b.mkv", title: "B"), episode(1, 1) { $0.imdbId = "tt2" }, episode(1, 2) { $0.imdbId = "tt2" }, episode(1, 1, title: "Done")])
        func f(_ p: String) -> LocalFile { l.files.first { $0.path == p }! }
        func w(_ p: String, _ ms: Int, _ at: Int) -> LocalLibrary.Watched { .init(file: f(p), place: .init(offsetMs: ms, durationMs: 1000, at: at)) }
        let c = l.carryOn([w("/a.mkv", 100, 1), w("/b.mkv", 995, 5), w("/tv/Frasier.S01E01.mkv", 990, 4), w("/tv/Done.S01E01.mkv", 990, 6)], point: 0.9)
        #expect(c.map(\.file.path) == ["/tv/Frasier.S01E02.mkv", "/a.mkv"] && c.map(\.offsetMs) == [0, 100])
    }

    @Test func placesAreEachProfilesOwn() {
        let store = MemoryStore()
        var p = LocalPlaces(store, profile: "a")
        for i in 0..<61 { p.put("f\(i)", .init(offsetMs: 1, durationMs: 2, at: i)) }
        p.keep(store, profile: "a")
        #expect(LocalPlaces(store, profile: "a") == p && p.places.count == 60 && p.places["f0"] == nil && LocalPlaces(store, profile: "b").places.isEmpty)
    }
}

@Suite struct LocalShelfTests {
    private let groups: [LocalGroup] = {
        var l = LocalLibrary()
        l.add([file("/a.mkv", title: "Alien", year: 1979, at: 3) { $0.genres = ["Horror", "Science Fiction"]; $0.rating = 8; $0.runtime = 117 },
               file("/b.mkv", title: "Brazil", year: nil, at: 2) { $0.genres = ["Comedy"]; $0.runtime = 132 },
               file("/b.720p.mkv", title: "Brazil", year: nil, at: 1) { $0.runtime = 132 },
               episode(1, 2) { $0.genres = ["Comedy"]; $0.addedAt = 9 }, episode(1, 1) { $0.addedAt = 1 }])
        return l.groups
    }()

    private func shown(_ change: (inout ServerShelf) -> Void) -> [String] {
        var s = ServerShelf()
        change(&s)
        return s.shown(groups).map(\.head.title)
    }

    @Test func versionsAndEpisodesAreOneCard() {
        #expect(groups.count == 3 && groups.first { $0.head.title == "Brazil" }!.files.count == 2)
        #expect(groups.first(where: \.isShow)!.files.map(\.episode) == [1, 2])
    }

    @Test func sortedWithTheUnknownLast() {
        #expect(shown { _ in } == ["Frasier", "Alien", "Brazil"])
        #expect(shown { $0.sort = .title; $0.descending = false } == ["Alien", "Brazil", "Frasier"])
        #expect(shown { $0.sort = .rating; $0.descending = false }.first == "Alien" && shown { $0.sort = .rating }.first == "Alien")
        #expect(shown { $0.sort = .runtime } == ["Frasier", "Brazil", "Alien"] && shown { $0.sort = .runtime; $0.descending = false } == ["Frasier", "Alien", "Brazil"])
    }

    @Test func anyOfTheGenresWillDo() {
        #expect(Set(shown { $0.genres = ["Horror", "Comedy"] }) == ["Alien", "Brazil", "Frasier"])
        #expect(shown { $0.genres = ["Horror"] } == ["Alien"] && shown { $0.kind = .series } == ["Frasier"] && shown { $0.text = " bra" } == ["Brazil"])
        #expect(ServerShelf.genres(groups).map(\.name) == ["Comedy", "Horror", "Science Fiction"] && ServerShelf.genres(groups)[0].count == 2)
    }
}
