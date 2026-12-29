import Foundation

/// Saves films and episodes. An unfinished one is kept beside its place as "….part" and goes on
/// from there the next time.
public struct Downloads: Sendable {
    let engine: Engine

    public struct Request: Sendable {
        public enum Media: String, Encodable, Sendable { case video, audio }

        /// One of your own; a download is cancelled and reported by it.
        public var id: String
        public var url: String
        public var destination: URL
        public var headers: [String: String]
        /// Sets what is too small to be the real thing.
        public var media: Media

        public init(id: String = UUID().uuidString, url: String, destination: URL, headers: [String: String] = [:], media: Media = .video) {
            self.id = id
            self.url = url
            self.destination = destination
            self.headers = headers
            self.media = media
        }
    }

    public enum Progress: Equatable, Sendable {
        /// `resumed` is what an earlier try left.
        case started(resumed: Int64, total: Int64?)
        case received(Int64, total: Int64?)
        case finished(Int64)
        case cancelled(Int64)
        case failed(EngineError)
    }

    /// As the engine reports it.
    struct Report: Decodable {
        let kind: String
        let total: Int64?
        let resumed: Int64?
        let received: Int64?
        let message: String?

        var progress: Progress? {
            switch kind {
            case "started": .started(resumed: resumed ?? 0, total: total)
            case "progress": .received(received ?? 0, total: total)
            case "done": .finished(received ?? 0)
            case "canceled": .cancelled(received ?? 0)
            // The answer to the call says it with the private parts taken out.
            default: nil
            }
        }
    }

    /// Downloads while the stream is read, and ends after `finished` or `cancelled`; a failure is
    /// thrown. Cancelling the task that reads it cancels the download.
    public func start(_ request: Request) -> AsyncThrowingStream<Progress, any Error> {
        AsyncThrowingStream { stream in
            let id = request.id
            let isNew = engine.state.withLock { state in
                guard state.downloads[id] == nil else { return false }
                state.downloads[id] = { stream.yield($0) }
                return true
            }
            guard isNew else {
                stream.finish(throwing: EngineError("This download is already running."))
                return
            }
            stream.onTermination = { [engine] reason in
                guard case .cancelled = reason else { return }
                Task { try? await Downloads(engine: engine).cancel(id) }
            }
            // On its own: the reader's cancellation asks the engine to stop, and this waits for it.
            Task.detached { [engine] in
                var failure: (any Error)?
                do {
                    try await engine.run("download_start", Start(request))
                } catch {
                    failure = error
                }
                engine.state.withLock { _ = $0.downloads.removeValue(forKey: id) }
                stream.finish(throwing: failure)
            }
        }
    }

    public func cancel(_ id: String) async throws { try await engine.run("download_cancel", ["id": id]) }

    public struct FileInfo: Decodable, Equatable, Sendable {
        public let exists: Bool
        /// Not a folder and not a link.
        public let isFile: Bool
        public let canonicalPath: String?

        public init(exists: Bool, isFile: Bool, canonicalPath: String?) { self.exists = exists; self.isFile = isFile; self.canonicalPath = canonicalPath }
    }

    public func info(_ file: URL) async throws -> FileInfo {
        try await engine.call("download_file_info", ["path": file.path(percentEncoded: false)])
    }

    /// Deletes one downloaded file; a missing one is no error. Folders, links, the file that plays
    /// and those in `inUse` are refused. The player is not the engine's, so `playing` has to be
    /// named here. With `expected`, from `info`, a file that was swapped meanwhile is refused too.
    public func delete(_ file: URL, playing: URL?, inUse: [URL] = [], expected: FileInfo? = nil) async throws {
        struct Delete: Encodable { let path: String, expectedCanonicalPath: String?, protectedPaths: [String] }
        try await engine.run("download_delete_file", Delete(
            path: file.path(percentEncoded: false),
            expectedCanonicalPath: expected?.canonicalPath,
            protectedPaths: (inUse + [playing].compactMap(\.self)).map { $0.path(percentEncoded: false) }
        ))
    }

    private struct Start: Encodable {
        let id: String, url: String, dest: String, headers: [String: String], mediaKind: Request.Media

        init(_ request: Request) {
            id = request.id
            url = request.url
            dest = request.destination.path(percentEncoded: false)
            headers = request.headers
            mediaKind = request.media
        }
    }
}
