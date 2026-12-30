import CZlib
import Darwin
import Foundation
@testable import HarborKit
import Testing

/// Requests made for plugins, against a server on this Mac that says exactly what it is told to.
struct FencedHTTPTests {
    final class Server: Sendable {
        let port: UInt16, asked = Locked<[String]>([])
        private let over = Locked(false)
        init(_ answer: @escaping @Sendable (_ path: String, _ head: String) -> Data) {
            let fd = socket(AF_INET, SOCK_STREAM, 0)
            var a = sockaddr_in(), n = socklen_t(MemoryLayout<sockaddr_in>.size)
            a.sin_family = sa_family_t(AF_INET); a.sin_addr.s_addr = inet_addr("127.0.0.1")
            withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = Darwin.bind(fd, $0, n); listen(fd, 16); _ = getsockname(fd, $0, &n) } }
            port = UInt16(bigEndian: a.sin_port)
            let asked = asked, over = over
            Thread.detachNewThread {
                // Closed here alone: closed from outside, its number may be another server's by the next turn, which would then get this one's answers.
                defer { close(fd) }
                while !over.withLock(\.self) {
                    var waits = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
                    if poll(&waits, 1, 50) == 0 { continue }
                    let c = accept(fd, nil, nil)
                    if c < 0 { return }
                    var on: Int32 = 1
                    setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
                    var buffer = [UInt8](repeating: 0, count: 65536)
                    let got = Darwin.read(c, &buffer, buffer.count)
                    let head = String(decoding: buffer.prefix(max(0, got)), as: UTF8.self), path = head.split(separator: " ").dropFirst().first.map(String.init) ?? ""
                    asked.withLock { $0.append(head) }
                    let out = answer(path, head)
                    out.withUnsafeBytes { _ = Darwin.write(c, $0.baseAddress, $0.count) }
                    close(c)
                }
            }
        }
        deinit { over.withLock { $0 = true } }
        var last: String { asked.withLock { $0.last ?? "" } }
        var count: Int { asked.withLock { $0.count } }
        var http: FencedHTTP { var h = FencedHTTP(fence: PluginRulesTests.files.fence); h.trial = .init(port: port); return h }
    }

    static func plain(_ body: String, _ more: String = "", status: String = "200 OK") -> Data { Data("HTTP/1.1 \(status)\r\n\(more)Content-Length: \(body.utf8.count)\r\n\r\n\(body)".utf8) }
    static func to(_ place: String, _ status: String = "302 Found") -> Data { plain("", "Location: \(place)\r\n", status: status) }

    static func gzip(_ d: Data) -> Data {
        var s = z_stream(), input = [UInt8](d), out = [UInt8](repeating: 0, count: d.count + 1000)
        deflateInit2_(&s, 6, Z_DEFLATED, 31, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        defer { deflateEnd(&s) }
        let n = input.withUnsafeMutableBufferPointer { i in out.withUnsafeMutableBufferPointer { o in
            s.next_in = i.baseAddress; s.avail_in = UInt32(i.count); s.next_out = o.baseAddress; s.avail_out = UInt32(o.count)
            _ = deflate(&s, Z_FINISH)
            return o.count - Int(s.avail_out)
        } }
        return Data(out[..<n])
    }

    /// The close can arrive together with the last bytes, and is said only once.
    @Test func theEndMayComeWithTheLastBytes() async throws {
        let server = Server { _, _ in Data("HTTP/1.1 200 OK\r\n\r\nto the end".utf8) }
        var http = server.http
        http.trial?.late = .milliseconds(100)
        #expect(try await String(decoding: http.send("http://a.example/", most: 1000, timeout: .seconds(5)).body, as: UTF8.self) == "to the end")
    }

    @Test func readsEveryKindOfBody() async throws {
        let packed = Self.gzip(Data("packed".utf8)), bomb = Self.gzip(Data(count: 3_000_000))
        let server = Server { path, _ in
            switch path {
            case "/plain?a=1%20b": Self.plain("hello", "X-Two: 1\r\nx-two: 2\r\n")
            case "/chunked": Data("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n3;x=1\r\nabc\r\nA\r\n0123456789\r\n0\r\n\r\n".utf8)
            case "/open": Data("HTTP/1.1 200 OK\r\n\r\nto the end".utf8)
            case "/gzip": Data("HTTP/1.1 200 OK\r\nContent-Encoding: gzip\r\nContent-Length: \(packed.count)\r\n\r\n".utf8) + packed
            case "/bomb": Data("HTTP/1.1 200 OK\r\nContent-Encoding: gzip\r\nContent-Length: \(bomb.count)\r\n\r\n".utf8) + bomb
            case "/long": Data("HTTP/1.1 200 OK\r\nContent-Length: 99999999\r\n\r\n".utf8)
            case "/endless": Data("HTTP/1.1 200 OK\r\n\r\n".utf8) + Data(count: 2_000_000)
            case "/short": Data("HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\nabc".utf8)
            case "/early": Data("HTTP/1.1 103 Early Hints\r\nLink: x\r\n\r\n".utf8) + Self.plain("late")
            case "/none": Data("HTTP/1.1 204 No Content\r\n\r\n".utf8)
            default: Data("nonsense\r\n\r\n".utf8)
            }
        }
        let http = server.http
        func body(_ path: String) async throws -> String { String(decoding: try await http.send("http://a.example\(path)", most: 1_000_000, timeout: .seconds(5)).body, as: UTF8.self) }
        #expect(try await body("/plain?a=1%20b") == "hello")
        #expect(server.last.contains("Host: a.example\r\n") && server.last.contains("Connection: close\r\n") && !server.last.lowercased().contains("cookie"))
        #expect(try await http.send("http://a.example/plain?a=1%20b", most: 100, timeout: .seconds(5)).headers["x-two"] == "1, 2")
        for (path, want) in ["/chunked": "abc0123456789", "/open": "to the end", "/gzip": "packed", "/early": "late", "/none": ""] { #expect(try await body(path) == want, "\(path)") }
        for path in ["/bomb", "/long", "/endless"] { await #expect(throws: FencedHTTP.tooLarge, "\(path)") { try await body(path) } }
        for path in ["/short", "/other"] { await #expect(throws: FencedHTTP.Failure.self, "\(path)") { try await body(path) } }
    }

    @Test func redirectsAreCheckedAnew() async throws {
        let server = Server { path, _ in
            switch path {
            case "/home": Self.to("http://192.168.1.1/admin")
            case "/mac": Self.to("http://127.0.0.1/admin")
            case "/file": Self.to("file:///etc/passwd")
            case "/away": Self.to("http://b.example/end")
            case "/near": Self.to("end?x=1")
            case "/loop": Self.to("/loop")
            case "/post303": Self.to("/end", "303 See Other")
            case "/post307": Self.to("/end", "307 Temporary Redirect")
            case "/away307": Self.to("http://b.example/end", "307 Temporary Redirect")
            default: Self.plain("end")
            }
        }
        let http = server.http
        func go(_ path: String, _ method: String = "GET", _ headers: [String: String] = [:], _ body: Data? = nil) async throws -> FencedHTTP.Answer {
            try await http.send("http://a.example\(path)", method: method, headers: headers, body: body, most: 1000, timeout: .seconds(5))
        }
        for path in ["/home", "/mac", "/file"] {
            let before = server.count
            await #expect(throws: PluginFence.Refusal.self) { try await go(path) }
            #expect(server.count == before + 1)
        }
        await #expect(throws: FencedHTTP.Failure(description: "too many redirects")) { try await go("/loop") }
        let secrets = ["Authorization": "s1", "Cookie": "s2", "Referer": "http://a.example/s3", "X-Key": "s4", "User-Agent": "UA"]
        #expect(try await go("/away", "GET", secrets).url == "http://b.example/end")
        #expect(server.last.contains("Host: b.example") && server.last.contains("UA") && !["s1", "s2", "s3", "s4"].contains(where: server.last.contains))
        #expect(try await go("/near", "GET", secrets).url == "http://a.example/end?x=1")
        #expect(["s1", "s2", "s3", "s4"].allSatisfy(server.last.contains))
        _ = try await go("/post303", "POST", ["Content-Type": "text/plain"], Data("body".utf8))
        #expect(server.last.hasPrefix("GET /end") && !server.last.contains("Content-") && !server.last.contains("body"))
        _ = try await go("/post307", "POST", ["Content-Type": "text/plain"], Data("body".utf8))
        #expect(server.last.hasPrefix("POST /end") && server.last.hasSuffix("\r\n\r\nbody"))
        await #expect(throws: FencedHTTP.Failure.self) { try await go("/away307", "POST", [:], Data("body".utf8)) }
        #expect(try await http.send("http://a.example/home", follow: false, most: 1000, timeout: .seconds(5)).status == 302)
    }

    @Test func nothingIsSmuggledIn() async throws {
        let server = Server { _, _ in Self.plain("x") }
        for h in [["X-A": "1\r\nHost: b.example"], ["X A": "1"], ["X-A:": "1"], ["": "1"]] {
            await #expect(throws: FencedHTTP.Failure(description: "bad header")) { try await server.http.send("http://a.example/", headers: h, most: 10, timeout: .seconds(5)) }
        }
        await #expect(throws: FencedHTTP.Failure(description: "bad request")) { try await server.http.send("http://a.example/", method: "GET / HTTP/1.1\r\nX:", most: 10, timeout: .seconds(5)) }
        #expect(server.count == 0)
        _ = try await server.http.send("http://a.example/a b\r\nX: 1", most: 10, timeout: .seconds(5))
        #expect(server.last.hasPrefix("GET /a%20b") && !server.last.contains("\r\nX: 1"))
    }

    /// Without the tests' own port: a name that stands for this Mac isn't connected to.
    @Test func aNameForThisMacIsRefused() async throws {
        let server = Server { _, _ in Self.plain("x") }
        let http = FencedHTTP(fence: PluginRulesTests.files.fence), name = ProcessInfo.processInfo.hostName.lowercased()
        await #expect(throws: (any Error).self) { try await http.send("http://\(name):\(server.port)/", most: 10, timeout: .seconds(5)) }
        #expect(server.count == 0)
    }

    @Test func aPluginsRequest() async throws {
        let over = DispatchSemaphore(value: 0) // "/slow" says nothing until the test is over.
        defer { over.signal() }
        let server = Server { path, _ in path == "/bytes" ? Self.plain("\u{1}\u{2}", "Set-Cookie: s=1\r\nContent-Type: x/y\r\n") : path == "/slow" ? { _ = over.wait(timeout: .now() + 60); return Data() }() : Self.plain("\u{FEFF}text") }
        let http = server.http
        let a = try await http.plugin("http://a.example/bytes", ["method": "post", "headers": ["Cookie": "c"], "body": "b", "responseType": "base64"], open: false)
        #expect(a["body"] == "AQI=" && a["ok"] == true && a["headers"]?["content-type"] == "x/y" && a["headers"]?["set-cookie"] == nil)
        #expect(server.last.hasPrefix("POST /bytes") && server.last.contains("Chrome/122") && !server.last.contains("Cookie"))
        #expect(try await http.plugin("http://a.example/", ["body": "never"], open: true)["body"] == "text")
        #expect(!server.last.contains("never"))
        let start = ContinuousClock.now
        await #expect(throws: FencedHTTP.Failure.self) { try await http.plugin("http://a.example/slow", ["timeoutMs": 1], open: true) }
        #expect(start.duration(to: .now) < .seconds(10))
    }

    /// PLUGIN_TLS="port path-of-its-certificate": a server with a certificate for good.example only (openssl, by hand).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PLUGIN_TLS"] != nil)) func theCertificateMustBeForTheName() async throws {
        let given = ProcessInfo.processInfo.environment["PLUGIN_TLS"]!.split(separator: " ")
        var http = FencedHTTP(fence: PluginRulesTests.files.fence)
        http.trial = .init(port: UInt16(given[0])!, anchor: try Data(contentsOf: URL(filePath: String(given[1]))))
        #expect(try await http.send("https://good.example/", most: 1000, timeout: .seconds(5)).ok)
        await #expect(throws: FencedHTTP.Failure.self) { try await http.send("https://bad.example/", most: 1000, timeout: .seconds(5)) }
        http.trial?.anchor = nil
        await #expect(throws: FencedHTTP.Failure.self) { try await http.send("https://good.example/", most: 1000, timeout: .seconds(5)) }
    }
}
