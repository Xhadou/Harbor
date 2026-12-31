import CZlib
import Foundation
import Testing
@testable import HarborKit

private let now = LiveGoldenTests.now

private func gzipped(_ d: Data) -> Data {
    var z = z_stream()
    deflateInit2_(&z, 6, Z_DEFLATED, 15 + 16, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
    defer { deflateEnd(&z) }
    var input = [UInt8](d), out = [UInt8](repeating: 0, count: Int(deflateBound(&z, UInt(d.count))))
    let n = input.withUnsafeMutableBufferPointer { i in
        out.withUnsafeMutableBufferPointer { o in
            z.next_in = i.baseAddress; z.avail_in = UInt32(i.count); z.next_out = o.baseAddress; z.avail_out = UInt32(o.count)
            deflate(&z, Z_FINISH)
            return o.count - Int(z.avail_out)
        }
    }
    return Data(out[..<n])
}

private func stamp(_ ms: Int) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyyMMddHHmmss"
    return f.string(from: Date(timeIntervalSince1970: Double(ms) / 1000)) + " +0000"
}

/// A folder of a test's own.
private final class Folder: Sendable {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("harbor-live-\(UUID().uuidString)")
    deinit { try? FileManager.default.removeItem(at: url) }
    func library(_ net: LiveTransport, secrets: Store = MemoryStore(), now: @escaping @Sendable () -> Int = { LiveGoldenTests.now }) -> LiveLibrary {
        LiveLibrary(transport: net, files: SealedFiles(folder: url.appendingPathComponent("sealed"), secrets: secrets), guides: url.appendingPathComponent("guides"), now: now)
    }
}

struct GuideReadingTests {
    let text: String
    init() throws { text = try LiveGoldenTests.golden.get()["guide"]!["text"]!.string! }

    private func all(_ g: GuideIndex) -> [String: [Programme]] { g.spans.reduce(into: [:]) { o, s in o[s.key] = g.slots(s.key).map(g.programme) } }

    @Test func readsTheSameInAnyPieces() throws {
        let whole = XMLTVReader.parse(text).index(now: now)
        for piece in [1, 7, 100, 4096] {
            for zipped in [false, true] {
                let r = XMLTVReader(), d = zipped ? gzipped(Data(text.utf8)) : Data(text.utf8)
                for i in stride(from: 0, to: d.count, by: piece) { try r.feed(d.subdata(in: i..<min(d.count, i + piece))) }
                r.finish()
                let g = r.guide.index(now: now)
                #expect(all(g) == all(whole))
                #expect(g.channels == whole.channels)
            }
        }
    }

    @Test func aDamagedOrUnfinishedGuideKeepsWhatCame() throws {
        // Cut in the middle of a programme.
        let cut = String(text.prefix(text.count * 2 / 3))
        let g = XMLTVReader.parse(cut).index(now: now)
        #expect(g.programmeCount > 0 && g.programmeCount < XMLTVReader.parse(text).count)
        let r = XMLTVReader()
        #expect(throws: LiveFailure.self) { try r.feed(Data([0x1F, 0x8B, 8, 0, 0, 0, 0, 0, 0, 3] + [UInt8](repeating: 0xFF, count: 200))) }
        // Never closed: skipped, and not held for ever.
        let open = XMLTVReader()
        try open.feed(Data("<programme start=\"20261222110000 +0000\" ".utf8))
        for _ in 0..<40 { try open.feed(Data(repeating: 0x20, count: 100_000)) }
        try open.feed(Data(text.utf8))
        open.finish()
        #expect(open.guide.count > 0)
    }

    @Test func keepsWithinItsLimits() {
        let few = XMLTVReader.parse(text, limits: .init(programmes: 3))
        #expect(few.count == 3)
        let titles = XMLTVReader.parse(text, limits: .init(text: 1)).index(now: now)
        #expect(all(titles).values.joined().allSatisfy { !$0.title.isEmpty })
        #expect(all(titles).values.joined().filter { $0.description != nil }.count <= 1)
        let today = XMLTVReader.parse(text, limits: .init(window: now...(now + 1))).index(now: now)
        #expect(all(today)["bbc1.uk"]?.map(\.title) == ["Film <Late>"])
        let long = "<programme start=\"20261222110000 +0000\" stop=\"20261222120000 +0000\" channel=\"x\"><title>\(String(repeating: "é", count: 9000))</title></programme>"
        let g = XMLTVReader.parse(long).index(now: now)
        #expect(all(g)["x"]![0].title == String(repeating: "é", count: 2000))
    }

    @Test func survivesDiskAndRefusesADamagedFile() throws {
        let folder = Folder()
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        let file = folder.url.appendingPathComponent("g"), g = XMLTVReader.parse(text).index(now: now)
        try g.write(to: file, signature: "s")
        try g.write(to: file, signature: "s")
        let back = try #require(GuideIndex.read(file, signature: "s"))
        #expect(all(back) == all(g))
        #expect(back.channels == g.channels && back.fetchedAt == now)
        #expect(back.listed.map(\.id) == g.listed.map(\.id))
        #expect(GuideIndex.read(file, signature: "other") == nil)
        let d = try Data(contentsOf: file)
        for n in [0, 5, 20, d.count / 2, d.count - 1] {
            try d.prefix(n).write(to: file)
            #expect(GuideIndex.read(file, signature: "s") == nil)
        }
    }

    /// A provider's whole guide: 1,500 channels, a week, 250,000 programmes and some 60 MB.
    @Test func aLargeGuideIsQuickAndSmall() throws {
        let r = XMLTVReader(limits: .init(window: (now - LiveLibrary.guideBefore)...(now + LiveLibrary.guideAfter)))
        let description = String(repeating: "What happens in it. ", count: 6)
        let stamps = (0..<170).map { stamp(now - 72 * 3_600_000 + $0 * 3_600_000) }
        var bytes = 0, spent = 0.0
        for c in 0..<1500 {
            var s = "<channel id=\"c\(c)\"><display-name>Channel \(c)</display-name></channel>\n"
            for h in 0..<169 { s += "<programme start=\"\(stamps[h])\" stop=\"\(stamps[h + 1])\" channel=\"c\(c)\"><title lang=\"en\">Show \(h) &amp; more</title><desc lang=\"en\">\(description)</desc></programme>\n" }
            let d = Data(s.utf8)
            bytes += d.count
            let t = ContinuousClock.now
            try r.feed(d)
            spent += (ContinuousClock.now - t) / .seconds(1)
        }
        let t = ContinuousClock.now
        r.finish()
        let g = r.guide.index(now: now)
        spent += (ContinuousClock.now - t) / .seconds(1)
        print("guide: \(bytes >> 20) MB, \(g.programmeCount) programmes kept in \((g.records.count + g.text.count) >> 20) MB, \(spent) s")
        #expect(g.programmeCount == 1500 * 88)
        #expect(g.records.count + g.text.count < 32 << 20)
        #if !DEBUG
        #expect(spent < 15) // about 2 s on a Mac with nothing else to do
        #endif
    }
}

struct LiveLibraryTests {
    static let list = "#EXTM3U url-tvg=\"/epg.xml\"\n#EXTINF:-1 tvg-id=\"a\" group-title=\"News\",One\nhttp://host/user/secret-pass/1.ts\n#EXTINF:-1,##### X #####\nhttp://host/x\n#EXTINF:-1 group-title=\"Kids\",Two\nhttp://host/user/secret-pass/2.ts\n"

    static func entry(_ url: String = "http://host/list.m3u", id: String = "pl-1") -> PlaylistSource {
        var f = PlaylistForm()
        f.name = "Mine"; f.url = url
        return f.entry(id: id)
    }

    @Test func fetchesKeepsAndSeals() async throws {
        let folder = Folder(), secrets = MemoryStore(), s = Self.entry()
        let net = FakeLive { _ in Data(Self.list.utf8) }
        let (p, found) = try await folder.library(net, secrets: secrets).fetch(s, container: .ts)
        #expect(p.channels.map(\.name) == ["One", "Two"])
        #expect(p.groups == ["Kids", "News"])
        #expect(found.epgUrl == "http://host/epg.xml" && found.headerChecked)
        // The next run reads it back without the network, under what was learnt.
        let next = folder.library(net, secrets: secrets)
        let kept = try #require(await next.kept(found))
        #expect(kept.channels == p.channels && kept.groups == p.groups && kept.fetchedAt == now)
        #expect(await next.isFresh(kept))
        #expect(net.asked.count == 1)
        // Another address, another key: nothing.
        #expect(await folder.library(net, secrets: secrets).kept(Self.entry("http://host/other.m3u")) == nil)
        #expect(await folder.library(net).kept(found) == nil)
        // No file says what is in it.
        for f in FileManager.default.enumerator(at: folder.url, includingPropertiesForKeys: nil)!.compactMap({ $0 as? URL }) where !f.hasDirectoryPath {
            let d = try Data(contentsOf: f)
            #expect(d.range(of: Data("secret-pass".utf8)) == nil && d.range(of: Data("host".utf8)) == nil)
        }
        await next.forget("pl-1")
        #expect(await folder.library(net, secrets: secrets).kept(found) == nil)
    }

    @Test func saysWhatWentWrong() async throws {
        func failure(_ s: PlaylistSource, _ answer: @escaping @Sendable (String) throws -> Data) async -> String? {
            let lib = Folder().library(FakeLive(answer))
            do {
                let _: (LivePlaylist, PlaylistSource) = try await lib.fetch(s, container: .ts)
                return nil
            } catch { return (error as? LiveFailure)?.message }
        }
        #expect(await failure(Self.entry()) { _ in Data() } == "Playlist server returned an empty body")
        #expect(await failure(Self.entry()) { _ in Data("<html> <b>No</b>\n</html>".utf8) } == "Server response was not an M3U playlist. Got: <html> <b>No</b> </html>")
        #expect(await failure(Self.entry()) { _ in Data("#EXTM3U\n".utf8) } == "Playlist parsed but contained no channels.")
        #expect(await failure(Self.entry("file:///etc/passwd")) { _ in Data(Self.list.utf8) } == "That does not look like a playlist URL. Use an http(s) M3U link or Xtream server.")
        #expect(await failure(Self.entry()) { _ in throw LiveFailure.http(404) } == "HTTP 404: playlist URL not found on this server. Check the URL for typos.")
        var f = PlaylistForm()
        f.kind = .xtream; f.server = "http://host"; f.username = "u"; f.password = "p"
        #expect(await failure(f.entry(id: "x")) { _ in Data("<!DOCTYPE html>".utf8) } == "Provider returned a webpage instead of data. The account may be expired, or this is not an Xtream server.")
        #expect(await failure(f.entry(id: "x")) { _ in Data(#"{"user_info":{"auth":1,"status":"Expired"}}"#.utf8) } == "This Xtream account is expired.")
        // More than is read of any playlist.
        let much = Data(repeating: 0x41, count: 1 << 20)
        struct Endless: LiveTransport {
            let d: Data
            func fetch(_ r: HTTPRequest, idle: TimeInterval, total: TimeInterval, receive: @escaping @Sendable (Data) throws -> Void) async throws { while true { try receive(d) } }
        }
        await #expect(throws: LiveFailure("Playlist response exceeds the 80 MB limit.")) { try await Folder().library(Endless(d: much)).fetch(Self.entry(), container: .ts) }
    }

    @Test func looksForThePlaylistBehindAnAddress() async throws {
        let net = FakeLive { url in Data((url == "http://host:9191/m3u" ? Self.list : "<html></html>").utf8) }
        let (p, _) = try await Folder().library(net).fetch(Self.entry("http://host:9191/"), container: .ts)
        #expect(p.channels.count == 2)
        #expect(net.asked == ["http://host:9191/", "http://host:9191/iptv/m3u", "http://host:9191/m3u"])
    }

    /// The form's own field: empty, the guide is the server's.
    @Test func anXtreamSignInCanHaveAGuideOfItsOwn() throws {
        var f = PlaylistForm()
        f.kind = .xtream; f.server = "http://host/"; f.username = "u"; f.password = "p w"
        let own = f.entry(id: "x")
        #expect(own.guideUrls == ["http://host/xmltv.php?username=u&password=p%20w"])
        #expect(PlaylistForm(own).epgUrl.isEmpty)
        f.epgUrl = "https://guide.test/epg.xml"
        let other = f.entry(id: "x")
        #expect(other.guideUrls == ["https://guide.test/epg.xml"] && PlaylistForm(other).epgUrl == "https://guide.test/epg.xml")
    }

    @Test func aLargePlaylistsFilmsComeInParts() async throws {
        let films = (0..<5000).map { #"{"stream_id":\#($0),"name":"Film \#($0), {x}","stream_type":"movie"}"# }.joined(separator: ",")
        let net = FakeLive { url in
            if url.contains("get_vod_streams") { return Data("[\(films)]".utf8) }
            if url.contains("get_series") && !url.contains("categories") { return Data(#"[{"series_id":1,"name":"One"}]"#.utf8) }
            return Data("[]".utf8)
        }
        var f = PlaylistForm()
        f.kind = .xtream; f.server = "http://host"; f.username = "u"; f.password = "p"
        let parts = Locked<[VodPart]>([])
        let all = try await Folder().library(net).films(f.entry(id: "x"), container: .ts, arriving: { p in parts.withLock { $0.append(p) } })
        #expect(all.films.count == 5000 && all.series.count == 1)
        let first = try #require(parts.withLock { $0 }.first)
        #expect(first.films && first.read == 2000 && first.total == 5000 && first.library.films.count == 2000 && first.library.films("film 12", first.names).count == 111)
        // The same as all at once.
        #expect(try await Folder().library(net).films(f.entry(id: "x"), container: .ts).films == all.films)
    }

    @Test func aFileStaysOnThisMac() async throws {
        let folder = Folder(), secrets = MemoryStore(), net = FakeLive { _ in throw LiveFailure("asked") }
        let s = PlaylistForm.file(id: "pl-f", name: "From a file"), lib = folder.library(net, secrets: secrets)
        await #expect(throws: LiveFailure.self) { _ = try await lib.adopt(s, text: Data("%PDF-1.4".utf8)) }
        #expect(try await lib.adopt(s, text: Data(Self.list.utf8)).channels.count == 2)
        #expect(await folder.library(net, secrets: secrets).kept(s)?.channels.count == 2)
        // Loaded anew from the kept text, never from an address.
        let (p, found) = try await folder.library(net, secrets: secrets).fetch(s, container: .ts)
        #expect(p.channels.count == 2 && found.isLocal && net.asked.isEmpty)
        // A guide named without an address to start from can't be one.
        #expect(found.epgUrl == nil)
    }

    @Test func guidesFallBackAndLast() async throws {
        let folder = Folder(), text = try LiveGoldenTests.golden.get()["guide"]!["text"]!.string!
        let net = FakeLive(piece: 500) { url in
            switch url {
            case "http://e/empty": Data("<tv></tv>".utf8)
            case "http://e/zip": gzipped(Data(text.utf8))
            default: throw LiveFailure.http(404)
            }
        }
        let clock = TestClock(now), lib = folder.library(net, now: clock.read)
        await #expect(throws: LiveFailure("EPG endpoint returned no programs")) { try await lib.fetchGuide("a", urls: ["http://e/no", "http://e/empty"]) }
        await #expect(throws: LiveFailure("No EPG URL available for this playlist")) { try await lib.fetchGuide("a", urls: []) }
        let urls = ["http://e/no", "http://e/empty", "http://e/zip"]
        let g = try await lib.fetchGuide("a", urls: urls)
        #expect(g.has("jaz") && g.programmeCount > 5)
        #expect(await lib.isFresh(g))
        clock.advance(2 * 3_600_000)
        let again = folder.library(net, now: clock.read)
        let kept = try #require(await again.keptGuide("a", urls: urls))
        #expect(await !again.isFresh(kept))
        #expect(await again.keptGuide("a", urls: ["http://e/zip"]) == nil)
        clock.advance(11 * 3_600_000)
        #expect(await folder.library(net, now: clock.read).keptGuide("a", urls: urls) == nil)
    }

    @Test func aGuideThatHasNotChangedIsNotSentAgain() async throws {
        let text = try LiveGoldenTests.golden.get()["guide"]!["text"]!.string!
        let folder = Folder(), net = StampedLive(Data(text.utf8)), clock = TestClock(now), urls = ["http://e/g?password=secret-pass"]
        let lib = folder.library(net, now: clock.read)
        let first = try await lib.fetchGuide("a", urls: urls)
        #expect(net.asked == [nil])
        clock.advance(2 * 3_600_000)
        // A new run, from the file.
        let next = folder.library(net, now: clock.read)
        let same = try await next.fetchGuide("a", urls: urls)
        #expect(net.asked == [nil, "\"v1\""])
        #expect(same.programmeCount == first.programmeCount && same.channels == first.channels)
        #expect(same.fetchedAt == clock.read() && same.source?.readAt == now)
        #expect(await next.isFresh(same))
        for f in try FileManager.default.contentsOfDirectory(at: folder.url.appendingPathComponent("guides"), includingPropertiesForKeys: nil) {
            #expect(try Data(contentsOf: f).range(of: Data("secret-pass".utf8)) == nil)
        }
        // Read too long ago, it covers too little of what is to come: the whole file again.
        clock.advance(11 * 3_600_000)
        let again = try await next.fetchGuide("a", urls: urls)
        #expect(net.asked == [nil, "\"v1\"", nil])
        #expect(again.source?.readAt == clock.read())
    }

    /// Films and series that come in pieces end up, at every step, as if sorted all at once.
    @Test func aLibraryBuiltInPiecesKeepsTheOrder() {
        let names = ["b", "A", "é", "e", "10", "2", "a", "Z", "ä", "z"]
        let channels = (0..<600).map { i in
            let film = i % 3 != 0
            return LiveChannel(id: "c\(i)", name: "\(names[i * 7 % names.count]) \(names[i / 10 % names.count])\(i % 50)" + (film ? " (\(1950 + i % 70))" : " S01E\(i % 20)"),
                               url: "http://h/\(film ? "movie" : "series")/\(i).mkv")
        }
        var made = VodLibrary.Building(playlistId: "p")
        var fed = 0
        for piece in [1, 0, 13, 200, 1, 385] {
            made.add(Array(channels[fed..<(fed + piece)]))
            fed += piece
            let step = made.library, whole = VodLibrary(Array(channels[..<fed]), playlistId: "p")
            #expect(step.films == whole.films && step.series == whole.series)
            #expect(step.films.map(\.title) == step.films.map(\.title).stableSorted(by: JS.localeBefore))
        }
        #expect(fed == channels.count)
    }

    /// The list the released app has trouble with: 20,000 channels.
    @Test func twentyThousandChannels() async throws {
        var text = "#EXTM3U\n"
        for i in 0..<20_000 {
            text += "#EXTINF:-1 tvg-id=\"ch\(i).uk\" tvg-name=\"Channel \(i)\" tvg-logo=\"https://img.example.com/logos/\(i).png\" group-title=\"\(["UK", "US", "FR", "DE"][i % 4]) | \(["Sports", "News", "Movies", "Kids", "Local"][i / 4 % 5]) \(i % 200)\",\(["UK", "US", "FR", "DE"][i % 4]): Channel \(i) HD\nhttp://host.example.com:8080/live/user/password/\(i).ts\n"
        }
        let bytes = Array(text.utf8)
        var times: [String] = []
        var total = 0.0
        func timed<T>(_ what: String, _ body: () throws -> T) rethrows -> T {
            let t = ContinuousClock.now
            defer { let s = (ContinuousClock.now - t) / .milliseconds(1); times.append("\(what) \(Int(s)) ms"); total += s }
            return try body()
        }
        let s = Self.entry()
        let channels = timed("parse") { M3U.parse(bytes, baseId: s.id) }
        let p = timed("shape") { LivePlaylist(s, channels: channels, now: now) }
        let packed = timed("pack") { ChannelPack.write(p, signature: "s") }
        let back = try #require(timed("unpack") { ChannelPack.read(packed, signature: "s") })
        #expect(back.channels == p.channels)
        let base = timed("base") { Lineup.Base(p, relevance: GroupRelevance(region: "GB", languages: ["English"])) }
        let line = timed("lineup") { Lineup(base, pins: ["pl-1::ch7.uk::7"], plays: [:], prefs: GroupPrefs()) }
        let home = timed("home") { LiveHome(p.channels) }
        #expect(line.channels.count == 20_000 && home.channels.count == 20_000)
        let hits = timed("search") { line.find(group: nil, query: "channel 1999") }
        #expect(hits.count == 11)
        timed("networks") { _ = TopNetworks.resolve(TopNetworks.inRegion(p.channels, "US"), TopNetworks.rows(region: "US").flatMap(\.networks)) }
        print("20,000 channels, \(bytes.count >> 20) MB: \(times.joined(separator: ", "))")
        #if !DEBUG
        #expect(total < 1500)
        #endif
    }
}

/// A server that names its copy, and keeps which name it was asked about.
private final class StampedLive: LiveTransport {
    private let asked_ = Locked<[String?]>([])
    private let file: Data
    init(_ file: Data) { self.file = file }
    var asked: [String?] { asked_.withLock { $0 } }

    func fetch(_ request: HTTPRequest, idle: TimeInterval, total: TimeInterval, receive: @escaping @Sendable (Data) throws -> Void) async throws { try receive(file) }

    func stamped(_ request: HTTPRequest, idle: TimeInterval, total: TimeInterval, receive: @escaping @Sendable (Data) throws -> Void) async throws -> LiveStamp {
        let known = request.headers["If-None-Match"]
        asked_.withLock { $0.append(known) }
        if known == "\"v1\"" { return LiveStamp(etag: "\"v1\"", unchanged: true) }
        try receive(file)
        return LiveStamp(etag: "\"v1\"")
    }
}

struct LivePlaylistsTests {
    private func trackers(_ secrets: MemoryStore = MemoryStore()) -> Trackers {
        Trackers(store: MemoryStore(), secrets: secrets, version: "test", primary: { "main" }, changed: { _ in })
    }

    @Test func readsAndWritesTheReleasedAppsList() async throws {
        let t = trackers()
        let theirs = #"[{"id":"pl-1","name":"A","url":"http://h/a.m3u","kind":"m3u","fromTheFuture":{"x":1.50}},"not an entry",{"id":"pl-2","name":"B","url":"","epgUrl":"http://h/e.xml","kind":"epg"}]"#
        #expect(await !t.merge("main", incoming: [LivePlaylists.key: SigninEntry(t: 5, v: theirs)], incomingChoices: [:]))
        #expect(await t.playlists("main").map(\.id) == ["pl-1", "pl-2"])
        await t.editPlaylists("main") { l in
            var f = PlaylistForm(l[0])
            f.name = "New name"
            return [l[1], f.entry(id: "pl-1", replacing: l[0]), PlaylistForm.file(id: "pl-3", name: "Local")]
        }
        let entry = try #require(await t.entries("main")[LivePlaylists.key])
        #expect(entry.t > 5)
        #expect(try JSON(parsing: entry.v!) == JSON(parsing: #"[{"id":"pl-2","name":"B","url":"","epgUrl":"http://h/e.xml","kind":"epg"},{"id":"pl-1","name":"New name","url":"http://h/a.m3u","kind":"m3u","fromTheFuture":{"x":1.50}},"not an entry"]"#))
        // An older list doesn't come back; a newer one wins.
        _ = await t.merge("main", incoming: [LivePlaylists.key: SigninEntry(t: 6, v: "[]")], incomingChoices: [:])
        #expect(await t.playlists("main").count == 2)
        _ = await t.merge("main", incoming: [LivePlaylists.key: SigninEntry(t: entry.t + 1, v: "[]")], incomingChoices: [:])
        #expect(await t.playlists("main").isEmpty)
    }

    @Test func eachProfileItsOwnOrThePrimarys() async {
        let t = trackers()
        await t.editPlaylists("main") { _ in [LiveLibraryTests.entry()] }
        // One from before the choice existed uses the primary's, one made since starts empty.
        #expect(await t.playlists("old", createdAt: 1).count == 1)
        #expect(await t.borrowsPlaylists("old"))
        #expect(await t.playlists("new", createdAt: LivePlaylists.ownSinceMs + 1).isEmpty)
        #expect(await !t.borrowsPlaylists("new"))
        await t.editPlaylists("new") { _ in [LiveLibraryTests.entry("http://host/b.m3u", id: "pl-9")] }
        #expect(await t.playlists("main").map(\.id) == ["pl-1"])
        #expect(await t.playlists("new", createdAt: LivePlaylists.ownSinceMs + 1).map(\.id) == ["pl-9"])
    }
}

struct LiveShelfTests {
    @Test func keepsWhatTheReleasedAppKeeps() throws {
        let store = MemoryStore(), shelf = LiveShelf(store: store, profile: "p"), other = LiveShelf(store: store, profile: "q")
        let a = LiveChannel(id: "pl-1::a::0", tvgId: "a", name: "A", logo: "https://l/a.png", group: "News", url: "http://h/a"), b = LiveChannel(id: "pl-2::b::0", name: "B", url: "http://h/b")
        shelf.save(favorites: [KeptChannel(a), KeptChannel(b)])
        #expect(try JSON(parsing: store.string("harbor.iptv.favorites.v2.p")!)[0] == ["id": "pl-1::a::0", "name": "A", "logo": "https://l/a.png", "group": "News", "url": "http://h/a", "tvgId": "a", "sourceId": "pl-1"])
        #expect(shelf.favorites.map(\.channel) == [a, b])
        #expect(other.favorites.isEmpty)
        shelf.played(a, now: 10); shelf.played(b, now: 20); shelf.played(a, now: 15)
        #expect(try JSON(parsing: store.string("harbor.iptv.stats.v1.p")!)["pl-1::a::0"] == ["id": "pl-1::a::0", "name": "A", "logo": "https://l/a.png", "group": "News", "url": "http://h/a", "sourceId": "pl-1", "count": 2, "lastAt": 15])
        #expect(LiveShelf.recent(shelf.stats).map(\.name) == ["B", "A"])
        #expect(LiveShelf.top(shelf.stats).map(\.name) == ["A", "B"])
        shelf.save(pins: [a.id, b.id]); shelf.save(groups: GroupPrefs(pinned: ["News"]), "pl-1"); shelf.save(countries: ["GB"], "pl-1")
        shelf.override(a.id, with: "x"); shelf.override(b.id, with: "y"); shelf.override(b.id, with: nil)
        #expect(shelf.overrides == [a.id: "x"])
        shelf.forget(source: "pl-1")
        #expect(shelf.favorites.map(\.id) == [b.id] && shelf.pins == [b.id] && shelf.stats.count == 1 && shelf.overrides.isEmpty)
        #expect(shelf.groups("pl-1") == GroupPrefs() && shelf.countries("pl-1").isEmpty)
        other.save(pins: ["z"])
        LiveShelf.forget(profile: "p", in: store)
        #expect(store.keys.allSatisfy { $0.hasSuffix(".q") } && other.pins == ["z"])
    }

    @Test func aHomeMadePlaylistReachesOnlyTheNetwork() {
        for u in ["file:///etc/passwd", "/etc/passwd", "../x", "javascript:alert(1)", "concat:a|b", "lavfi://x", "edl://x", "av://lavfi:x", "memory://x", "fd://0", "http://a\nb", "ytdl://x", "smb://h/x", "archive://x", "bd://", ""] {
            #expect(!LiveAddress.isPlayable(u), "\(u)")
        }
        for u in ["http://h/x", "HTTPS://h/x", "rtmp://h/x", "udp://@239.0.0.1:1234", "rtsp://h/x"] { #expect(LiveAddress.isPlayable(u), "\(u)") }
        #expect(LiveChannel(id: "a", name: "a", logo: "file:///etc/passwd", url: "http://h").art == nil)
    }
}
