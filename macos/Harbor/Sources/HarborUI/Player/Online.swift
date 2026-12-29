import Network

enum Online {
    /// Returns as soon as there is a network, which after sleep takes a few seconds; at the latest after `limit`.
    static func wait(_ limit: Duration) async {
        let monitor = NWPathMonitor()
        let paths = AsyncStream<Bool> { on in
            monitor.pathUpdateHandler = { on.yield($0.status == .satisfied) }
            on.onTermination = { _ in monitor.cancel() }
            monitor.start(queue: .global(qos: .utility))
        }
        await withTaskGroup(of: Void.self) { g in
            g.addTask { for await there in paths where there { return } }
            g.addTask { try? await Task.sleep(for: limit) }
            await g.next()
            g.cancelAll()
        }
    }
}
