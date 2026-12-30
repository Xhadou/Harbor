import CZlib
import Foundation
import Network
import Security

/// Requests made for code that isn't ours (http_fetch.rs with `public_network_only`). A name is looked
/// up once, every address it has must be public, and the connection goes to one of those very
/// addresses, so a name can't stand for another place a moment later. Each redirect is checked anew.
/// No cookies, no cache, no proxy and nothing of the viewer's.
public struct FencedHTTP: Sendable {
    public struct Answer: Sendable {
        public var status = 0
        public var headers: [String: String] = [:]
        public var body = Data()
        public var url = ""
        public var ok: Bool { 200..<300 ~= status }
    }

    public struct Failure: Error, Equatable, Sendable, CustomStringConvertible {
        public let description: String
    }

    public let fence: PluginFence
    /// Only tests, whose server is on this Mac, say otherwise.
    struct Trial: Sendable {
        /// Every name leads to this port of 127.0.0.1.
        var port: UInt16
        /// A certificate to trust besides the system's.
        var anchor: Data?
        /// Without TLS, whatever the address says.
        var plain = false
        /// How long each read waits first, so that what the server sent is all there.
        var late: Duration?
    }
    var trial: Trial?

    /// `HARBOR_DEV_PLUGINS=<port>` puts a stand-in on 127.0.0.1 in the place of every site.
    public init(fence: PluginFence, environment: [String: String] = [:]) {
        self.fence = fence
        trial = environment["HARBOR_DEV_PLUGINS"].flatMap(UInt16.init).map { Trial(port: $0, plain: true) }
    }

    public func send(
        _ url: String, method: String = "GET", headers: [String: String] = [:], body: Data? = nil, follow: Bool = true, most: Int, timeout: Duration
    ) async throws -> Answer {
        try await withThrowingTaskGroup(of: Answer.self) { group in
            group.addTask { try await self.hops(url, method: method.uppercased(), headers: headers, body: body, follow: follow, most: most) }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw Failure(description: "timeout after \(Int(timeout.components.seconds) * 1000) ms")
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }

    private func hops(_ first: String, method: String, headers: [String: String], body: Data?, follow: Bool, most: Int) async throws -> Answer {
        var url = try fence.allow(first), method = method, headers = headers, body = body
        for _ in 0...10 {
            var a = try await ask(url, method: method, headers: headers, body: body, most: most)
            a.url = url.absoluteString
            guard follow, [301, 302, 303, 307, 308].contains(a.status), let to = a.headers["location"] else { return a }
            guard let next = PluginFence.url(to, from: url), next.user() == nil, next.password() == nil else { throw Failure(description: "invalid redirect target") }
            if url.scheme == "https", next.scheme == "http" { throw Failure(description: "redirect from HTTPS to HTTP is not allowed") }
            if a.status == 303 || ((a.status == 301 || a.status == 302) && method == "POST") {
                if method != "HEAD" { method = "GET" }
                if body != nil { headers = headers.filter { !$0.key.lowercased().hasPrefix("content-") } }
                body = nil
            }
            if (url.scheme, url.host(), url.port) != (next.scheme, next.host(), next.port) {
                if body != nil { throw Failure(description: "cross-origin redirect cannot forward request body") }
                headers = headers.filter { ["accept", "accept-language", "user-agent", "range"].contains($0.key.lowercased()) }
            }
            url = try fence.allow(next.absoluteString)
        }
        throw Failure(description: "too many redirects")
    }

    // MARK: One request

    private func ask(_ url: URL, method: String, headers: [String: String], body: Data?, most: Int) async throws -> Answer {
        guard let host = url.host(percentEncoded: false)?.trimmingCharacters(in: ["[", "]"]), !method.isEmpty, method.allSatisfy({ $0.isASCII && $0.isLetter }) else {
            throw Failure(description: "bad request")
        }
        let secure = url.scheme == "https", port = url.port ?? (secure ? 443 : 80)
        guard let port16 = UInt16(exactly: port), port16 > 0 else { throw Failure(description: "bad request") }
        let message = try Self.head(url, host: host, method: method, headers: headers, body: body)
        var last: Error = Failure(description: "public target DNS failed: \(host)")
        for address in try await addresses(host).prefix(4) {
            let wire = Wire(address, port: trial?.port ?? port16, name: secure && trial?.plain != true ? host : nil, anchor: trial?.anchor, late: trial?.late)
            defer { wire.close() }
            do { try await wire.open() } catch is CancellationError { throw CancellationError() } catch { last = error; continue }
            try await wire.send(message)
            return try await Self.read(wire, bodyless: method == "HEAD", most: most)
        }
        throw last
    }

    /// The v4 ones first. One address that isn't public condemns the name.
    private func addresses(_ host: String) async throws -> [NetAddress] {
        if trial != nil { return [NetAddress("127.0.0.1")!] }
        let found = await withCheckedContinuation { c in
            DispatchQueue.global(qos: .userInitiated).async { c.resume(returning: Self.lookUp(host)) }
        }
        try Task.checkCancellation()
        if found.isEmpty { throw Failure(description: "public target DNS failed: \(host)") }
        guard found.allSatisfy(\.isPublic) else { throw Failure(description: "blocked non-public target: \(host)") }
        return found.filter(\.isV4) + found.filter { !$0.isV4 }
    }

    private static func lookUp(_ host: String) -> [NetAddress] {
        var hints = addrinfo(), list: UnsafeMutablePointer<addrinfo>?
        hints.ai_socktype = SOCK_STREAM
        guard getaddrinfo(host, nil, &hints, &list) == 0 else { return [] }
        defer { freeaddrinfo(list) }
        var out: [NetAddress] = []
        for i in sequence(first: list, next: { $0?.pointee.ai_next }) {
            guard let a = i?.pointee, let to = a.ai_addr else { continue }
            let address: NetAddress? = switch a.ai_family {
            case AF_INET: to.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { NetAddress($0.pointee.sin_addr) }
            case AF_INET6: to.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { NetAddress($0.pointee.sin6_addr) }
            default: nil
            }
            if let address, !out.contains(address) { out.append(address) }
        }
        return out
    }

    private static func head(_ url: URL, host: String, method: String, headers: [String: String], body: Data?) throws -> Data {
        let c = URLComponents(url: url, resolvingAgainstBaseURL: true)
        let path = (c?.percentEncodedPath).flatMap { $0.isEmpty ? nil : $0 } ?? "/", query = c?.percentEncodedQuery.map { "?" + $0 } ?? ""
        var lines = ["\(method) \(path)\(query) HTTP/1.1", "Host: \(host.contains(":") ? "[\(host)]" : host)\(url.port.map { ":\($0)" } ?? "")", "Connection: close", "Accept-Encoding: gzip, deflate"]
        let named = Set(headers.keys.map { $0.lowercased() })
        for (name, value) in headers.sorted(by: { $0.key < $1.key }) {
            guard !name.isEmpty, name.utf8.allSatisfy({ $0 > 32 && $0 < 127 && $0 != UInt8(ascii: ":") }), !value.unicodeScalars.contains(where: { $0 == "\r" || $0 == "\n" || $0 == "\0" }) else {
                throw Failure(description: "bad header")
            }
            lines.append("\(name): \(value)")
        }
        if !named.contains("accept") { lines.append("Accept: application/json, text/plain, */*") }
        if !named.contains("accept-language") { lines.append("Accept-Language: en-US,en;q=0.9") }
        if body != nil || ["POST", "PUT", "PATCH"].contains(method) { lines.append("Content-Length: \(body?.count ?? 0)") }
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8) + (body ?? Data())
    }

    private static func read(_ wire: Wire, bodyless: Bool, most: Int) async throws -> Answer {
        var r = Reader(wire: wire), out = Answer()
        repeat {
            let first = try await r.line().split(separator: " ", maxSplits: 2)
            guard first.count >= 2, first[0].hasPrefix("HTTP/1."), let status = Int(first[1]) else { throw Failure(description: "not an HTTP answer") }
            out.status = status
            out.headers = [:]
            var size = 0
            while true {
                let line = try await r.line()
                if line.isEmpty { break }
                size += line.utf8.count
                guard size < 128 * 1024, let colon = line.firstIndex(of: ":") else { throw Failure(description: "not an HTTP answer") }
                let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased(), value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                out.headers[name] = out.headers[name].map { "\($0), \(value)" } ?? value
            }
        } while 100..<200 ~= out.status
        if bodyless || out.status == 204 || out.status == 304 { return out }
        if out.headers["transfer-encoding"]?.lowercased().contains("chunked") == true {
            while true {
                guard let n = Int(try await r.line().prefix { $0 != ";" }.trimmingCharacters(in: .whitespaces), radix: 16), n >= 0 else { throw Failure(description: "not an HTTP answer") }
                if n == 0 { break }
                if n > most - out.body.count { throw tooLarge }
                out.body += try await r.take(n)
                _ = try await r.line()
            }
        } else if let length = out.headers["content-length"].flatMap(Int.init) {
            if length > most || length < 0 { throw tooLarge }
            out.body = try await r.take(length)
        } else {
            out.body = try await r.rest(most)
        }
        if let kind = out.headers["content-encoding"]?.lowercased(), kind != "identity", !out.body.isEmpty {
            guard ["gzip", "x-gzip", "deflate"].contains(kind) else { throw Failure(description: "unknown encoding") }
            out.body = try unpacked(out.body, most: most)
            out.headers["content-encoding"] = nil
            out.headers["content-length"] = nil
        }
        return out
    }

    static let tooLarge = Failure(description: "response size limit exceeded")

    private static func unpacked(_ data: Data, most: Int) throws -> Data {
        var s = z_stream(), input = [UInt8](data), out = Data(), chunk = [UInt8](repeating: 0, count: 64 * 1024)
        // 32 on top: zlib tells gzip and deflate apart by itself.
        guard inflateInit2_(&s, 47, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw Failure(description: "unknown encoding") }
        defer { inflateEnd(&s) }
        return try input.withUnsafeMutableBufferPointer { src in
            s.next_in = src.baseAddress
            s.avail_in = UInt32(src.count)
            while true {
                let code = chunk.withUnsafeMutableBufferPointer { dst in
                    s.next_out = dst.baseAddress
                    s.avail_out = UInt32(dst.count)
                    return inflate(&s, Z_NO_FLUSH)
                }
                guard code == Z_OK || code == Z_STREAM_END else { throw Failure(description: "broken encoding") }
                let n = chunk.count - Int(s.avail_out)
                if out.count + n > most { throw tooLarge }
                out.append(contentsOf: chunk[0..<n])
                if code == Z_STREAM_END { return out }
                if n == 0, s.avail_in == 0 { throw Failure(description: "broken encoding") }
            }
        }
    }

    private struct Reader {
        let wire: Wire
        var held = Data()

        mutating func fill() async throws -> Bool {
            guard let more = try await wire.more() else { return false }
            held += more
            return true
        }

        mutating func line() async throws -> String {
            while true {
                if let end = held.firstIndex(of: 10) {
                    let line = held[held.startIndex..<end]
                    held = Data(held[held.index(after: end)...])
                    return String(decoding: line.last == 13 ? line.dropLast() : line, as: UTF8.self)
                }
                guard held.count < 64 * 1024, try await fill() else { throw Failure(description: "the connection closed early") }
            }
        }

        mutating func take(_ n: Int) async throws -> Data {
            while held.count < n { guard try await fill() else { throw Failure(description: "the connection closed early") } }
            defer { held = Data(held.dropFirst(n)) }
            return Data(held.prefix(n))
        }

        mutating func rest(_ most: Int) async throws -> Data {
            while held.count <= most { if try await !fill() { return held } }
            throw tooLarge
        }
    }
}

/// One connection to one address. `name`: over TLS, to the host of that name and nobody else.
private final class Wire: Sendable {
    private let c: NWConnection
    /// The other side closed. That can come along with the last bytes, and is only said once.
    private let over = Locked(false)
    private let late: Duration?
    /// TLS adds a little that isn't seen here.
    private let counts: Bool
    private static let queue = DispatchQueue(label: "app.harbor.fenced")

    init(_ address: NetAddress, port: UInt16, name: String?, anchor: Data?, late: Duration?) {
        self.late = late
        counts = !Meter.isHome(address.text)
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 10
        var tls: NWProtocolTLS.Options?
        if let name {
            let t = NWProtocolTLS.Options(), o = t.securityProtocolOptions
            if NetAddress(name) == nil { sec_protocol_options_set_tls_server_name(o, name) }
            sec_protocol_options_add_tls_application_protocol(o, "http/1.1")
            sec_protocol_options_set_verify_block(o, { _, trust, done in
                let trust = sec_trust_copy_ref(trust).takeRetainedValue()
                SecTrustSetPolicies(trust, SecPolicyCreateSSL(true, name as CFString))
                if let anchor, let c = SecCertificateCreateWithData(nil, anchor as CFData) { SecTrustSetAnchorCertificates(trust, [c] as CFArray) }
                done(SecTrustEvaluateWithError(trust, nil))
            }, DispatchQueue.global(qos: .userInitiated))
            tls = t
        }
        let p = NWParameters(tls: tls, tcp: tcp)
        p.preferNoProxies = true
        let host: NWEndpoint.Host = address.isV4 ? .ipv4(IPv4Address(Data(address.bytes))!) : .ipv6(IPv6Address(Data(address.bytes))!)
        c = NWConnection(host: host, port: .init(rawValue: port)!, using: p)
    }

    func close() { c.cancel() }

    private func waiting<T: Sendable>(_ start: (CheckedContinuation<T, Error>) -> Void) async throws -> T {
        try Task.checkCancellation()
        return try await withTaskCancellationHandler { try await withCheckedThrowingContinuation(start) } onCancel: { c.cancel() }
    }

    func open() async throws {
        let told = Locked(false)
        try await waiting { (k: CheckedContinuation<Void, Error>) in
            let tell: @Sendable (Result<Void, Error>) -> Void = { r in
                if told.withLock({ was in defer { was = true }; return was }) { return }
                k.resume(with: r)
            }
            c.stateUpdateHandler = { state in
                switch state {
                case .ready: tell(.success(()))
                case .failed, .waiting: tell(.failure(FencedHTTP.Failure(description: "could not connect")))
                case .cancelled: tell(.failure(CancellationError()))
                default: break
                }
            }
            c.start(queue: Self.queue)
        }
    }

    func send(_ data: Data) async throws {
        if counts { Meter.shared.add(.other, received: 0, sent: Int64(data.count)) }
        try await waiting { (k: CheckedContinuation<Void, Error>) in
            c.send(content: data, completion: .contentProcessed { e in e == nil ? k.resume() : k.resume(throwing: FencedHTTP.Failure(description: "could not send")) })
        }
    }

    /// Nil at the end.
    func more() async throws -> Data? {
        if over.withLock({ $0 }) { return nil }
        if let late { try await Task.sleep(for: late) }
        return try await waiting { [over, counts] k in
            c.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { data, _, ended, error in
                if ended { over.withLock { $0 = true } }
                if counts, let n = data?.count { Meter.shared.add(.other, received: Int64(n)) }
                if let data, !data.isEmpty { k.resume(returning: data) } else if ended { k.resume(returning: nil) } else if error != nil {
                    k.resume(throwing: FencedHTTP.Failure(description: "the connection broke"))
                } else { k.resume(returning: Data()) }
            }
        }
    }
}

extension FencedHTTP {
    static let browser = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36"
    public static let most = 8 * 1024 * 1024

    /// A plugin's request and the answer as its code reads it (host-http.ts `runPluginHttp`).
    public func plugin(_ url: String, _ opts: JSON, open: Bool) async throws -> JSON {
        var asked: [String: String] = [:]
        for (k, v) in opts["headers"]?.object ?? JSON.Object() { if let v = v.string { asked[k] = v } }
        var headers = PluginFence.sent(asked, open: open)
        if !headers.keys.contains(where: { $0.lowercased() == "user-agent" }) { headers["User-Agent"] = Self.browser }
        let method = (opts["method"]?.string ?? "GET").uppercased(), bytes = opts["responseType"]?.string == "base64"
        let wait = min(max(opts["timeoutMs"]?.double.flatMap { $0 == 0 ? nil : $0 } ?? 20_000, 1_000), 120_000)
        let body = method == "GET" || method == "HEAD" ? nil : opts["body"]?.string.map { Data($0.utf8) }
        let a = try await send(url, method: method, headers: headers, body: body, follow: opts["redirect"]?.string == nil, most: Self.most, timeout: .milliseconds(Int(wait)))
        return ["status": JSON(a.status), "ok": JSON(a.ok), "headers": .object(JSON.Object(PluginFence.shown(a.headers).sorted { $0.key < $1.key }.map { ($0.key, .string($0.value)) })),
                "body": .string(bytes ? a.body.base64EncodedString() : Self.text(a.body)), "url": .string(a.url)]
    }

    /// As TextDecoder reads it: without the mark some files start with.
    static func text(_ d: Data) -> String { String(decoding: d.starts(with: [0xEF, 0xBB, 0xBF]) ? d.dropFirst(3) : d[...], as: UTF8.self) }
}
