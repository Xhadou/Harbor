import CZlib
import Foundation
import Testing
@testable import HarborKit

/// The providers' network: answers by address, and what was asked.
final class SubtitleStub: SubtitleHTTP, @unchecked Sendable {
    private let lock = NSLock()
    private var log: [HTTPRequest] = []
    let answer: @Sendable (HTTPRequest) -> SubtitleAnswer?

    init(_ answer: @escaping @Sendable (HTTPRequest) -> SubtitleAnswer?) { self.answer = answer }

    var asked: [HTTPRequest] { lock.withLock { log } }
    func get(_ request: HTTPRequest, timeout: Double, limit: Int, local: Bool) async throws -> SubtitleAnswer {
        lock.withLock { log.append(request) }
        guard let a = answer(request) else { throw Unreachable() }
        return a
    }
}

extension JSON {
    func at(_ i: Int) -> JSON { array![i] }
    var strings: [String] { (array ?? []).compactMap(\.string) }
}

private func query(_ o: JSON.Object) -> SubtitleQuery {
    SubtitleQuery(type: o.string("type")!, imdb: o.string("imdbId"), title: o.string("title"), year: o.int("year"), season: o.int("season"), episode: o.int("episode"),
                  langs: o["langs"]?.strings ?? [], file: o.string("filename"))
}

/// The result as the released app writes it.
private func subtitle(_ o: JSON.Object) -> OnlineSubtitle {
    var s = OnlineSubtitle(id: o.string("id")!, url: o.string("url")!, lang: o.string("lang")!, source: .init(rawValue: o.string("source")!)!)
    s.langName = o.string("langName"); s.title = o.string("title"); s.displayTitle = o.string("displayTitle"); s.format = o.string("format")
    s.encoding = o.string("encoding"); s.fps = o.double("fps"); s.hearingImpaired = o.bool("hearingImpaired"); s.forced = o.bool("forced")
    s.foreignOnly = o.bool("foreignOnly"); s.machineTranslated = o.bool("machineTranslated"); s.fromTrusted = o.bool("fromTrusted"); s.release = o.string("release")
    s.downloads = o.double("downloads"); s.author = o.string("author"); s.uploadedAt = o.string("uploadedAt"); s.productionType = o.string("productionType")
    s.releaseType = o.string("releaseType"); s.archive = o.bool("archive"); s.rawFilename = o.string("rawFilename"); s.fileSize = o.double("fileSize")
    s.checksum = o.string("checksum"); s.season = o.double("season"); s.episode = o.double("episode"); s.langConfirmed = o.bool("langConfirmed")
    s.episodeConfirmed = o.bool("episodeConfirmed"); s.idConfirmed = o.bool("idConfirmed"); s.exactFile = o.string("hash") == "moviehash" ? true : nil
    s.needsKey = o["downloadAuth"] == nil ? nil : true
    if let r = o.object("rating") { s.rating = .init(score: r.double("score"), good: r.double("good"), bad: r.double("bad"), total: r.double("total")) }
    if let m = o.object("providerMatch") {
        s.match = .init(score: m.double("score"), sure: m.string("confidence").flatMap { .init(rawValue: $0) }, by: m["matchedBy"]?.strings, reasons: m["reasons"]?.strings, degraded: m.bool("degraded"))
    }
    return s
}

struct SubtitleSourcesTests {
    let recorded: JSON.Object
    init() throws { recorded = try #require(try fixture("subtitles-sources").object) }

    @Test func providersAskAndReadAsTheReleasedApp() async throws {
        let bodies = recorded.array("bodies")!.map { $0.data }
        for p in recorded.array("providers")!.compactMap(\.object) {
            let q = query(p.object("query")!)
            for r in p.array("results")!.compactMap(\.object) {
                let id = r.string("id")!, asked = r.array("asked")!
                let answers = Dictionary(asked.map { ($0.at(0).string!, bodies[$0.at(1).looseInt!]) }) { a, _ in a }
                let stub = SubtitleStub { req in
                    var u = req.url
                    if let i = u.range(of: "&api_key=") { u = String(u[..<i.lowerBound]) }
                    return answers[u].map { SubtitleAnswer(body: $0) }
                }
                let keys = SubtitleKeys(subdl: "KEY", subsource: " KEY ")
                let all = SubtitleProviders(http: stub, keys: keys, memory: .init())
                let got: [OnlineSubtitle]?
                switch id {
                case "wyzie": got = await all.wyzie(q)
                case "podnapisi": got = await all.podnapisi(q)
                case "gestdown": got = await all.gestdown(q)
                case "subdl": got = await all.subdl(q)
                case "subsource": got = await all.subsource(q)
                default:
                    var prefs = SubtitleSourcePrefs(settings: nil)
                    prefs.addons = false
                    var last: [OnlineSubtitle] = []
                    for await some in OnlineSubtitles(prefs: prefs, memory: .init(), http: stub).run(q, addons: [], film: nil) { last = some }
                    let want = r.array("out")!.map { subtitle($0.object!) }
                    #expect(Set(last) == Set(want))
                    continue
                }
                #expect(Set(stub.asked.map { $0.url.replacingOccurrences(of: "&api_key=KEY", with: "") }) == Set(asked.map { $0.at(0).string! }), "\(p.string("name")!) \(id)")
                #expect(got == r.array("out")!.map { subtitle($0.object!) }, "\(p.string("name")!) \(id)")
                for a in stub.asked { #expect((a.headers["X-API-Key"] != nil) == (id == "subsource") && a.url.contains("KEY") == (id == "subdl")) }
            }
        }
    }

    @Test func listsInTheReleasedOrder() throws {
        for (i, o) in recorded.array("orders")!.compactMap(\.object).enumerated() {
            let film = o["film"]?.string
            let list = SubtitleOrder.list(o.array("list")!.map { subtitle($0.object!) }, langs: o["langs"]!.strings, film: film != nil || i < 4 ? ReleaseTags(film) : nil)
            #expect(list.map { [$0.source.rawValue, $0.id] } == o.array("out")!.map(\.strings), "case \(i)")
        }
    }

    @Test func whatThePlayerStartsWithByItself() throws {
        let c = try #require(try fixture("subtitles-choice").object)
        for (i, o) in c.array("choices")!.compactMap(\.object).enumerated() {
            let got = SubtitleChoice.automatic(o.array("list")!.map { subtitle($0.object!) }, langs: o["langs"]!.strings, film: ReleaseTags(o.string("film"), season: o.int("season"), episode: o.int("episode")),
                                                 season: o.int("season"), episode: o.int("episode"))
            #expect(got.map(\.id) == o["out"]!.strings, "case \(i)")
        }
        for o in c.array("offers")! { #expect(SubLang.offered(o.at(0).string) ?? "" == o.at(1).string, "\(o.at(0).string ?? "")") }
    }

    @Test func wordsAddressesAndLabels() throws {
        let w = try #require(try fixture("subtitles-words").object)
        for r in w.array("normalize")! {
            let l = r.at(0).string!
            #expect(SubLang.normalize(l) == r.at(1).string!, "\(l)")
            #expect(SubLang.name(l) == r.at(2).string!, "\(l)")
            #expect(SubLang.isKnown(l) == r.at(3).bool!, "\(l)")
            #expect(SubLang.isPlausible(l) == r.at(4).bool!, "\(l)")
            #expect(SubLang.isOffer(l) == r.at(5).bool!, "\(l)")
        }
        for r in w.array("offers")! { #expect(SubLang.isPlausible(r.at(0).string!) == r.at(1).bool! && SubLang.isOffer(r.at(0).string!) == r.at(2).bool!, "\(r.at(0))") }
        for r in w.array("score")! { #expect(SubLang.score(r.at(0).string!, r.at(1).strings) == r.at(2).looseInt!, "\(r)") }
        for r in w.array("addresses")! { #expect(SubtitleAddress.isSafe(r.at(0).string!) == r.at(1).bool!, "\(r.at(0))") }
        for r in w.array("local")! { #expect(SubtitleAddress.isLocalAddon(r.at(0).string!, addon: r.at(1).string!) == r.at(2).bool!, "\(r)") }
        for r in w.array("upstream")! { #expect(OnlineSubtitles.upstream([r.at(0).string!]) == r.at(1).string, "\(r)") }
        for r in w.array("fps")! { #expect(OnlineSubtitles.fps(r.at(0).isNull ? nil : r.at(0), r.at(1).string) == r.at(2).looseDouble, "\(r)") }
        for r in w.array("classify")! {
            var s = OnlineSubtitle(id: "", url: "", lang: "", source: .addon)
            s.classify(r.at(0).object!, r.at(1).strings)
            let o = r.at(2).object!
            #expect(s.hearingImpaired == o["hearingImpaired"]?.bool && s.forced == o["forced"]?.bool && s.foreignOnly == o["foreignOnly"]?.bool && s.machineTranslated == o["machineTranslated"]?.bool, "\(r)")
        }
    }

    @Test func filesReadAndWriteTheSame() throws {
        let w = try #require(try fixture("subtitles-words").object)
        for r in w.array("files")! {
            let cues = SubtitleFile.cues(r.at(0).string!)
            #expect(cues == r.at(1).array!.map { SubCue(start: $0.object!.double("start")!, end: $0.object!.double("end")!, text: $0.object!.string("text")!) })
            #expect(SubtitleFile.srt(cues) == r.at(2).string! && SubtitleFile.vtt(cues) == r.at(3).string!)
        }
        for r in w.array("encoding")! {
            let t = SubtitleText(Data(base64Encoded: r.at(0).string!)!, declared: r.at(1).string, lang: r.at(2).string)
            #expect(t.text == r.at(3).string! && t.encoding == r.at(4).string! && t.healthy == r.at(6).bool!, "\(r.at(4)) \(t.encoding)")
            #expect(abs(t.score - r.at(5).looseDouble!) < 1e-9, "\(r.at(4))")
        }
        for r in w.array("prepare")! {
            let got = Result { () throws(SubtitleProblem) in try SubtitleDownload.read(Data(r.at(1).string!.utf8), url: r.at(0).string!, SubtitleHints(duration: r.at(2).looseDouble)) }
            let o = r.at(3).object!
            switch got {
            case .success(let s): #expect(s.format.rawValue == o.string("format") && s.cues.count == o.int("cues"), "\(r.at(0))")
            case .failure(let e):
                let names: [String: SubtitleProblem] = ["decode-unhealthy": .unreadable, "invalid-cues": .noLines, "unsupported-format": .noSubtitle]
                #expect(names[o.string("error") ?? ""] == e, "\(r.at(0)) \(e)")
            }
        }
    }

    // MARK: What only this port can be asked

    @Test func aKeyGoesToItsOwnProviderOnly() {
        let keys = SubtitleKeys(subdl: "a b", subsource: "s")
        #expect(keys.signed("https://api.subdl.com/x?q=1", headers: [:]).url == "https://api.subdl.com/x?q=1&api_key=a%20b")
        #expect(keys.signed("https://dl.subdl.com/x", headers: [:]).url == "https://dl.subdl.com/x")
        for u in ["http://api.subsource.net/x", "https://api.subsource.net:8443/x", "https://api.subsource.net.evil.example/x", "https://u@api.subsource.net/x", "https://subsource.net/x"] {
            #expect(keys.signed(u, headers: [:]).headers["X-API-Key"] == nil, "\(u)")
        }
        #expect(keys.signed("https://API.subsource.net:443/x", headers: [:]).headers["X-API-Key"] == "s")
    }

    @Test func onlyWhatIsSwitchedOnIsAsked() async {
        let stub = SubtitleStub { _ in SubtitleAnswer(body: Data("{}".utf8)) }
        let q = SubtitleQuery(type: "series", imdb: "tt1", id: "tt1:1:2", title: "Show", season: 1, episode: 2, langs: ["en"])
        func hosts(_ settings: JSON.Object?, _ keys: SubtitleKeys = .init(), everywhere: Bool = false) async -> Set<String> {
            let stub = SubtitleStub { _ in SubtitleAnswer(body: Data("{}".utf8)) }
            for await _ in OnlineSubtitles(prefs: .init(settings: settings, keys: keys), memory: .init(), http: stub).run(q, addons: [], film: nil, everywhere: everywhere) {}
            return Set(stub.asked.compactMap { URL(string: $0.url)?.host })
        }
        func on(_ k: String...) -> JSON.Object { ["subProvidersEnabled": .object(JSON.Object(k.map { ($0, .bool(true)) }))] }
        #expect(await hosts(nil) == ["opensubtitles-v3.strem.io"])
        #expect(await hosts(["subProvidersEnabled": .object(["opensubtitles": .bool(false)])]) == [])
        // Switched on without a key, it stays quiet.
        #expect(await hosts(on("subdl")) == ["opensubtitles-v3.strem.io"])
        #expect(await hosts(on("wyzie", "subdl"), .init(subdl: "k")) == ["opensubtitles-v3.strem.io", "sub.wyzie.io", "api.subdl.com", "www.podnapisi.net", "api.gestdown.info"])
        #expect(await hosts(nil, .init(subdl: "k"), everywhere: true) == ["opensubtitles-v3.strem.io", "www.podnapisi.net", "api.gestdown.info"])
        _ = stub
    }

    @Test func whileOpenSubtitlesDoesntAnswerOthersStandIn() async {
        func asked(_ status: Int, hash: String? = nil) async -> [String] {
            let stub = SubtitleStub { r in r.url.contains("strem.io") ? SubtitleAnswer(status: status, body: Data(#"{"subtitles":[]}"#.utf8)) : SubtitleAnswer(body: Data("{}".utf8)) }
            let q = SubtitleQuery(type: "series", imdb: "tt1", id: "tt1:1:2", title: "Show", season: 1, episode: 2, langs: ["en"], hash: hash)
            for await _ in OnlineSubtitles(prefs: .init(settings: nil), memory: .init(), http: stub).run(q, addons: [], film: nil) {}
            return stub.asked.compactMap { URL(string: $0.url)?.host }
        }
        #expect(Set(await asked(503)) == ["opensubtitles-v3.strem.io", "www.podnapisi.net", "api.gestdown.info"])
        // Nothing found is an answer.
        #expect(await asked(200) == ["opensubtitles-v3.strem.io"])
        // One that is asked anyway isn't asked once more.
        func podnapisi(_ status: Int) async -> Int { await asked(status, hash: "abc").count { $0 == "www.podnapisi.net" } }
        let down = await podnapisi(503), up = await podnapisi(200)
        #expect(down == up)
    }

    @Test func aProviderThatAsksForRestGetsIt() async {
        let memory = SubtitleProviderMemory()
        let stub = SubtitleStub { r in
            r.url.contains("subdl.com") ? SubtitleAnswer(status: 429, headers: ["Retry-After": "120"], body: Data()) : SubtitleAnswer(body: Data("{}".utf8))
        }
        let prefs = SubtitleSourcePrefs(settings: ["subProvidersEnabled": .object(["subdl": .bool(true)])], keys: .init(subdl: "k"))
        let q = SubtitleQuery(type: "movie", imdb: "tt1", title: "F", langs: ["en"])
        for _ in 0..<2 { for await _ in OnlineSubtitles(prefs: prefs, memory: memory, http: stub).run(q, addons: [], film: nil) {} }
        #expect(stub.asked.count { $0.url.contains("subdl.com") } == 1)
        // What answered is kept, so the second look asked Podnapisi nothing either.
        #expect(stub.asked.count { $0.url.contains("podnapisi") } == 1)
        #expect(SubtitleAnswer(status: 429, headers: ["RateLimit-Reset": "7"], body: Data()).pause() == 7)
        #expect(SubtitleAnswer(status: 429, headers: ["x-ratelimit-reset": "1000000060"], body: Data()).pause(now: Date(timeIntervalSince1970: 1_000_000_000)) == 60)
        #expect(SubtitleAnswer(status: 429, body: Data()).pause() == 30)
    }

    @Test func addonsAreAskedWithTheFilmAndThenWithout() async {
        let own = "http://127.0.0.1:7000"
        let addon = Addon(base: own, name: "My Subs", resources: [.init(name: "subtitles", types: ["movie"], prefixes: nil)])
        let other = Addon(base: "https://a.example/cfg", name: "Sub DL proxy", resources: [.init(name: "subtitles", types: nil, prefixes: ["tt"])])
        let none = Addon(base: "https://b.example", name: "Streams", resources: [.init(name: "stream", types: nil, prefixes: nil)])
        let stub = SubtitleStub { r in
            if r.url.contains("videoHash") { return SubtitleAnswer(body: Data("{\"subtitles\":[]}".utf8)) }
            return SubtitleAnswer(body: Data(#"{"subtitles":[{"id":"1","url":"http://localhost:7000/1.srt","lang":"eng"},{"id":"2","url":"http://192.168.0.9/2.srt","lang":"eng"},{"id":"3","url":"https://s.example/3.srt","lang":"error: no"},{"id":"4","url":"https://s.example/4.srt","lang":"Make Hindi"}]}"#.utf8))
        }
        var prefs = SubtitleSourcePrefs(settings: nil)
        prefs.openSubtitles = false
        let q = SubtitleQuery(type: "movie", imdb: "tt1", id: "tt1", langs: ["en"], hash: "abc", size: 5, file: "A b.mkv")
        var last: [OnlineSubtitle] = []
        for await some in OnlineSubtitles(prefs: prefs, memory: .init(), http: stub).run(q, addons: [addon, other, none], film: nil) { last = some }
        let asked = Set(stub.asked.map(\.url).filter { !$0.contains("podnapisi") })
        #expect(asked == [own + "/subtitles/movie/tt1/videoHash=abc&videoSize=5&filename=A%20b.mkv.json", own + "/subtitles/movie/tt1.json",
                          "https://a.example/cfg/subtitles/movie/tt1/videoHash=abc&videoSize=5&filename=A%20b.mkv.json", "https://a.example/cfg/subtitles/movie/tt1.json"])
        // The add-on at home may point at itself, a stranger may not point into the home.
        #expect(last.filter { $0.url.contains("localhost") }.map(\.from) == ["My Subs"])
        #expect(!last.contains { $0.url.contains("192.168") || $0.url.contains("/3.srt") })
        #expect(last.first { $0.title == "Sub DL proxy" }.map(\.from) == "Sub DL proxy")
    }

    @Test func animeEpisodesUseImdbsNumbers() {
        let q = SubtitleQuery(type: "series", imdb: "tt5", id: "kitsu:1:14", ids: ["kitsu:1:14", "tt5:2:3"], season: 1, episode: 14)
        #expect(q.byImdb.season == 2 && q.byImdb.episode == 3)
        var two = q
        two.ids.append("tt5:4:4")
        #expect(two.byImdb == two)
    }

    // MARK: Archives

    @Test func theEpisodesOwnFileComesOutOfASeasonsArchive() throws {
        func srt(_ word: String) -> Data { Data("1\n00:00:01,000 --> 00:00:02,000\n\(word)\n\n2\n00:00:03,000 --> 00:00:04,000\nmore\n".utf8) }
        let pack = zip([("Show.S01E01.srt", srt("one")), ("Show.S01E02.srt", srt("two")), ("Show.S01E02.txt", Data("x".utf8)), ("poster.jpg", Data([1, 2]))])
        let r = try SubtitleDownload.read(pack, url: "x.zip", SubtitleHints(lang: "en", season: 1, episode: 2))
        #expect(r.cues[0].text == "two" && r.fromArchive && r.name == "Show.S01E02.srt")
        #expect(throws: SubtitleProblem.noLines) { try SubtitleDownload.read(pack, url: "x.zip", SubtitleHints(season: 1, episode: 9)) }
        #expect(try SubtitleDownload.read(zip([("a/en.srt", srt("e")), ("a/German.srt", srt("d"))]), url: "x", SubtitleHints(lang: "de")).cues[0].text == "d")
    }

    @Test func unsafeArchivesAreRefused() {
        let ok = Data("1\n00:00:01,000 --> 00:00:02,000\na\n\n2\n00:00:03,000 --> 00:00:04,000\nb\n".utf8)
        func problem(_ d: Data) -> SubtitleProblem? { do throws(SubtitleProblem) { _ = try SubtitleDownload.read(d, url: "x", .init()); return nil } catch { return error } }
        #expect(problem(zip([("../a.srt", ok)])) == .badArchive)
        #expect(problem(zip([("/etc/a.srt", ok)])) == .badArchive)
        #expect(problem(zip([("C:\\a.srt", ok)])) == .badArchive)
        #expect(problem(zip([("b.zip", ok), ("a.srt", ok)])) == .badArchive)
        #expect(problem(zip([("a.srt", zip([("b.srt", ok)]))])) == .badArchive)
        #expect(problem(zip((0..<101).map { ("\($0).srt", ok) })) == .badArchive)
        #expect(problem(zip([("a.srt", Data(repeating: 0x20, count: 5 << 20))])) == .tooLarge)
        #expect(problem(zip([("a.nfo", ok)])) == .noSubtitle)
        #expect(problem(zip([("a.srt", ok)]).dropLast(30)) == .badArchive)
        #expect(problem(ok) == nil)
    }

    /// A zip as the providers send them, deflated.
    private func zip(_ files: [(String, Data)]) -> Data {
        func le(_ v: Int, _ n: Int) -> [UInt8] { (0..<n).map { UInt8(v >> (8 * $0) & 0xFF) } }
        var out: [UInt8] = [], central: [UInt8] = []
        for (name, data) in files {
            let packed = deflated([UInt8](data)), at = out.count, n = Array(name.utf8)
            let common = le(20, 2) + le(0, 2) + le(8, 2) + le(0, 8) + le(packed.count, 4) + le(data.count, 4) + le(n.count, 2) + le(0, 2)
            out += le(0x0403_4B50, 4) + common + n + packed
            central += le(0x0201_4B50, 4) + le(20, 2) + common + le(0, 2) + le(0, 2) + le(0, 2) + le(0, 4) + le(at, 4) + n
        }
        return Data(out + central + le(0x0605_4B50, 4) + le(0, 4) + le(files.count, 2) + le(files.count, 2) + le(central.count, 4) + le(out.count, 4) + le(0, 2))
    }

    private func deflated(_ d: [UInt8]) -> [UInt8] {
        var n = compressBound(UInt(d.count)), out = [UInt8](repeating: 0, count: Int(n))
        compress2(&out, &n, d, UInt(d.count), 6)
        // Without zlib's own head and tail it is the bare stream a zip holds.
        return Array(out[2..<(Int(n) - 4)])
    }
}
