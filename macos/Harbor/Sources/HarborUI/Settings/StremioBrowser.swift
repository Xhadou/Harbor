import Foundation
import HarborKit
import Network

/// Waits on this device for the browser to come back from Stremio's sign-in page with the account's key.
/// It listens to this device alone, and only while the page is open. `path`: where on it the key is taken.
enum StremioBrowser {
    enum Failed: Error { case couldNotListen, tookTooLong }

    static func key(path: String = "/cb", limit: Duration = .seconds(300), open: @MainActor (URL) -> Void) async throws -> String {
        let how = NWParameters.tcp
        how.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: how), queue = DispatchQueue(label: "harbor.stremio-return")
        let (keys, found) = AsyncStream<String>.makeStream(), (ports, ready) = AsyncStream<UInt16>.makeStream()
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready: if let p = listener.port?.rawValue { ready.yield(p) }
            case .failed, .cancelled: ready.finish()
            default: break
            }
        }
        listener.newConnectionHandler = { c in
            c.start(queue: queue)
            c.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, _ in
                let asked = StremioReturn.read(data.map { String(decoding: $0, as: UTF8.self) } ?? "", path: path)
                c.send(content: Data(StremioReturn.answer(asked).utf8), contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                    c.cancel()
                    if case .key(let k) = asked { found.yield(k) }
                })
            }
        }
        listener.start(queue: queue)
        defer { listener.cancel() }
        var port: UInt16?
        for await p in ports { port = p; break }
        guard let port else { throw Failed.couldNotListen }
        await open(StremioReturn.page(port: port, path: path))
        return try await withThrowingTaskGroup(of: String?.self) { g in
            g.addTask { for await k in keys { return k }; return nil }
            g.addTask { try await Task.sleep(for: limit); return nil }
            defer { g.cancelAll() }
            guard let k = try await g.next() ?? nil else { throw Task.isCancelled ? CancellationError() : Failed.tookTooLong }
            return k
        }
    }
}
