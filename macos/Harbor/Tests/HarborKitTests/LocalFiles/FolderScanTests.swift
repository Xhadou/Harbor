import Foundation
import Testing
@testable import HarborKit

/// A folder of made-up files, gone again with the test.
private final class Folder {
    let path: String
    init(_ files: [String: String]) throws {
        path = FileManager.default.temporaryDirectory.appending(path: "scan-\(UUID().uuidString)").path(percentEncoded: false)
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        for (name, text) in files { try put(name, text) }
    }
    func put(_ name: String, _ text: String) throws {
        let to = at(name)
        try FileManager.default.createDirectory(atPath: (to as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try text.write(toFile: to, atomically: false, encoding: .utf8)
    }
    func at(_ name: String) -> String { path + "/" + name }
    func read(_ name: String) -> String? { try? String(contentsOfFile: at(name), encoding: .utf8) }
    func found(_ name: String) throws -> FolderScan.Found { try #require(try FolderScan.files(in: path, leastMB: 0).first { $0.path == at(name) }) }
    deinit { try? FileManager.default.removeItem(atPath: path) }
}

@Suite struct FolderScanTests {
    @Test func videosAreFoundAndNothingElse() throws {
        let f = try Folder(["A.MKV": "x", "sub/b.mp4": "xx", "sub/c.txt": "x", "._A.mkv": "x", "1/2/3/4/5/6/7/deep.mkv": "x", "1/2/3/4/5/6/7/8/deeper.mkv": "x"])
        try FileManager.default.createSymbolicLink(atPath: f.at("link.mkv"), withDestinationPath: f.at("A.MKV"))
        try FileManager.default.createSymbolicLink(atPath: f.at("round"), withDestinationPath: f.path)
        let found = try FolderScan.files(in: f.path, leastMB: 0)
        #expect(Set(found.map(\.path)) == [f.at("A.MKV"), f.at("sub/b.mp4"), f.at("1/2/3/4/5/6/7/deep.mkv")] && found.first { $0.filename == "b.mp4" }?.size == 2)
        #expect(try FolderScan.files(in: f.path, leastMB: 1).isEmpty)
        #expect(throws: FolderScan.Failure.self) { try FolderScan.files(in: f.at("none"), leastMB: 0) }
        #expect(throws: FolderScan.Failure.self) { try FolderScan.files(in: f.at("A.MKV"), leastMB: 0) }
    }

    @Test func subtitlesBesideAVideo() {
        #expect(FolderScan.subtitles(of: "Film.mkv", among: ["Film.mkv", "other.srt", "b.ass", "note.txt"]) == ["b.ass", "other.srt"])
        let many = ["A.mkv", "AB.mkv", "a.srt", "A.en.srt", "A-de.ASS", "A_fr.vtt", "AB.srt", "Ax.srt", "c.srt"]
        #expect(FolderScan.subtitles(of: "A.mkv", among: many) == ["A-de.ASS", "A.en.srt", "A_fr.vtt", "a.srt"] && FolderScan.subtitles(of: "AB.mkv", among: many) == ["AB.srt"])
    }

    @Test func whatTheyAreCalledAndSpeak() throws {
        let f = try Folder(["A.mkv": "", "B.mkv": "", "A.en.srt": "", "A.de.forced.srt": "", "a_fr.srt": "", "A.srt": "", "A.sdh.srt": "", "B.en.srt": ""])
        let s = FolderScan.sidecars(of: f.at("A.mkv"))
        #expect(s.map(\.title) == ["de.forced", "en", "sdh", "A.srt", "fr"] && s.map(\.language) == ["de", "en", nil, nil, "fr"] && s[1].path == f.at("A.en.srt"))
    }

    @Test func notesAreRead() {
        let n = FileNotes(Data("""
        <?xml version="1.0"?><movie><title> The Thing </title><premiered>1982-06-25</premiered><ratings><rating name="imdb"><value>8.2</value><votes>9</votes></rating></ratings>
        <runtime>109 min</runtime><genre>Horror</genre><genre>Horror</genre><genre>Mystery</genre><uniqueid type="TMDB">1091</uniqueid><id>tt0084787</id>
        <thumb aspect="poster" season="1">s</thumb><thumb aspect="poster">http://p</thumb><thumb aspect="logo">l</thumb><fanart><thumb>f</thumb></fanart></movie>
        """.utf8))
        #expect(n.title == "The Thing" && n.year == 1982 && n.rating == 8.2 && n.runtime == 109 && n.genres == ["Horror", "Mystery"] && n.tmdbId == 1091 && n.imdbId == "tt0084787")
        #expect(n.art == .init(poster: "http://p", logo: "l", backdrop: "f"))
        #expect(FileNotes(Data("<movie><rating>7.1</rating><id>42</id><year>1999</year></movie>".utf8)).tmdbId == 42)
        #expect(FileNotes(Data("<movie><title>x</title>".utf8)) == FileNotes() && FileNotes(Data()) == FileNotes())
    }

    @Test func notesNeverFetchAnything() throws {
        let f = try Folder(["secret": "hidden"])
        let n = FileNotes(Data(#"<!DOCTYPE m [<!ENTITY x SYSTEM "file://\#(f.at("secret"))">]><movie><title>&x;</title><plot>p</plot></movie>"#.utf8))
        #expect(n.title?.contains("hidden") != true)
    }
}

@Suite struct FileMatchingTests {
    private let thing = FileMatch(tmdbId: 1091, imdbId: "tt0084787", title: "The Thing", year: 1982, poster: "tp", rating: 8, runtime: 109, genres: ["Horror"])

    @Test func byTheName() async throws {
        let f = try Folder(["The.Thing.1982.1080p.mkv": "x", "Odd.One.1982.mkv": "x", "The.Thing.2011.mkv": "x"])
        let matching = FileMatching(lookup: { [thing] _, _, _ in thing }, now: 7)
        let a = await matching.entry(try f.found("The.Thing.1982.1080p.mkv"), .tmdb, folder: f.path)
        #expect(a.tmdbId == 1091 && a.needsReview == nil && a.poster == "tp" && a.addedAt == 7 && a.resolution == "1080p" && a.source == "tmdb" && a.folder == f.path)
        let b = await matching.entry(try f.found("Odd.One.1982.mkv"), .tmdb, folder: nil), c = await matching.entry(try f.found("The.Thing.2011.mkv"), .tmdb, folder: nil)
        #expect(b.needsReview == true && b.title == "Odd One" && b.tmdbId == 1091 && c.needsReview == true && c.year == 2011)
        let none = await FileMatching(lookup: { _, _, _ in nil }).entry(try f.found("The.Thing.2011.mkv"), .tmdb, folder: nil), noKey = await FileMatching(lookup: nil).entry(try f.found("The.Thing.2011.mkv"), .tmdb, folder: nil)
        #expect(none.needsReview == true && noKey.needsReview == nil && noKey.title == "The Thing")
    }

    @Test func byTheNotesBesideIt() async throws {
        let f = try Folder(["film/a.mkv": "x", "film/A.nfo": "<movie><title>Das Ding</title><genre>Horror</genre></movie>", "film/Poster.jpg": "x",
                            "show/tvshow.nfo": "<tvshow><title>Frasier</title><year>1993</year><tmdbid>3452</tmdbid><imdbid>tt0106004</imdbid></tvshow>", "show/season01-poster.jpg": "x",
                            "show/Season 1/frsr.S01E02.mkv": "x", "show/Season 1/frsr.S01E02.nfo": "<episodedetails><title>Space Quest</title><genre>Comedy</genre></episodedetails>", "bare/z.mkv": "x"])
        let matching = FileMatching(lookup: { [thing] _, _, _ in thing })
        let a = await matching.entry(try f.found("film/a.mkv"), .nfo, folder: nil)
        #expect(a.title == "Das Ding" && a.tmdbId == 1091 && a.rating == 8 && a.genres == ["Horror"] && a.poster == nil && a.localArt?.poster == f.at("film/Poster.jpg") && a.source == "nfo")
        let e = await matching.entry(try f.found("show/Season 1/frsr.S01E02.mkv"), .nfo, folder: nil)
        #expect(e.title == "Frasier" && e.year == 1993 && e.tmdbId == 3452 && e.imdbId == "tt0106004" && e.genres == ["Comedy"] && e.localArt?.poster == f.at("show/season01-poster.jpg") && e.needsReview == nil)
        #expect(await FileMatching(lookup: nil).entry(try f.found("bare/z.mkv"), .nfo, folder: nil).needsReview == true)
        #expect(FileMatching.notes(try FolderScan.files(in: f.path, leastMB: 0)) == 2)
    }

    @Test func tmdbIsAskedOnceForAShow() async {
        let http = web { a in
            switch a.path {
            case "search/tv": a.query["query"] == "Frasier" ? results([show(3452, "Frasier", ["genre_ids": [35]])]) : results([])
            case "tv/3452": ["external_ids": ["imdb_id": "tt0106004"], "vote_average": 7.9, "episode_run_time": [22], "genres": [["id": 35, "name": "Comedy"]]]
            default: nil
            }
        }
        let once = OnceMatched(browsing(http))
        let found = await withTaskGroup(of: FileMatch?.self) { g in
            for _ in 0..<5 { g.addTask { await once.match("Frasier", nil, true) } }
            return await g.reduce(into: []) { $0.append($1) }
        }
        #expect(found.allSatisfy { $0 == FileMatch(tmdbId: 3452, imdbId: "tt0106004", title: "Frasier", year: 2020, poster: "https://image.tmdb.org/t/p/w342/p3452.jpg", rating: 7.9, runtime: 22, genres: ["Comedy"]) })
        #expect(http.sent.count == 2)
        #expect(await once.match("Nobody", nil, true) == nil)
    }

    @Test func theExactNameAndYearGoBeforeABiggerOne() async {
        let http = web { a in
            a.path == "search/movie" ? ["results": [["id": 2, "title": "Gladiator II", "release_date": "2024-11-22"], ["id": 98, "title": "Gladiator", "release_date": "2000-05-05"]]] : nil
        }
        let b = browsing(http)
        #expect(await b.match("gladiator", year: 2000, show: false)?.tmdbId == 98)
        #expect(await b.match("Gladiator", year: 1992, show: false)?.tmdbId == 2)
        #expect(await b.match("Gladiator", year: nil, show: false)?.tmdbId == 2)
    }
}

@Suite struct FileExportTests {
    private let http = web { a in
        let images: JSON = ["posters": [["file_path": "/de.jpg", "iso_639_1": "de", "vote_average": 9], ["file_path": "/en.jpg", "iso_639_1": "en", "vote_average": 5], ["file_path": "/en2.jpg", "iso_639_1": "en", "vote_average": 6]],
                            "logos": [["file_path": "/l.svg", "vote_average": 1]], "backdrops": [["file_path": "/b.jpg", "vote_average": 1], ["file_path": "/b2.jpg", "vote_average": 3]]]
        if a.host == "image.tmdb.org" { return .string(a.path) }
        switch a.path {
        case "movie/1091":
            return ["title": "The Thing & Co", "original_title": "The Thing", "release_date": "1982-06-25", "vote_average": 8.16, "vote_count": 7, "overview": "Ice.", "runtime": 109, "imdb_id": "tt0084787",
                    "original_language": "en", "genres": [["id": 27, "name": "Horror"]], "production_companies": [["name": "Universal"]], "production_countries": [["name": "USA"]], "status": "Released", "images": images,
                    "credits": ["cast": [["id": 6856, "name": "Kurt Russell", "character": "MacReady", "profile_path": "/k.jpg"]],
                                "crew": [["id": 11770, "name": "John Carpenter", "job": "Director"], ["id": 5, "name": "Bill Lancaster", "job": "Screenplay"], ["id": 6, "name": "X", "job": "Gaffer"]]]]
        case "tv/3452":
            return ["name": "Frasier", "original_name": "Frasier", "first_air_date": "1993-09-16", "networks": [["name": "NBC"]], "images": images, "external_ids": ["imdb_id": "tt0106004"],
                    "seasons": [["season_number": 0, "poster_path": "/s0.jpg"], ["season_number": 1, "poster_path": "/s1.jpg"]], "number_of_seasons": 11]
        case "tv/3452/season/1": return ["episodes": [["id": 900, "episode_number": 2, "name": "Space Quest", "air_date": "1993-09-23", "vote_average": 7.44, "runtime": 23]]]
        default: return nil
        }
    }

    @Test func aFilmsNotesCanBeReadAgain() async throws {
        let f = try Folder(["The Thing.mkv": "x"])
        let art = try await FileExport(browsing: browsing(http), settings: nil, http: http).write([file(f.at("The Thing.mkv")) { $0.tmdbId = 1091 }])
        #expect(art == .init(poster: f.at("The Thing-poster.jpg"), logo: f.at("The Thing-clearlogo.svg"), backdrop: f.at("The Thing-fanart.jpg")))
        #expect(f.read("The Thing-poster.jpg") == #""/t/p/w500/en2.jpg""# && f.read("The Thing-fanart.jpg") == #""/t/p/w1280/b2.jpg""#)
        let text = try #require(f.read("The Thing.nfo"))
        for part in ["<title>The Thing &amp; Co</title>", "<value>8.2</value>", "<runtime>109</runtime>", #"<director tmdbid="11770">John Carpenter</director>"#, #"<credits tmdbid="5">Bill Lancaster</credits>"#,
                     "<role>MacReady</role>", "<studio>Universal</studio>", "<country>USA</country>", #"<uniqueid type="imdb" default="true">tt0084787</uniqueid>"#] { #expect(text.contains(part), "\(part)") }
        #expect(!text.contains("Gaffer") && !text.contains("tagline"))
        let back = FileNotes(Data(text.utf8))
        #expect(back.title == "The Thing & Co" && back.year == 1982 && back.tmdbId == 1091 && back.imdbId == "tt0084787" && back.rating == 8.2 && back.art.poster == "https://image.tmdb.org/t/p/w500/en2.jpg")
    }

    @Test func aShowsGoAboveItsSeasons() async throws {
        let f = try Folder(["Frasier/Season 1/f.S01E02.mkv": "x"])
        let e = episode(1, 2, f.at("Frasier/Season 1/f.S01E02.mkv")) { $0.tmdbId = 3452 }
        let art = try await FileExport(browsing: browsing(http), settings: ["nfoPosterSize": "original", "tmdbImageLangs": ["German"]], http: http).write([e])
        #expect(art.poster == f.at("Frasier/poster.jpg") && f.read("Frasier/poster.jpg") == #""/t/p/original/de.jpg""# && f.read("Frasier/season01-poster.jpg") != nil && f.read("Frasier/season00-poster.jpg") == nil)
        let show = FileNotes(Data(try #require(f.read("Frasier/tvshow.nfo")).utf8)), own = try #require(f.read("Frasier/Season 1/f.S01E02.nfo"))
        #expect(show.title == "Frasier" && show.tmdbId == 3452 && show.imdbId == "tt0106004" && show.art.poster == "https://image.tmdb.org/t/p/original/de.jpg")
        #expect(own.contains("<title>Space Quest</title>") && own.contains("<rating>7.4</rating>") && own.contains("<aired>1993-09-23</aired>") && own.contains(#"<uniqueid type="tmdbshow" default="false">3452</uniqueid>"#))
        #expect(FileExport.showFolder("/tv/Frasier/x.mkv") == "/tv/Frasier" && FileExport.showFolder("/tv/Frasier/Specials/x.mkv") == "/tv/Frasier")
    }

    @Test func whyNothingWasWritten() async throws {
        let film = file("/nowhere/x.mkv") { $0.tmdbId = 1091 }
        await #expect(throws: FileExport.Failure.noKey) { try await FileExport(browsing: browsing(http, key: nil), settings: nil, http: http).write([film]) }
        await #expect(throws: FileExport.Failure.unidentified) { try await FileExport(browsing: browsing(http), settings: nil, http: http).write([file("/a.mkv")]) }
        await #expect(throws: FileExport.Failure.noDetails) { try await FileExport(browsing: browsing(http), settings: nil, http: http).write([file("/a.mkv") { $0.tmdbId = 4 }]) }
        await #expect(throws: FileExport.Failure.unwritable) { try await FileExport(browsing: browsing(http), settings: nil, http: http).write([film]) }
    }
}
