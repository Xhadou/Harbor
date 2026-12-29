import Foundation

/// Reads a torrent's film to its end from the engine's server and throws it away: what was read stays
/// on the disk, so the film is there ahead of being watched, also while it is paused (full-download.ts).
final class WholeFile: Sendable {
    private let task: URLSessionDataTask

    init(_ url: URL) {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        // Pieces nobody has yet may take their time.
        c.timeoutIntervalForRequest = 3600
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .utility
        let session = URLSession(configuration: c, delegate: Reader(), delegateQueue: queue)
        var ask = URLRequest(url: url)
        ask.setValue("bytes=0-", forHTTPHeaderField: "Range")
        task = session.dataTask(with: ask)
        task.resume()
        session.finishTasksAndInvalidate()
    }

    func stop() { task.cancel() }

    private final class Reader: NSObject, URLSessionDataDelegate {
        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {}
    }
}
