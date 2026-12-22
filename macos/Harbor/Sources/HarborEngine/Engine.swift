import CHarborEngine
import Foundation
import Synchronization

/// Harbor's Rust helpers: torrents, the stream proxy, downloads, casting, trailers, seek-bar
/// pictures and Discord. The process has one engine; its work runs on threads of its own. Wait for
/// `stop()` before the app quits: an mpv or ffmpeg it started could outlive the app otherwise.
///
/// Cancelling a task that waits for an answer ends the wait. The engine finishes what it was
/// asked, except a download, which stops.
public final class Engine: Sendable {
    public static let shared = Engine()

    /// False in a build made without the Rust library (macos/scripts/build-engine.sh).
    public static var isBuilt: Bool { harbor_engine_is_linked() }

    public struct Configuration: Encodable, Sendable {
        /// For what outlives the cache.
        public var dataDirectory: URL
        /// Torrent pieces, the engine's options and a newer yt-dlp.
        public var cacheDirectory: URL
        public var downloadDirectory: URL
        /// The yt-dlp in the app. Without one it is looked for in Contents/Helpers.
        public var ytDlp: URL?
        public var torrentsEnabled = true
        /// Opens the torrent session when something first asks for it.
        public var deferTorrents = false
        /// For tests: everything listens on loopback, torrents use no tracker, DHT or port mapping
        /// of their own, and nothing is fetched at start.
        public var isolated = false
        /// Writes the helpers' notes to stderr, with addresses and tokens taken out.
        public var log = false

        public init(dataDirectory: URL, cacheDirectory: URL, downloadDirectory: URL) {
            self.dataDirectory = dataDirectory
            self.cacheDirectory = cacheDirectory
            self.downloadDirectory = downloadDirectory
        }

        enum CodingKeys: String, CodingKey {
            case dataDirectory = "dataDir", cacheDirectory = "cacheDir", downloadDirectory = "downloadDir"
            case ytDlp, torrentsEnabled, deferTorrents, isolated, log
        }

        public func encode(to encoder: any Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            // Paths, not file URLs.
            try values.encode(dataDirectory.path(percentEncoded: false), forKey: .dataDirectory)
            try values.encode(cacheDirectory.path(percentEncoded: false), forKey: .cacheDirectory)
            try values.encode(downloadDirectory.path(percentEncoded: false), forKey: .downloadDirectory)
            try values.encodeIfPresent(ytDlp?.path(percentEncoded: false), forKey: .ytDlp)
            try values.encode(torrentsEnabled, forKey: .torrentsEnabled)
            try values.encode(deferTorrents, forKey: .deferTorrents)
            try values.encode(isolated, forKey: .isolated)
            try values.encode(log, forKey: .log)
        }
    }

    public enum Event: Sendable {
        /// Also delivered by the stream `Downloads.start` returned.
        case download(id: String, Downloads.Progress)
        case thumbnail(Thumbnails.Picture)
    }

    struct State {
        var running = false
        var waiting: [UInt64: CheckedContinuation<Data, any Error>] = [:]
        var listeners: [UUID: AsyncStream<Event>.Continuation] = [:]
        var downloads: [String: @Sendable (Downloads.Progress) -> Void] = [:]
    }

    let state = Mutex(State())
    private let lastCall = Atomic<UInt64>(0)

    private init() {}

    // MARK: Areas

    public var torrents: TorrentEngine { TorrentEngine(engine: self) }
    public var proxy: StreamProxy { StreamProxy(engine: self) }
    public var downloads: Downloads { Downloads(engine: self) }
    public var casting: Casting { Casting(engine: self) }
    public var trailers: Trailers { Trailers(engine: self) }
    public var thumbnails: Thumbnails { Thumbnails(engine: self) }
    public var discord: DiscordPresence { DiscordPresence(engine: self) }
    public var subtitleSync: SubtitleSync { SubtitleSync(engine: self) }

    // MARK: Life

    public var isRunning: Bool { state.withLock { $0.running } }

    /// Returns at once; the servers open behind it and calls wait for them.
    public func start(_ configuration: Configuration) throws {
        guard Self.isBuilt else { throw EngineError.notBuilt }
        let json = String(decoding: try JSONEncoder().encode(configuration), as: UTF8.self)
        let refusal = harbor_engine_start(json, { _, id, ok, json in
            Engine.shared.answered(id, ok, Data(bytes: json, count: strlen(json)))
        }, { _, name, json in
            Engine.shared.happened(String(cString: name), Data(bytes: json, count: strlen(json)))
        }, nil)
        if let refusal {
            defer { harbor_engine_free_string(refusal) }
            throw EngineError(answer: String(cString: refusal))
        }
        state.withLock { $0.running = true }
    }

    /// Closes the servers and ends the helper processes; returns once that is done. Everything
    /// still waiting fails with `EngineError.stopped`. The engine can be started again.
    public func stop() async {
        guard Self.isBuilt else { return }
        let id = nextCall()
        state.withLock { $0.running = false }
        // Not cancellable: whoever quits needs the helpers gone.
        _ = try? await withCheckedThrowingContinuation { (done: CheckedContinuation<Data, any Error>) in
            state.withLock { $0.waiting[id] = done }
            if !harbor_engine_stop(id) { take(id)?.resume(throwing: EngineError.notRunning) }
        }
        let left = state.withLock { state in
            // Not what a new start has been asked meanwhile.
            let old = state.waiting.keys.filter { $0 < id }
            return old.compactMap { state.waiting.removeValue(forKey: $0) }
        }
        for waiting in left { waiting.resume(throwing: EngineError.stopped) }
    }

    /// What happens from now on. Every call gives a stream of its own, which goes on over a stop
    /// and a new start.
    public var events: AsyncStream<Event> {
        AsyncStream(bufferingPolicy: .bufferingNewest(512)) { listener in
            let id = UUID()
            state.withLock { $0.listeners[id] = listener }
            listener.onTermination = { [self] _ in state.withLock { _ = $0.listeners.removeValue(forKey: id) } }
        }
    }

    // MARK: Calls

    struct NoArguments: Encodable {}

    func run(_ method: String, _ arguments: some Encodable = NoArguments()) async throws {
        _ = try await ask(method, arguments)
    }

    func call<Answer: Decodable>(_ method: String, _ arguments: some Encodable = NoArguments()) async throws -> Answer {
        try Self.decoder.decode(Answer.self, from: await ask(method, arguments))
    }

    private func ask(_ method: String, _ arguments: some Encodable) async throws -> Data {
        guard Self.isBuilt else { throw EngineError.notBuilt }
        let json = String(decoding: try JSONEncoder().encode(arguments), as: UTF8.self)
        try Task.checkCancellation()
        let id = nextCall()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { answer in
                state.withLock { $0.waiting[id] = answer }
                if !harbor_engine_call(id, method, json) {
                    take(id)?.resume(throwing: EngineError.notRunning)
                } else if Task.isCancelled {
                    // Cancelled before there was a continuation to end.
                    take(id)?.resume(throwing: CancellationError())
                }
            }
        } onCancel: {
            take(id)?.resume(throwing: CancellationError())
        }
    }

    private func nextCall() -> UInt64 { lastCall.add(1, ordering: .relaxed).newValue }

    /// Whoever takes a continuation resumes it, so each is resumed once.
    private func take(_ id: UInt64) -> CheckedContinuation<Data, any Error>? {
        state.withLock { $0.waiting.removeValue(forKey: id) }
    }

    private func answered(_ id: UInt64, _ ok: Bool, _ json: Data) {
        guard let waiting = take(id) else { return }
        if ok {
            waiting.resume(returning: json)
        } else {
            let text = (try? JSONDecoder().decode(String.self, from: json)) ?? "internal error"
            waiting.resume(throwing: EngineError(answer: text))
        }
    }

    // MARK: Events

    private struct DownloadEvent: Decodable {
        let id: String
        let event: Downloads.Report
    }

    private func happened(_ name: String, _ json: Data) {
        switch name {
        case "download":
            guard let update = try? Self.decoder.decode(DownloadEvent.self, from: json),
                  let progress = update.event.progress
            else { return }
            state.withLock { $0.downloads[update.id] }?(progress)
            tell(.download(id: update.id, progress))
        case "thumb-ready":
            guard let ready = try? Self.decoder.decode(Thumbnails.Ready.self, from: json) else { return }
            tell(.thumbnail(ready.picture))
        default:
            break
        }
    }

    private func tell(_ event: Event) {
        for listener in state.withLock({ Array($0.listeners.values) }) { listener.yield(event) }
    }

    /// The commands answer in snake_case, a few in camelCase; this reads both.
    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }
}
