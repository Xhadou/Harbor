import Foundation

/// YouTube trailers, through the yt-dlp in the app or a newer one it fetched and checked.
public struct Trailers: Sendable {
    let engine: Engine

    public enum Quality: String, Encodable, Sendable {
        case p360 = "360p", p720 = "720p", p1080 = "1080p", best
    }

    /// A trailer saved to a file, kept for two weeks at most.
    public struct Saved: Decodable, Equatable, Sendable {
        public let filePath: String
        /// What it turned out to be, such as "720p".
        public let quality: String
        public let durationSeconds: Int
        public let title: String
        public let sizeBytes: Int64
        public var file: URL { URL(filePath: filePath) }
    }

    /// An address that plays now and for a few hours.
    public struct Live: Decodable, Equatable, Sendable {
        public let url: String
        /// The sound, when it comes by itself; `StreamProxy` joins the two.
        public let audioURL: String?
        public let headers: [String: String]
        public let transcode: Bool

        enum CodingKeys: String, CodingKey { case url, audioURL = "audioUrl", headers, transcode }
    }

    private struct Ask: Encodable { let videoId: String, quality: Quality }

    public func save(_ videoID: String, quality: Quality = .p720) async throws -> Saved {
        try await engine.call("fetch_trailer", Ask(videoId: videoID, quality: quality))
    }

    public func resolve(_ videoID: String, quality: Quality = .p720) async throws -> Live {
        try await engine.call("resolve_youtube_stream", Ask(videoId: videoID, quality: quality))
    }
}
