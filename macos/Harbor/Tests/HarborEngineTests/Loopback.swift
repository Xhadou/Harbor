import Foundation
import Network
import Synchronization

/// A web server on 127.0.0.1 that answers each request with what `answer` makes of it, and keeps
/// what it was asked.
final class Loopback: Sendable {
    struct Request: Sendable {
        let method: String
        /// With its query.
        let path: String
        let headers: [String: String]
        let body: String
    }

    struct Response: Sendable {
        var status = 200
        var headers: [String: String] = [:]
        var body = Data()

        static func text(_ text: String, status: Int = 200, type: String = "text/plain") -> Response {
            Response(status: status, headers: ["Content-Type": type], body: Data(text.utf8))
        }

        /// The part a video host would send for the request's range.
        static func video(_ bytes: Data, _ request: Request) -> Response {
            var headers = ["Content-Type": "video/mp4", "Accept-Ranges": "bytes"]
            guard let range = request.headers["range"]?.wholeMatch(of: /bytes=(\d+)-(\d*)/), let start = Int(range.1) else {
                return Response(headers: headers, body: bytes)
            }
            let end = min(Int(range.2) ?? .max, bytes.count - 1)
            headers["Content-Range"] = "bytes \(start)-\(end)/\(bytes.count)"
            return Response(status: 206, headers: headers, body: bytes.subdata(in: start ..< end + 1))
        }
    }

    private let listener: NWListener
    private let asked = Mutex<[Request]>([])
    let origin: String
    let port: Int

    /// Without an answer the request is left waiting.
    init(_ answer: @escaping @Sendable (Request) -> Response?) async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        let queue = DispatchQueue(label: "loopback", attributes: .concurrent)
        let (states, state) = AsyncStream.makeStream(of: NWListener.State.self)
        listener.stateUpdateHandler = { state.yield($0) }
        let handler = Mutex<(@Sendable (NWConnection) -> Void)?>(nil)
        listener.newConnectionHandler = { connection in handler.withLock(\.self)?(connection) }
        listener.start(queue: queue)
        for await state in states {
            if case .ready = state { break }
            if case let .failed(error) = state { throw error }
        }
        port = Int(listener.port!.rawValue)
        origin = "http://127.0.0.1:\(port)"
        handler.withLock { $0 = { [weak self] connection in
            connection.start(queue: queue)
            self?.read(connection, Data(), answer)
        } }
    }

    deinit { listener.cancel() }

    var requests: [Request] { asked.withLock(\.self) }

    private func read(_ connection: NWConnection, _ before: Data, _ answer: @escaping @Sendable (Request) -> Response?) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, ended, error in
            let bytes = before + (data ?? Data())
            guard let request = Self.parse(bytes) else {
                if ended || error != nil { connection.cancel() } else { self?.read(connection, bytes, answer) }
                return
            }
            self?.asked.withLock { $0.append(request) }
            guard let response = answer(request) else { return }
            var head = "HTTP/1.1 \(response.status) Fixture\r\nConnection: close\r\nContent-Length: \(response.body.count)\r\n"
            for (name, value) in response.headers { head += "\(name): \(value)\r\n" }
            connection.send(content: Data((head + "\r\n").utf8) + response.body, completion: .contentProcessed { _ in
                connection.send(content: nil, contentContext: .finalMessage, completion: .contentProcessed { _ in connection.cancel() })
            })
        }
    }

    private static func parse(_ bytes: Data) -> Request? {
        guard let end = bytes.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let lines = String(decoding: bytes[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " ")
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let body = bytes[end.upperBound...]
        guard first.count > 1, body.count >= Int(headers["content-length"] ?? "0") ?? 0 else { return nil }
        return Request(method: String(first[0]), path: String(first[1]), headers: headers, body: String(decoding: body, as: UTF8.self))
    }
}
