import Foundation

/// Serves a stream from loopback, so that a player which cannot send the headers a source needs,
/// or join its separate sound, can play it.
public struct StreamProxy: Sendable {
    let engine: Engine

    public struct Source: Encodable, Equatable, Sendable {
        public var url: String
        /// Sent to this source only; another host it redirects to does not get them.
        public var headers: [String: String]
        /// The sound, when it comes from an address of its own.
        public var audioURL: String?
        /// Fetches this much at once, before the player asks.
        public var prebufferBytes: Int?
        /// Has ffmpeg make an MPEG-TS stream of it.
        public var transcode = false
        public var profile: TranscodeProfile?

        public init(_ url: String, headers: [String: String] = [:], audioURL: String? = nil, prebufferBytes: Int? = nil) {
            self.url = url
            self.headers = headers
            self.audioURL = audioURL
            self.prebufferBytes = prebufferBytes
        }

        enum CodingKeys: String, CodingKey {
            case url, headers, audioURL = "audioUrl", prebufferBytes, transcode, profile
        }
    }

    public struct Session: Decodable, Equatable, Sendable, Identifiable {
        public let id: String
        /// What the player opens.
        public let url: String
        enum CodingKeys: String, CodingKey { case id = "sessionId", url }
    }

    public func open(_ source: Source) async throws -> Session {
        try await engine.call("proxy_register", ["args": source])
    }

    /// Sessions nobody fetches from are also dropped after a while.
    public func close(_ session: Session) async throws {
        try await engine.run("proxy_unregister", ["sessionId": session.id])
    }

    /// The address one of the measured addons redirects to, so the player can seek without asking
    /// the addon each time. Nil for any other address, and when it could not be found in time.
    public func resolveRedirect(_ url: String) async throws -> String? {
        try await engine.call("resolve_playback_redirect", ["url": url])
    }
}

public struct TranscodeProfile: Encodable, Equatable, Sendable {
    public var maxHeight = 1080
    public var forceH264 = true
    public var forceAAC = true
    public var forceStereo = true
    public var fragmentedMP4 = false
    public var maxVideoKbps: Int?

    public init() {}

    enum CodingKeys: String, CodingKey {
        case maxHeight = "max_height", forceH264 = "force_h264", forceAAC = "force_aac"
        case forceStereo = "force_stereo", fragmentedMP4 = "fragmented_mp4", maxVideoKbps = "max_video_kbps"
    }
}
