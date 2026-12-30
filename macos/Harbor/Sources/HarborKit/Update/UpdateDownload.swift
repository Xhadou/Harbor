import Foundation

/// Fetches an update's archive, telling how far it is.
public final class UpdateDownload: NSObject, URLSessionDownloadDelegate, Sendable {
    public struct Progress: Hashable, Sendable {
        public var received: Int64
        /// Nil while the server hasn't said.
        public var total: Int64?
        public var share: Double { total.map { $0 > 0 ? min(1, Double(received) / Double($0)) : 0 } ?? 0 }
        public init(received: Int64, total: Int64?) { self.received = received; self.total = total }
    }

    private struct State { var waiting: CheckedContinuation<URL, any Error>?; var task: URLSessionDownloadTask?; var moved: Result<URL, any Error>? }
    private let state = Locked(State())
    private let target: URL
    private let tell: @Sendable (Progress) -> Void

    private init(_ target: URL, _ tell: @escaping @Sendable (Progress) -> Void) { self.target = target; self.tell = tell }

    public static func fetch(_ url: URL, to target: URL, tell: @escaping @Sendable (Progress) -> Void) async throws -> URL {
        let download = UpdateDownload(target, tell)
        let setup = URLSessionConfiguration.ephemeral
        // Of silence, not of the whole: 100 MB takes as long as it takes.
        setup.timeoutIntervalForRequest = 60
        setup.timeoutIntervalForResource = 6 * 3600
        let session = URLSession(configuration: setup, delegate: download, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { waiting in
                let task = session.downloadTask(with: url)
                download.state.withLock { $0.waiting = waiting; $0.task = task }
                if Task.isCancelled { task.cancel() }
                task.resume()
            }
        } onCancel: {
            download.state.withLock { $0.task }?.cancel()
        }
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        tell(Progress(received: totalBytesWritten, total: totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : nil))
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // The file is gone once this returns.
        let result = Result<URL, any Error> {
            guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateFailure.offline }
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: location, to: target)
            return target
        }
        state.withLock { $0.moved = result }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) { Meter.shared.count(metrics, of: task, as: .other) }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let (waiting, moved) = state.withLock { s in defer { s.waiting = nil; s.task = nil }; return (s.waiting, s.moved) }
        if let error { waiting?.resume(throwing: (error as? URLError)?.code == .cancelled ? CancellationError() : UpdateFailure.offline) }
        else { waiting?.resume(with: moved ?? .failure(UpdateFailure.offline)) }
    }
}
