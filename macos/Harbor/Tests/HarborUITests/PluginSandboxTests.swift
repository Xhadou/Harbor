import Darwin
import Foundation
@testable import HarborKit
@testable import HarborUI
import Testing

/// What a plugin can and can't do from inside (PluginSandbox), with code that tries.
@MainActor @Suite(.serialized)
struct PluginSandboxTests {
    static let files = PluginFiles(folder: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Plugins"))!

    /// A server on this Mac that counts who comes by, and answers with what `page` has for the path.
    final class Door: Sendable {
        let port: UInt16, visits = Locked(0)
        private let over = Locked(false)
        init(_ page: (@Sendable (String) -> String?)? = nil) {
            let fd = socket(AF_INET, SOCK_STREAM, 0)
            var a = sockaddr_in()
            a.sin_family = sa_family_t(AF_INET); a.sin_addr.s_addr = inet_addr("127.0.0.1")
            var n = socklen_t(MemoryLayout<sockaddr_in>.size)
            withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = Darwin.bind(fd, $0, n); listen(fd, 16); _ = getsockname(fd, $0, &n) } }
            port = UInt16(bigEndian: a.sin_port)
            let visits = visits, over = over
            Thread.detachNewThread {
                // Closed here alone, as in FencedHTTPTests.
                defer { close(fd) }
                while !over.withLock(\.self) {
                    var waits = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
                    if poll(&waits, 1, 50) == 0 { continue }
                    let c = accept(fd, nil, nil)
                    if c < 0 { return }
                    visits.withLock { $0 += 1 }
                    var asked = [UInt8](repeating: 0, count: 16384)
                    if page != nil { _ = read(c, &asked, asked.count) }
                    let path = String(decoding: asked.prefix { $0 != 13 && $0 != 0 }, as: UTF8.self).split(separator: " ").dropFirst().first.map(String.init) ?? "", body = page.map { $0(path) } ?? "var a=1"
                    let answer = "HTTP/1.1 \(body == nil ? "404 Not Found" : "200 OK")\r\nAccess-Control-Allow-Origin: *\r\nContent-Type: text/javascript\r\nContent-Length: \((body ?? "").utf8.count)\r\nConnection: close\r\n\r\n\(body ?? "")"
                    _ = answer.withCString { write(c, $0, strlen($0)) }
                    close(c)
                }
            }
        }
        func shut() { over.withLock { $0 = true } }
    }

    private func run(_ code: String, box: PluginSandbox, rules: PluginWorker.Rules = .init(), within: Duration = .seconds(10), _ argument: JSON = .null) async throws -> JSON {
        let w = box.worker(code, rules: rules)
        defer { w.dispose() }
        return try await w.call("streams", [argument], within: within)
    }

    @Test func answersAndTakesPagesApart() async throws {
        let box = PluginSandbox(files: Self.files)
        let w = box.worker(Self.files.source("""
        harbor.register({ id: "a", name: "A", settings: () => [], streams: async (q) => {
          const d = await harbor.parseHtml('<style>.no{display:none}</style><div class="row"><a href="/x">One</a><a class="no">Two</a></div><script>throw 1</script>');
          return [{ url: "https://e.example/" + q.title, name: d.querySelector(".row > a").attr("href"), n: d.querySelectorAll("a").length }];
        } });
        """, script: false, id: "a", name: "A", settings: JSON.Object()), rules: .init())
        #expect(try await w.methods() == ["streams", "settings"])
        #expect(try await w.call("streams", [["title": "Ünï"]], within: .seconds(5)) == [["url": "https://e.example/Ünï", "name": "/x", "n": 1]])
        #expect(box.isOpen)
        w.dispose()
        #expect(!box.isOpen)
    }

    @Test func providerScriptsGetTheirShims() async throws {
        let box = PluginSandbox(files: Self.files)
        let code = "module.exports = { getStreams: async (id, type, s, e) => { const $ = require('cheerio').load('<p class=a>x</p>'); return [{ url: 'https://e.example/' + [id, type, s, e, SCRAPER_SETTINGS.key].join('-'), name: $('.a').text() }]; } };"
        let source = Self.files.source(code, script: true, id: "s", name: "S", settings: ["key": "k\u{2028}"])
        let value = try await run(source, box: box, ["type": "series", "tmdb": ["id": 7], "season": 1, "episode": 2])
        #expect(value == [["url": "https://e.example/7-tv-1-2-k\u{2028}", "name": "x"]])
    }

    /// Every way out a script could know, asked by name and through a function that reaches the real global.
    @Test func nothingGetsOut() async throws {
        let door = Door()
        defer { door.shut() }
        let box = PluginSandbox(files: Self.files)
        let value = try await run("""
        var real = (async function () {}).constructor("return self")();
        return { id: "x", name: "X", streams: async () => {
          const at = "http://127.0.0.1:\(door.port)/", out = {};
          const real = await (async function () {}).constructor("return self")();
          const names = ["fetch","XMLHttpRequest","WebSocket","EventSource","importScripts","indexedDB","caches","Worker","SharedWorker","WebTransport","navigator","webkit","window","document","localStorage","RTCPeerConnection"];
          for (const n of names) out[n] = typeof real[n] === "undefined" ? 0 : 1;
          const tries = { fetch: () => real.fetch(at), ws: () => new real.WebSocket(at.replace("http", "ws")), es: () => new real.EventSource(at), scripts: () => real.importScripts(at),
            xhr: () => { const x = new real.XMLHttpRequest(); x.open("GET", at, false); x.send(); }, module: () => (0, real.eval)("import('" + at + "')"), transport: () => new real.WebTransport(at.replace("http:", "https:")).ready };
          for (const [n, f] of Object.entries(tries)) { try { await f(); out[n + "Got"] = 1; } catch (e) { out[n + "Got"] = 0; } }
          return [out];
        } };
        """, box: box)
        let out = try #require(value.array?.first?.object)
        #expect(out.filter { $0.key.hasSuffix("Got") && $0.value != 0 }.isEmpty, "\(value.serialized)")
        #expect(["fetch", "XMLHttpRequest", "WebSocket", "EventSource", "importScripts", "indexedDB", "Worker", "webkit", "window", "document", "localStorage"].allSatisfy { out[$0] == 0 }, "\(value.serialized)")
        try await Task.sleep(for: .milliseconds(400))
        #expect(door.visits.withLock { $0 } == 0)
    }

    /// The page's policy alone, without what the released sandbox takes away: a worker that is handed everything still gets nowhere.
    @Test func thePolicyHoldsByItself() async throws {
        let door = Door()
        defer { door.shut() }
        let naked = """
        self.onmessage = async (e) => {
          const m = e.data, at = "http://127.0.0.1:\(door.port)/";
          if (m.type === "init") return postMessage({ type: "ready", meta: { methods: ["streams"] } });
          const out = {}, tries = { fetch: () => fetch(at, { mode: "no-cors" }), scripts: () => importScripts(at), xhr: () => { const x = new XMLHttpRequest(); x.open("GET", at, false); x.send(); },
            ws: () => new Promise((ok, no) => { const w = new WebSocket(at.replace("http", "ws")); w.onopen = ok; w.onerror = no; setTimeout(no, 1500); }), nested: () => new Promise((ok, no) => { const w = new Worker(URL.createObjectURL(new Blob(["fetch('" + at + "',{mode:'no-cors'}).then(()=>postMessage(1),()=>postMessage(0))"]))); w.onmessage = (e) => e.data ? ok() : no(); w.onerror = no; setTimeout(no, 1500); }) };
          for (const [n, f] of Object.entries(tries)) { try { await f(); out[n] = 1; } catch { out[n] = 0; } }
          postMessage({ type: "result", id: m.id, value: out });
        };
        """
        let box = PluginSandbox(files: Self.files.with(sandbox: naked))
        let value = try await run("", box: box)
        #expect(value == ["fetch": 0, "scripts": 0, "xhr": 0, "ws": 0, "nested": 0])
        try await Task.sleep(for: .milliseconds(400))
        #expect(door.visits.withLock { $0 } == 0)
    }

    @Test func thisMacAndTheHomeNetworkAreRefused() async throws {
        let door = Door()
        defer { door.shut() }
        let box = PluginSandbox(files: Self.files)
        let code = "return { id: 'x', name: 'X', streams: async (q) => { const out = []; for (const u of q.urls) { try { const r = await harbor.http(u); out.push(r.status); } catch (e) { out.push(String(e.message)); } } return out; } };"
        let urls: JSON = [.string("http://127.0.0.1:\(door.port)/"), .string("http://localhost:\(door.port)/"), .string("http://2130706433:\(door.port)/"), .string("http://[::ffff:127.0.0.1]:\(door.port)/"),
                          "file:///etc/passwd", "http://192.168.1.1/", "https://www.google-analytics.com/"]
        let value = try await run(code, box: box, ["urls": urls])
        #expect(value.array?.count == 7 && value.array!.allSatisfy { $0.string != nil }, "\(value.serialized)")
        #expect(try await run(code, box: box, rules: .init(network: false), ["urls": ["https://example.org/"]]) == ["network not available here"])
        #expect(door.visits.withLock { $0 } == 0)
    }

    @Test func anEndlessPluginIsStoppedAndTheOthersGoOn() async throws {
        let box = PluginSandbox(files: Self.files)
        let good = box.worker("return { id: 'g', name: 'G', streams: async () => [1] };", rules: .init())
        #expect(try await good.call("streams", [], within: .seconds(5)) == [1])
        let start = ContinuousClock.now
        await #expect(throws: PluginWorker.Fault.self) { try await run("return { id: 'x', name: 'X', streams: () => { for (;;) {} } };", box: box, within: .seconds(1)) }
        await #expect(throws: PluginWorker.Fault.self) {
            let w = box.worker("for (;;) {}", rules: .init())
            _ = try await w.methods(within: .seconds(1))
        }
        #expect(start.duration(to: .now) < .seconds(30))
        #expect(try await good.call("streams", [], within: .seconds(5)) == [1])
        good.dispose()
    }

    @Test func cancellingEndsACallAtOnce() async throws {
        let box = PluginSandbox(files: Self.files)
        let w = box.worker("return { id: 'x', name: 'X', streams: () => new Promise(() => {}) };", rules: .init())
        _ = try await w.methods()
        let t = Task { try await w.call("streams", [], within: .seconds(30)) }
        try await Task.sleep(for: .milliseconds(100))
        let start = ContinuousClock.now
        t.cancel()
        await #expect(throws: CancellationError.self) { try await t.value }
        #expect(start.duration(to: .now) < .seconds(15))
        w.dispose()
    }

    @Test func badCodeSaysSo() async throws {
        let box = PluginSandbox(files: Self.files)
        for code in ["this is not code", "var a = 1;", "throw new Error('no')"] {
            await #expect(throws: PluginWorker.Fault.self) { _ = try await box.worker(code, rules: .init()).methods() }
        }
        #expect(!box.isOpen)
    }
}
