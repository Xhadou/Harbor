import Foundation
import Testing
@testable import HarborKit

struct LogPrivacyTests {
    @Test func addressesKeepTheirHostOnly() {
        for input in [
            "Opening https://cdn.torbox.app/download/short-key/file.mkv?token=other-key", "https://api.torbox.app/v1/api/torrents/requestdl?token=short&file_id=1",
            "https://user:pass@host.example:8443/d/short/file.mkv#secret", "https://real-debrid.example/d/short/file.mkv", "https://host.example/%73ecret/file.mkv?api_key=short",
        ] {
            let out = LogPrivacy.scrub(input)
            #expect(out.contains("[REDACTED]"))
            for secret in ["short", "other-key", "user:pass", "%73ecret", "file.mkv"] { #expect(!out.contains(secret), "\(out)") }
        }
        #expect(LogPrivacy.scrub("https://user:pass@Host.example:8443/d/x") == "https://host.example:8443/[REDACTED]")
    }

    @Test func requestLinesAndPrivateHeadersGo() {
        let out = LogPrivacy.scrub("GET /download/short?token=key HTTP/1.1\r\nAuthorization: Bearer tiny\r\nCookie: session=small; other=secret\r\nX-Api-Key: key\r\nHTTP/1.1 403 Forbidden")
        #expect(out.contains("GET [REDACTED] HTTP/1.1"))
        #expect(out.contains("HTTP/1.1 403 Forbidden"))
        for secret in ["short", "tiny", "small", "secret", ": key"] { #expect(!out.contains(secret), "\(out)") }
    }

    @Test func authorizationWithoutAScheme() {
        for (input, secret) in [
            ("Authorization: Basic dXNlcjpwYXNz", "dXNlcjpwYXNz"), ("Authorization: Digest username=\"u\", response=\"digest-secret\"", "digest-secret"),
            ("Authorization:Bearer tight-secret", "tight-secret"), ("authorization=bare-secret", "bare-secret"), (#"{"authorization":"json-secret"}"#, "json-secret"),
            ("Proxy-Authorization: Basic proxy-secret", "proxy-secret"), ("Authorization: Bearer abc123DEF456ghi789JKL", "abc123DEF456ghi789JKL"),
            ("https://api.strem.io/getUser?authKey=af93kd0slQ92mfPzz1&x=1", "af93kd0slQ92mfPzz1"), (#"{"harbor.theme-session":"tok_LiVe_9182ABCXYZ"}"#, "tok_LiVe_9182ABCXYZ"),
            ("tmdb api_key=9c8b7a6d5e4f&rpdb apikey: ZZ11yy22XX", "9c8b7a6d5e4f"), ("tmdb api_key=9c8b7a6d5e4f&rpdb apikey: ZZ11yy22XX", "ZZ11yy22XX"),
            ("debrid host token A1b2C3d4E5f6G7h8I9j0K1l2M3n4O5p6Q7r8S9t0 in url", "A1b2C3d4E5f6G7h8I9j0K1l2M3n4O5p6Q7r8S9t0"),
        ] {
            let out = LogPrivacy.scrub(input)
            #expect(out.contains("[REDACTED]"), "\(input) -> \(out)")
            #expect(!out.contains(secret), "\(input) -> \(out)")
        }
    }

    @Test func whatHelpsStays() {
        for plain in ["[vo/gpu] Vulkan initialized; dropped frames: 3", "player started ok at position 42 seconds"] { #expect(LogPrivacy.scrub(plain) == plain) }
        let out = LogPrivacy.scrub("[ffmpeg] https://cdn.torbox.app/tiny/file: HTTP error 403")
        #expect(out.contains("cdn.torbox.app") && out.contains("HTTP error 403") && !out.contains("tiny"))
        #expect(LogPrivacy.scrub(out) == out)
        #expect(LogPrivacy.scrub("write to someone@example.com from /Users/someone/Movies at 81.2.3.4") == "write to <email> from /Users/<user>/Movies at <ip>")
    }
}

struct CrashReportTests {
    static let written = """
    version: 1.0.54
    platform: macOS 27.2.0 arm64
    image: Harbor
    signal: 5
    exception: NSInvalidArgumentException: no https://x.example/secret-part/a for someone@example.com
    0   Harbor                              0x0000000104a1c0f4 harbor_crash_write + 212
    1   libsystem_platform.dylib            0x000000019a3c2584 _sigtramp + 56
    2   libswiftCore.dylib                  0x00000001a83c2584 $ss17_assertionFailure__4file4line5flagss5NeverOs12StaticStringV_SSAHSus6UInt32VtF + 172
    3   Harbor                              0x0000000104b1c0f4 $s8HarborUI12SettingsViewV4bodyQrvg + 1204
    4   Harbor                              0x0000000104b1c0f8 0x104a00000 + 1163512

    """

    @Test func aCrashIsReadOnceAndSaysWhere() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "crash-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = CrashReport.file(in: folder)
        #expect(CrashReport.take(from: file) == nil)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.written.write(to: file, atomically: true, encoding: .utf8)
        let r = try #require(CrashReport.take(from: file))
        #expect(r.version == "1.0.54" && r.platform == "macOS 27.2.0 arm64")
        #expect(r.message == "Fatal error (SIGTRAP): NSInvalidArgumentException: no https://x.example/[REDACTED] for <email>")
        #expect(r.location == "Harbor $s8HarborUI12SettingsViewV4bodyQrvg + 1204")
        #expect(r.backtrace?.contains("$ss17_assertionFailure__4file4line5flagss5NeverOs12StaticStringV") == true)
        #expect(r.backtrace?.split(separator: "\n").count == 5)
        #expect(r.detail.hasPrefix("Version: 1.0.54\nPlatform: macOS 27.2.0 arm64\nMessage: Fatal error"))
        #expect(CrashReport.take(from: file) == nil)
    }

    @Test func aBrokenFileIsNoCrash() {
        #expect(CrashReport(written: "") == nil)
        #expect(CrashReport(written: "hello") == nil)
        // Nothing but names of a program's parts is kept of the calls.
        let odd = CrashReport(written: "version: 1\nplatform: macOS\n0   /Users/someone/Harbor   0x0000000104a1c0f4 what \"they\" typed = secret + 2\n")
        #expect(odd?.backtrace == "0 Harbor 0x0000000104a1c0f4 ? + 2")
    }
}

struct PlayerLogTests {
    @Test func theLogHoldsNothingPrivateAndStartsOver() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "player-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(await PlayerLog.text(of: file) == nil)
        try "old-api-key".write(to: file, atomically: true, encoding: .utf8)
        let log = PlayerLog(file)
        log.add(level: "v", from: "ffmpeg", "Opening https://cdn.torbox.app/private-api-key/movie.mkv")
        log.add(level: "warn", from: "ffmpeg", "HTTP error 403")
        let text = try #require(await PlayerLog.text(of: file, latest: log))
        #expect(text == "[ffmpeg] v: Opening https://cdn.torbox.app/[REDACTED]\n[ffmpeg] warn: HTTP error 403\n")
        #expect(try String(contentsOf: file, encoding: .utf8) == text)
        let next = PlayerLog(file)
        log.add(level: "v", from: "cplayer", "late")
        next.add(level: "v", from: "cplayer", "first of the new one")
        #expect(await PlayerLog.text(of: file, latest: next) == "[cplayer] v: first of the new one\n")
    }

    @Test func aFloodIsCutShort() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "player-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: file) }
        let log = PlayerLog(file), clock = ContinuousClock()
        for i in 0..<(PlayerLog.mostWaiting + 7) { log.add(level: "v", from: "vd", "Selected decoder \(i) of https://cdn.example.com/a/b for /Users/someone/x") }
        var text: String?
        let took = await clock.measure { text = await PlayerLog.text(of: file, latest: log) }
        #expect(text?.hasSuffix("(7 lines left out)\n") == true)
        print("scrubbed \(PlayerLog.mostWaiting) lines twice in \(took)")
    }

    @Test func theConsoleHearsWhatWasSaidBeforeItOpened() {
        let log = PlayerLog(FileManager.default.temporaryDirectory.appending(path: "player-\(UUID().uuidString).log"))
        for i in 0..<(PlayerLog.mostSaid + 1) { log.add(level: "info", from: "cplayer", "line \(i)") }
        #expect(log.heard.last?.text == "line \(PlayerLog.mostSaid)" && log.heard.last?.level == "info" && log.heard.last?.from == "cplayer")
        #expect(log.heard.count <= PlayerLog.mostSaid && log.heard.count > PlayerLog.mostSaid / 2)
    }

    @Test func levels() {
        #expect(PlayerLog.says("error", at: "warn") && PlayerLog.says("info", at: "info") && !PlayerLog.says("v", at: "info") && !PlayerLog.says("info", at: "warn"))
    }
}

struct RequestLogTests {
    private func entries(_ j: JSON?) -> [RequestLog.Entry] {
        (j?.array ?? []).map { e in
            .init(at: e["at"]!.int!, ms: e["ms"]!.double!, via: e["via"]!.string!, kind: e["kind"]!.string!, host: e["host"]!.string!, path: e["path"]!.string!, status: e["status"]!.string!, bytes: e["bytes"]!.int!)
        }
    }

    @Test func addressesAreShortenedAsInTheReleasedApp() throws {
        for pair in try fixture("request-log")["addresses"]!.array! {
            let raw = pair.array![0].string!, want = pair.array![1], got = RequestLog.shorten(raw)
            #expect(got.host == want["host"]?.string && got.path == want["path"]?.string, "\(raw) -> \(got)")
        }
    }

    @Test func itReadsAsTheReleasedApps() throws {
        let f = try fixture("request-log"), now = isoMs("2026-12-24T09:31:00.125Z")
        func text(_ a: [RequestLog.Entry], _ p: [RequestLog.Entry], _ dropped: (Int, Int)) -> [Substring] {
            RequestLog.format(app: a, page: p, dropped: (dropped.0, dropped.1), capacity: (300, 300), version: "1.0.54 (900)", os: "macOS 27.2.0", memory: "harbor 210 MB", now: now).split(separator: "\n", omittingEmptySubsequences: false)
        }
        for (got, want) in [(text(entries(f["app"]), entries(f["page"]), (2, 17)), f["full"]!), (text([], [], (0, 0)), f["empty"]!)] {
            let want = want.string!.split(separator: "\n", omittingEmptySubsequences: false)
            #expect(got.count == want.count)
            for (a, b) in zip(got, want) { #expect(a == b) }
        }
    }

    @Test func theLastOnesAreKept() {
        var ring = RequestLog.Ring(3)
        for i in 1...5 { ring.push(.init(at: i, ms: 1, via: "app", kind: "GET", host: "a", path: "/", status: "200", bytes: 0)) }
        #expect(ring.newestFirst.map(\.at) == [5, 4, 3])
        #expect(ring.dropped == 2)
        let log = RequestLog()
        log.note("https://api.example.com/movie/1?key=abc", kind: "GET", since: .now, status: 200, bytes: 12)
        log.note("https://api.example.com/tv", kind: "GET", since: .now, status: nil, error: URLError(.timedOut))
        let text = log.text(version: "1", os: "macOS", memory: "-")
        #expect(text.contains("api.example.com/movie/…") && text.contains("timeout") && !text.contains("abc"))
    }
}

struct BugReportTests {
    private final class Heard: HTTPClient {
        let asked = Locked<[HTTPRequest]>([])
        let answer: HTTPResponse
        init(_ answer: HTTPResponse) { self.answer = answer }
        func send(_ request: HTTPRequest) async throws -> HTTPResponse { asked.withLock { $0.append(request) }; return answer }
    }

    private var about: BugReport.Diagnostics {
        var d = BugReport.Diagnostics(version: "1.0.54", osVersion: "27.2.0", window: "1440x900", locale: "en-GB")
        d.flags.region = "DE"; d.flags.hasTmdb = true; d.flags.debridCount = 2; d.flags.addonCount = 7
        d.player = "mpv 0.41"
        d.problems = [.init(at: 5, text: "failed at https://a.example/key-in-path/x", from: "app")]
        return d
    }

    @Test func aReportCarriesNoKeys() async throws {
        var r = BugReport()
        r.summary = " Player freezes on https://cdn.example.com/d/my-secret-path/film.mkv?token=abc "
        #expect(r.ready)
        r.steps = "1. Set api_key=9c8b7a6d5e4f"
        r.github = "@someone"; r.contact = "someone@example.com"; r.credit = false
        let http = Heard(HTTPResponse(201, #"{"id":42}"#))
        #expect(try await r.send(about, to: "http://127.0.0.1:1", http: http) == "42")
        let q = http.asked.withLock { $0[0] }, body = q.bodyText
        #expect(q.url == "http://127.0.0.1:1/v1/reports" && q.method == "POST")
        let boundary = try #require(q.headers["Content-Type"]?.split(separator: "boundary=").last.map(String.init))
        #expect(body.hasSuffix("--\(boundary)--\r\n"))
        for (name, value) in [("summary", "Player freezes on https://cdn.example.com/[REDACTED]"), ("severity", "normal"), ("reporter_github", "someone"), ("reporter_contact", "someone@example.com"),
                              ("consent_credit", "0"), ("app_version", "1.0.54"), ("os", "macOS"), ("viewport", "1440x900"), ("steps", "1. Set api_key=[REDACTED]")] {
            #expect(body.contains("name=\"\(name)\"\r\n\r\n\(value)\r\n"), "\(name)")
        }
        for secret in ["my-secret-path", "token=abc", "9c8b7a6d5e4f", "key-in-path"] { #expect(!body.contains(secret)) }
        let sent = try #require(r.fields(about).last), d = try JSON(parsing: sent.1)
        #expect(sent.0 == "diagnostics" && d["flags"]?["debridCount"]?.int == 2 && d["flags"]?["addonCount"]?.int == 7 && d["mpvProbe"]?["version"]?.string == "mpv 0.41")
        #expect(d["recentErrors"]?.array?.first?["msg"]?.string == "failed at https://a.example/[REDACTED]")
    }

    @Test func aCrashIsSentAsTheReleasedAppDoes() throws {
        let crash = try #require(CrashReport(written: CrashReportTests.written))
        let f = Dictionary(uniqueKeysWithValues: BugReport.fields(crash, title: "Previous native crash", message: "Sorry", about))
        #expect(f["severity"] == "high" && f["actual"] == "Sorry" && f["reporter_contact"] == "")
        #expect(f["summary"]?.hasPrefix("[NativePanic] Previous native crash: Fatal error (SIGTRAP)") == true)
        let d = try JSON(parsing: f["diagnostics"]!)
        #expect(d["source"]?.string == "auto-error-report" && d["code"]?.string == "NativePanic" && d["detail"]?.string == crash.detail)
        #expect(!f["diagnostics"]!.contains("secret-part") && !f["diagnostics"]!.contains("someone@"))
    }

    @Test func aRefusalSaysWhy() async {
        for (answer, words) in [(HTTPResponse(429, #"{"error":"Too many tries."}"#), "Too many tries."), (HTTPResponse(500, "x"), "HTTP 500")] {
            var r = BugReport()
            r.summary = "Something broke"
            do { _ = try await r.send(about, to: "http://x", http: Heard(answer)); Issue.record("it went through") } catch { #expect((error as? BugReport.Refused)?.message == words) }
        }
        #expect(!BugReport().ready)
    }
}

struct EngineReportTests {
    @Test func theRemoteServersAddressKeepsItsKeyOut() throws {
        let settings: JSON.Object = ["remoteStreamServerUrl": "https://box.example:11470/my-secret/", "remoteStreamServerStrict": true, "directTorrentStream": false, "tmdbKey": "never"]
        let text = EngineReport.text(engine: ["ready": true, "port": 4100], settings: settings, agent: "Harbor/1"), d = try JSON(parsing: text)
        #expect(d["engine"]?["port"]?.int == 4100 && d["remoteStreamServerStrict"]?.bool == true && d["directTorrentStream"]?.bool == false && d["p2pAutoConsent"]?.bool == false)
        #expect(d["remoteStreamServerUrl"]?.string == "https://box.example:11470/[REDACTED]" && !text.contains("secret") && !text.contains("never"))
        let bare = try JSON(parsing: EngineReport.text(engine: nil, settings: nil, agent: ""))
        #expect(bare["engine"]?.isNull == true && bare["remoteStreamServerUrl"]?.isNull == true && bare["directTorrentStream"]?.bool == true)
    }

    @Test func onlyUDPShutOffIsSaidSo() {
        #expect(EngineReport.udpBlocked([("udp egress", false), ("https egress", true)]))
        #expect(!EngineReport.udpBlocked([("udp egress", true), ("https egress", true)]))
        #expect(!EngineReport.udpBlocked([("udp egress", false), ("https egress", false)]))
        #expect(!EngineReport.udpBlocked([("self-test", false)]))
    }
}
