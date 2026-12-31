import Foundation
import Synchronization
import Testing
@testable import HarborKit

private let hash = String(repeating: "ab", count: 20)
private let quick = DebridPause { _ in }

/// Answers in turn, by "METHOD path" (the query left out); the last one stays.
private final class Talk: HTTPClient {
    private let left: Mutex<[String: [HTTPResponse]]>
    private let sent_ = Mutex<[HTTPRequest]>([])
    init(_ answers: [String: [HTTPResponse]]) { left = Mutex(answers) }
    convenience init(_ answers: [String: String]) { self.init(answers.mapValues { [HTTPResponse(200, $0)] }) }
    var sent: [HTTPRequest] { sent_.withLock { $0 } }
    var paths: [String] { sent.map { "\($0.method) \(URLComponents(string: $0.url)!.path)" } }

    func send(_ r: HTTPRequest) async throws -> HTTPResponse {
        sent_.withLock { $0.append(r) }
        let key = "\(r.method) \(URLComponents(string: r.url)!.path)"
        return left.withLock { a in
            guard var list = a[key], let first = list.first else { return HTTPResponse(404, "{}") }
            if list.count > 1 { list.removeFirst(); a[key] = list }
            return first
        }
    }
}

private func code(_ work: () async throws -> some Sendable) async -> String? {
    do { _ = try await work(); return nil } catch let f as DebridFailure { return f.code } catch let r as DebridDesk.Refused { return r.code } catch { return "\(error)" }
}

struct DebridServiceTests {
    // MARK: Real-Debrid

    private let rdFiles = #"[{"id":1,"path":"/Show.S01E01.mkv","bytes":900,"selected":0},{"id":2,"path":"/Show.S01E02.mkv","bytes":800,"selected":1},{"id":3,"path":"/a.txt","bytes":1,"selected":0}]"#

    @Test func realDebridSelectsTheEpisodesFileAndUnrestrictsItsLink() async throws {
        let http = Talk([
            "POST /rest/1.0/torrents/addMagnet": [HTTPResponse(201, #"{"id":"T1"}"#)],
            "GET /rest/1.0/torrents/info/T1": [
                HTTPResponse(200, #"{"status":"waiting_files_selection","files":\#(rdFiles),"links":[]}"#),
                HTTPResponse(200, #"{"status":"downloaded","files":\#(rdFiles),"links":["https://real-debrid.com/d/X"]}"#),
            ],
            "POST /rest/1.0/torrents/selectFiles/T1": [HTTPResponse(204, "")],
            "POST /rest/1.0/unrestrict/link": [HTTPResponse(200, #"{"download":"https://dl.test/f.mkv","filename":"f.mkv","filesize":800}"#)],
        ])
        let link = try await RealDebrid(key: "k", http: http, pause: quick).link(hash: hash, fileIdx: 0, episode: EpisodeHint(season: 1, episode: 2))
        #expect(link == DebridLink(url: "https://dl.test/f.mkv", filename: "f.mkv", filesize: 800))
        #expect(http.sent.first { $0.url.contains("selectFiles") }?.bodyText == "files=2")
        #expect(http.sent.last?.bodyText == "link=https%3A%2F%2Freal-debrid.com%2Fd%2FX")
        #expect(http.sent.allSatisfy { $0.headers["Authorization"] == "Bearer k" && !$0.url.contains("=k") })
    }

    @Test func realDebridLooksAgainSoonWhatItHolds() async throws {
        let waits = Locked<[Int]>([])
        let http = Talk([
            "POST /rest/1.0/torrents/addMagnet": [HTTPResponse(201, #"{"id":"T1"}"#)],
            "GET /rest/1.0/torrents/info/T1": [
                HTTPResponse(200, #"{"status":"waiting_files_selection","files":\#(rdFiles),"links":[]}"#),
                HTTPResponse(200, #"{"status":"downloaded","files":\#(rdFiles),"links":["https://real-debrid.com/d/X"]}"#),
            ],
            "POST /rest/1.0/torrents/selectFiles/T1": [HTTPResponse(204, "")],
            "POST /rest/1.0/unrestrict/link": [HTTPResponse(200, #"{"download":"https://dl.test/f.mkv"}"#)],
        ])
        _ = try await RealDebrid(key: "k", http: http, pause: DebridPause { ms in waits.withLock { $0.append(ms) } }).link(hash: hash, fileIdx: 1, episode: nil)
        #expect(waits.withLock { $0 } == [120])
    }

    @Test func realDebridSlowsDownAndGivesUpAfterTheSameTime() async {
        let waits = Locked<[Int]>([])
        let http = Talk([
            "POST /rest/1.0/torrents/addMagnet": #"{"id":"T1"}"#,
            "GET /rest/1.0/torrents/info/T1": #"{"status":"compressing","files":[]}"#,
        ])
        let pause = DebridPause { ms in waits.withLock { $0.append(ms) } }
        #expect(await code { try await RealDebrid(key: "k", http: http, pause: pause).link(hash: hash, fileIdx: nil, episode: nil) } == "timeout")
        let all = waits.withLock { $0 }
        #expect(Array(all.prefix(5)) == [120, 240, 480, 600, 600])
        #expect(all.reduce(0, +) == 10_800 && all.count == 20)
        #expect(http.paths.last == "DELETE /rest/1.0/torrents/delete/T1")
    }

    @Test func realDebridTakesWhatIsNotHeldOffTheAccountAgain() async {
        let http = Talk([
            "POST /rest/1.0/torrents/addMagnet": #"{"id":"T1"}"#,
            "GET /rest/1.0/torrents/info/T1": #"{"status":"downloading","progress":3,"files":[]}"#,
        ])
        #expect(await code { try await RealDebrid(key: "k", http: http, pause: quick).link(hash: hash, fileIdx: nil, episode: nil) } == "not-cached")
        #expect(http.paths.last == "DELETE /rest/1.0/torrents/delete/T1")
    }

    @Test func realDebridSaysWhyItRefuses() async {
        for (status, body, want) in [(403, #"{"error":"permission_denied: premium only"}"#, "not-premium"), (401, #"{"error":"bad_token"}"#, "unauthorized"),
                                     (509, "", "traffic-limit"), (429, "", "rate-limited"), (503, "", "upstream-unavailable"), (404, #"{"error":"unknown_ressource"}"#, "unknown_ressource"), (500, "<html>", "http-500")] {
            let http = StubHTTP { _ in HTTPResponse(status, body) }
            #expect(await code { try await RealDebrid(key: "k", http: http, pause: quick).account() } == want)
        }
        #expect(await code { try await RealDebrid(key: "k", http: StubHTTP { _ in throw Unreachable() }, pause: quick).account() } == "network-error")
    }

    @Test func realDebridReadsAnAccount() async throws {
        let http = Talk(["GET /rest/1.0/user": #"{"username":"me","email":"a@b.c","premium":1000,"expiration":"2027-01-02T03:04:05.000Z"}"#])
        let a = try await RealDebrid(key: "k", http: http, pause: quick).account()
        #expect(a == DebridAccount(slug: .rd, username: "me", email: "a@b.c", premium: true, premiumUntil: 1_798_859_045))
    }

    // MARK: TorBox

    private func torrent(_ id: Int, _ state: String, ready: Bool, progress: Double = 0) -> String {
        #"{"id":\#(id),"hash":"\#(hash.uppercased())","name":"Film","download_state":"\#(state)","download_finished":\#(ready),"progress":\#(progress),"files":[{"id":4,"name":"Film/film.mkv","short_name":"film.mkv","size":5000}]}"#
    }

    @Test func torBoxUsesTheCopyInTheAccountAndDropsTheOthers() async throws {
        let http = Talk([
            "GET /v1/api/torrents/mylist": [
                HTTPResponse(200, "{\"success\":true,\"data\":[\(torrent(9, "downloading", ready: false)),\(torrent(7, "cached", ready: true))]}"),
                HTTPResponse(200, "{\"success\":true,\"data\":\(torrent(7, "cached", ready: true))}"),
            ],
            "GET /v1/api/torrents/requestdl": [HTTPResponse(200, #"{"success":true,"data":"https://dl.test/x"}"#)],
            "POST /v1/api/torrents/controltorrent": [HTTPResponse(200, #"{"success":true}"#)],
        ])
        let link = try await TorBox(key: "k&", http: http, pause: quick).link(hash: hash, fileIdx: nil, episode: nil)
        #expect(link == DebridLink(url: "https://dl.test/x", filename: "Film/film.mkv", filesize: 5000))
        #expect(!http.paths.contains("POST /v1/api/torrents/createtorrent"))
        #expect(http.sent.first { $0.url.contains("requestdl") }?.url.hasSuffix("requestdl?token=k%26&torrent_id=7&file_id=4&zip_link=false") == true)
        for _ in 0..<50 where !http.paths.contains("POST /v1/api/torrents/controltorrent") { try await Task.sleep(for: .milliseconds(10)) }
        #expect(http.sent.first { $0.url.contains("controltorrent") }?.bodyText == #"{"torrent_id":9,"operation":"delete"}"#)
    }

    @Test func torBoxQueuesOnlyWhatItDoesNotHave() async throws {
        let empty = Talk(["GET /v1/api/torrents/mylist": #"{"success":true,"data":[]}"#, "POST /v1/api/torrents/createtorrent": #"{"success":true,"data":{"queued_id":3}}"#])
        try await TorBox(key: "k", http: empty, pause: quick).queue(hash: hash)
        #expect(empty.sent.last?.bodyText == "magnet=magnet%3A%3Fxt%3Durn%3Abtih%3A\(hash)&allow_zip=false&as_queued=true")
        let has = Talk(["GET /v1/api/torrents/mylist": "{\"success\":true,\"data\":[\(torrent(9, "downloading", ready: false))]}"])
        try await TorBox(key: "k", http: has, pause: quick).queue(hash: hash)
        #expect(has.paths == ["GET /v1/api/torrents/mylist"])
    }

    @Test func torBoxReadsBothShapesOfItsCacheAnswer() async {
        let other = String(repeating: "cd", count: 20)
        for data in ["{\"\(hash)\":{\"name\":\"x\"},\"\(other)\":false}", "[{\"hash\":\"\(hash.uppercased())\"},{\"hash\":\"ffff\"}]"] {
            let http = Talk(["GET /v1/api/torrents/checkcached": "{\"success\":true,\"data\":\(data)}"])
            #expect(await TorBox(key: "k", http: http, pause: quick).cached([hash, other]) == [hash])
        }
    }

    // MARK: AllDebrid, Premiumize, Debrid-Link

    @Test func allDebridNeverTakesAnotherTorrentsLink() async throws {
        let http = Talk([
            "POST /v4/magnet/upload": #"{"status":"success","data":{"magnets":[{"id":5}]}}"#,
            "POST /v4.1/magnet/status": #"{"status":"success","data":{"magnets":[{"id":4,"statusCode":4,"files":[{"n":"b.mkv","s":9,"l":"https://ad/bad"}]},{"id":5,"statusCode":4,"files":[{"n":"g.mkv","s":9,"l":"https://ad/good"}]}]}}"#,
            "GET /v4/link/unlock": #"{"status":"success","data":{"link":"https://dl.test/g","filename":"g.mkv","filesize":9}}"#,
        ])
        let link = try await AllDebrid(key: "k", http: http, pause: quick).link(hash: hash, fileIdx: nil, episode: nil)
        #expect(link.url == "https://dl.test/g")
        #expect(http.sent.last?.url == "https://api.alldebrid.com/v4/link/unlock?link=https%3A%2F%2Fad%2Fgood&agent=Harbor")
        #expect(http.sent[1].bodyText == "id=5" && http.paths.count == 3)
        let bad = Talk(["GET /v4/user": #"{"status":"error","error":{"code":"AUTH_BAD_APIKEY"}}"#])
        #expect(await code { try await AllDebrid(key: "k", http: bad, pause: quick).account() } == "AUTH_BAD_APIKEY")
    }

    /// A season in folders, and its files asked for apart where the torrent itself came without them.
    @Test func allDebridFindsTheEpisodeInTheFolders() async throws {
        let http = Talk([
            "POST /v4/magnet/upload": #"{"status":"success","data":{"magnets":[{"id":5}]}}"#,
            "POST /v4.1/magnet/status": #"{"status":"success","data":{"magnets":{"id":5,"statusCode":4}}}"#,
            "POST /v4/magnet/files": #"{"status":"success","data":{"magnets":[{"id":"4","files":[{"n":"Show.S01E02.mkv","s":9,"l":"https://ad/bad"}]},{"id":"5","files":[{"n":"Show","e":[{"n":"Show.S01E01.mkv","s":7,"l":"https://ad/1"},{"n":"More","e":[{"n":"Show.S01E02.mkv","s":8,"l":"https://ad/2"}]}]},{"n":"a.txt","s":1,"l":"https://ad/t"}]}]}}"#,
            "GET /v4/link/unlock": #"{"status":"success","data":{"link":"https://dl.test/2","filename":"2.mkv","filesize":8}}"#,
        ])
        let link = try await AllDebrid(key: "k", http: http, pause: quick).link(hash: hash, fileIdx: nil, episode: EpisodeHint(season: 1, episode: 2))
        #expect(link.url == "https://dl.test/2")
        #expect(http.sent.last?.url.contains("link=https%3A%2F%2Fad%2F2&") == true)
        #expect(http.sent.first { $0.url.contains("/magnet/files") }?.bodyText.removingPercentEncoding == "id[]=5")
        let gone = Talk([
            "POST /v4/magnet/upload": #"{"status":"success","data":{"magnets":[{"id":5}]}}"#, "POST /v4.1/magnet/status": #"{"status":"success","data":{"magnets":[{"id":5,"statusCode":4}]}}"#,
            "POST /v4/magnet/files": #"{"status":"success","data":{"magnets":[{"id":"5","error":{"code":"MAGNET_INVALID_ID","message":"x"}}]}}"#,
        ])
        #expect(await code { try await AllDebrid(key: "k", http: gone, pause: quick).link(hash: hash, fileIdx: nil, episode: nil) } == "MAGNET_INVALID_ID")
    }

    @Test func allDebridsLibraryKnowsTheFilesOfWhatIsReady() async throws {
        let http = Talk([
            "POST /v4.1/magnet/status": #"{"status":"success","data":{"magnets":[{"id":1,"filename":"Film","size":9,"hash":"ABCD","statusCode":4},{"id":2,"filename":"Coming","statusCode":1},{"id":3,"filename":"Show","size":15,"statusCode":4}]}}"#,
            "POST /v4/magnet/files": #"{"status":"success","data":{"magnets":[{"id":"3","files":[{"n":"Show","e":[{"n":"1.mkv","s":7,"l":"l1"},{"n":"2.mkv","s":8,"l":"l2"}]}]},{"id":"1","files":[{"n":"film.mkv","s":9,"l":"l0"}]}]}}"#,
        ])
        let list = try await AllDebrid(key: "library-key", http: http, pause: quick).library()
        #expect(list == [DebridEntry(slug: .ad, id: "1", hash: "abcd", name: "Film", size: 9, files: [.init(id: "l0", name: "film.mkv", size: 9)]),
                         DebridEntry(slug: .ad, id: "3", hash: "", name: "Show", size: 15, files: [.init(id: "l1", name: "1.mkv", size: 7), .init(id: "l2", name: "2.mkv", size: 8)])])
        #expect(http.sent.last?.bodyText.removingPercentEncoding == "id[]=1&id[]=3")
        // Nothing there is nothing to ask the files of.
        let none = Talk(["POST /v4.1/magnet/status": #"{"status":"success","data":{"magnets":[]}}"#])
        #expect(try await AllDebrid(key: "another-library-key", http: none, pause: quick).library().isEmpty && none.paths.count == 1)
    }

    @Test func premiumizePlaysItsOwnCopyWhenThatIsReady() async throws {
        let http = Talk(["POST /api/transfer/directdl": #"{"status":"success","content":[{"path":"F/a.txt","size":"99999","link":"https://dl.test/t"},{"path":"F/a.mkv","size":"700","link":"https://dl.test/a","stream_link":"https://dl.test/s","transcode_status":"finished"}]}"#])
        #expect(try await Premiumize(key: "k", http: http).link(hash: hash, fileIdx: nil, episode: nil) == DebridLink(url: "https://dl.test/s", filename: "a.mkv", filesize: 700))
        let none = Talk(["POST /api/transfer/directdl": #"{"status":"success","content":[]}"#])
        #expect(await code { try await Premiumize(key: "k", http: none).link(hash: hash, fileIdx: nil, episode: nil) } == "not-cached")
        let out = Talk(["GET /api/account/info": #"{"status":"error","message":"Not_logged_in"}"#])
        #expect(await code { try await Premiumize(key: "k", http: out).account() } == "unauthorized")
        let cache = Talk(["GET /api/cache/check": #"{"status":"success","response":[false,true]}"#])
        #expect(await Premiumize(key: "k", http: cache).cached(["AA", "BB"]) == ["bb"])
    }

    @Test func debridLinkWaitsForItsBoxAndLeavesNothingBehind() async throws {
        let ready = #"{"success":true,"value":[{"id":"b1","status":6,"files":[{"id":"1","name":"a.mkv","size":70,"downloadUrl":"https://dl.test/a"}]}]}"#
        let http = Talk([
            "POST /api/v2/seedbox/add": [HTTPResponse(200, #"{"success":true,"value":{"id":"b1"}}"#)],
            "GET /api/v2/seedbox/list": [HTTPResponse(200, #"{"success":true,"value":[]}"#), HTTPResponse(200, ready)],
        ])
        #expect(try await DebridLinkService(key: "k", http: http, pause: quick).link(hash: hash, fileIdx: nil, episode: nil).url == "https://dl.test/a")
        let slow = Talk(["POST /api/v2/seedbox/add": #"{"success":true,"value":{"id":"b1"}}"#, "GET /api/v2/seedbox/list": #"{"success":true,"value":[{"id":"b1","status":2,"downloadPercent":4}]}"#])
        #expect(await code { try await DebridLinkService(key: "k", http: slow, pause: quick).link(hash: hash, fileIdx: nil, episode: nil) } == "not-cached")
        #expect(slow.paths.last == "DELETE /api/v2/seedbox/b1/remove")
    }

    // MARK: The library beside the addons' sources

    @Test func libraryStreamsAsTheReleasedAppFindsThem() throws {
        let url = try #require(Bundle.module.url(forResource: "debrid-library", withExtension: "json", subdirectory: "Fixtures"))
        let all = try JSON(parsing: Data(contentsOf: url))
        let entries = all["entries"]!.array!.map { e in
            DebridEntry(slug: .rd, id: e["id"]!.string!, hash: e["hash"]!.string!, name: e["name"]!.string!,
                        files: e["files"]?.array?.map { .init(id: $0["id"]!.string!, name: $0["name"]!.string!) })
        }
        for c in all["cases"]!.array! {
            let q = c["query"]!
            let found = DebridLibrary.streams(entries, for: .init(isMovie: q["type"] == "movie", title: q["title"]!.string!, year: q["year"]?.int, season: q["season"]?.int, episode: q["episode"]?.int))
            let want = c["streams"]!.array!.map { AddonStream(json: $0) }
            #expect(found == want, "\(q.serialized)")
        }
    }
}

// MARK: - The desk

private final class Fake: DebridService {
    let slug: DebridSlug, answer: @Sendable () throws -> DebridLink
    let asked = Mutex(0)
    init(_ slug: DebridSlug, _ answer: @escaping @Sendable () throws -> DebridLink) { self.slug = slug; self.answer = answer }
    func account() async throws -> DebridAccount { throw DebridFailure("x") }
    func cached(_ hashes: [String]) async -> Set<String> { [] }
    func library() async throws -> [DebridEntry] { throw DebridFailure("unauthorized") }
    func link(hash: String, fileIdx: Int?, episode: EpisodeHint?) async throws -> DebridLink { asked.withLock { $0 += 1 }; return try answer() }
}

struct DebridDeskTests {
    private func source(_ cached: [DebridSlug] = [], size: Double? = nil, hash h: String = hash) -> ParsedStream {
        var a = AddonStream(addonId: "t", addonName: "T")
        a.infoHash = h; a.title = "Film 2020 1080p"
        var p = StreamParser.parse(a)
        for c in cached { p.cached[c] = true; p.cacheVerified[c] = true }
        p.size = size
        return p
    }

    @Test func whoHoldsItIsAskedFirstThenTheOthers() async throws {
        let rd = Fake(.rd) { DebridLink(url: "rd") }, tb = Fake(.tb) { throw DebridFailure("still-downloading") }
        let desk = DebridDesk([rd, tb])
        #expect(try await desk.link(source(), episode: nil).by == .rd)
        #expect(tb.asked.withLock { $0 } == 0)
        #expect(try await desk.link(source([.tb]), episode: nil).by == .rd)
        #expect(tb.asked.withLock { $0 } == 1)
    }

    @Test func aFilmFarTooSmallIsTheServicesNotice() async {
        #expect(!DebridDesk.isPlausible(DebridLink(url: "x", filesize: 3e6), expected: nil))
        #expect(!DebridDesk.isPlausible(DebridLink(url: "x", filesize: 1e9), expected: 9e9))
        #expect(DebridDesk.isPlausible(DebridLink(url: "x", filesize: 3e6), expected: 4e6))
        #expect(DebridDesk.isPlausible(DebridLink(url: "x"), expected: 9e9))
        let desk = DebridDesk([Fake(.rd) { DebridLink(url: "x", filesize: 3e6) }])
        #expect(await code { try await desk.link(source(size: 9e9), episode: nil) } == "stub-or-error-video")
    }

    @Test func outagesAreToldFromSourcesThatAreNotThere() {
        #expect(DebridDesk.Refused(tried: [.init(slug: .rd, code: "timeout")]).isOutage)
        #expect(!DebridDesk.Refused(tried: [.init(slug: .rd, code: "timeout"), .init(slug: .tb, code: "not-cached")]).isOutage)
        #expect(!DebridDesk.Refused(tried: [.init(slug: .rd, code: "unauthorized")]).isOutage)
        #expect(DebridDesk.Refused(tried: []).isOutage)
    }

    @Test func aLinkAskedForAheadIsUsedAndRunsOut() async throws {
        let clock = TestClock(), rd = Fake(.rd) { DebridLink(url: "rd") }
        let desk = DebridDesk([rd], now: clock.read), s = source([.rd])
        await desk.prepare([source(), s], episode: nil)
        #expect(rd.asked.withLock { $0 } == 1)
        _ = try await desk.link(s, episode: nil)
        #expect(rd.asked.withLock { $0 } == 1)
        clock.advance(120_000)
        _ = try await desk.link(s, episode: nil)
        #expect(rd.asked.withLock { $0 } == 2)
    }

    @Test func notMoreThanSixAMinuteAreAskedForAhead() async {
        let clock = TestClock(), rd = Fake(.rd) { DebridLink(url: "rd") }
        let desk = DebridDesk([rd], now: clock.read)
        for i in 0..<9 { await desk.prepare([source([.rd], hash: String(repeating: "\(i)", count: 40))], episode: nil) }
        #expect(rd.asked.withLock { $0 } == 6)
        clock.advance(60_001)
        await desk.prepare([source([.rd])], episode: nil)
        #expect(rd.asked.withLock { $0 } == 7)
    }

    @Test func servicesAreThoseWithAKey() {
        let desk = DebridDesk(keys: [.tb: "k", .rd: " ", .dl: "d"], http: StubHTTP { _ in throw Unreachable() })
        #expect(desk.slugs == [.tb, .dl])
        #expect(desk.fetcher?.slug == .tb)
        #expect(DebridDesk().fetcher == nil)
    }
}
