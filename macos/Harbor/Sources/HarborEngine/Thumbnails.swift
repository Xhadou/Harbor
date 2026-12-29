import Foundation

/// Pictures for the seek bar, taken from the film by a second mpv. One film at a time, a picture
/// every two seconds of it.
public struct Thumbnails: Sendable {
    let engine: Engine
    static let spacing = 2.0

    public struct Picture: Equatable, Sendable {
        public let session: String
        /// The time it stands for: `Thumbnails.time(near:)` of what was asked.
        public let time: Double
        /// A JPEG; nil when there is none to be had here.
        public let jpeg: Data?
    }

    struct Ready: Decodable {
        let session: String
        let bucket: Int
        let uri: String?

        var picture: Picture {
            Picture(session: session, time: Double(bucket) * Thumbnails.spacing, jpeg: uri.flatMap(Thumbnails.jpeg))
        }
    }

    /// The film the pictures come from, until another is opened.
    public struct Session: Sendable, Identifiable {
        let engine: Engine
        public let id: String

        /// Starts the second mpv before it is needed.
        public func prepare() async throws { try await engine.run("thumbs_spawn_eager") }

        /// The picture if it is there. Otherwise nil, and it follows as `Engine.Event.thumbnail`.
        public func picture(at seconds: Double) async throws -> Data? {
            struct Get: Encodable { let timeSec: Double, session: String }
            let uri: String? = try await engine.call("thumbs_get", Get(timeSec: seconds, session: id))
            return uri.flatMap(Thumbnails.jpeg)
        }

        /// Takes pictures while nothing else is wanted: these first, then along the whole film when
        /// its length is given. An empty list stops that. `helpers`: how many more mpv work on it.
        public func prefetch(_ times: [Double], duration: Double? = nil, helpers: Int = 0) async throws {
            struct Prefetch: Encodable { let session: String, times: [Double], durationSec: Double?, helpers: Int }
            try await engine.run("thumbs_prefetch", Prefetch(session: id, times: times, durationSec: duration, helpers: helpers))
        }
    }

    /// `film` is what the player plays: an address or a path.
    public func open(_ film: String, headers: [String: String] = [:]) async throws -> Session {
        struct Open: Encodable { let url: String, headers: [String: String] }
        return Session(engine: engine, id: try await engine.call("thumbs_set_url", Open(url: film, headers: headers)))
    }

    public func stop() async throws { try await engine.run("thumbs_stop") }

    public static func time(near seconds: Double) -> Double { (seconds / spacing).rounded() * spacing }

    static func jpeg(_ uri: String) -> Data? {
        uri.firstIndex(of: ",").flatMap { Data(base64Encoded: String(uri[uri.index(after: $0)...])) }
    }
}
