import Foundation

/// Plays on a television or speaker: Chromecast, DLNA, Roku and AirPlay. One at a time.
public struct Casting: Sendable {
    let engine: Engine

    public struct Device: Codable, Equatable, Hashable, Sendable, Identifiable {
        public enum Kind: String, Codable, Sendable { case chromecast, dlna, roku, airplay }

        public var id: String
        public var name: String
        public var host: String
        public var port: Int
        public var model: String?
        public var kind: Kind
        /// Where DLNA and Roku receivers take their orders.
        public var controlURL: String?
        public var audioOnly: Bool

        public init(id: String, name: String, host: String, port: Int, model: String? = nil, kind: Kind, controlURL: String? = nil, audioOnly: Bool = false) {
            self.id = id
            self.name = name
            self.host = host
            self.port = port
            self.model = model
            self.kind = kind
            self.controlURL = controlURL
            self.audioOnly = audioOnly
        }

        enum CodingKeys: String, CodingKey {
            case id, name, host, port, model, kind, controlURL = "controlUrl", audioOnly
        }
    }

    /// Drawn into the picture by ffmpeg.
    public struct Subtitle: Encodable, Equatable, Sendable {
        let kind: String
        let url: String?
        let index: Int?
        let format: String?

        /// An address or a path; `format` is srt, vtt, ass or ssa.
        public static func file(_ url: String, format: String? = nil) -> Subtitle {
            Subtitle(kind: "external", url: url, index: nil, format: format)
        }

        /// The n-th subtitle stream of the film itself, counted by ffmpeg.
        public static func embedded(_ index: Int) -> Subtitle {
            Subtitle(kind: "embedded", url: nil, index: index, format: nil)
        }

        enum CodingKeys: String, CodingKey { case kind, url, index = "src_index", format }
    }

    public struct SubtitleStyle: Encodable, Equatable, Sendable {
        public enum Alignment: String, Encodable, Sendable { case left, center, right }

        public var fontSize = 24
        public var color = "#FFFFFF"
        public var borderColor = "#000000"
        public var borderSize = 2
        public var bottomMargin = 40
        public var alignment = Alignment.center

        public init() {}

        enum CodingKeys: String, CodingKey {
            case fontSize = "font_size", color = "font_color", borderColor = "border_color"
            case borderSize = "border_size", bottomMargin = "margin_y", alignment = "align_x"
        }
    }

    public struct Media: Equatable, Sendable {
        public var url: String
        public var headers: [String: String] = [:]
        public var title: String?
        public var poster: String?
        /// Such as "video/mp4". A type that starts with "audio/" is played as music.
        public var contentType: String?
        /// Seconds from the beginning.
        public var start: Double = 0
        public var subtitle: Subtitle?
        public var subtitleStyle = SubtitleStyle()
        /// Has ffmpeg convert the film even where the receiver might take it as it is.
        public var transcode = false
        public var profile: TranscodeProfile?
        /// Sends the sound alone, to a DLNA speaker.
        public var soundOnly = false
        /// Which sound of the film a speaker plays, counted by ffmpeg from 0.
        public var audioTrack: Int?
        /// Has a speaker begin paused.
        public var paused = false

        public init(_ url: String, title: String? = nil) {
            self.url = url
            self.title = title
        }
    }

    public struct Status: Decodable, Equatable, Sendable {
        public enum State: Equatable, Sendable {
            case playing, paused, buffering, idle, other(String)
        }

        public let position: Double
        public let state: State
        public let connected: Bool
        /// Set when a speaker gets converted sound, such as "mp3".
        public let transportCodec: String?

        enum CodingKeys: String, CodingKey {
            case position = "positionSec", state = "playerState", connected, transportCodec
        }

        public init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            position = try values.decode(Double.self, forKey: .position)
            state = switch try values.decode(String.self, forKey: .state) {
            case "PLAYING": .playing
            case "PAUSED": .paused
            case "BUFFERING": .buffering
            case "IDLE": .idle
            case let name: .other(name)
            }
            connected = try values.decode(Bool.self, forKey: .connected)
            transportCodec = try values.decodeIfPresent(String.self, forKey: .transportCodec)
        }
    }

    /// Looks around the network for about five seconds.
    public func discover() async throws -> [Device] { try await engine.call("cast_discover") }

    /// Starts playing on the device, in place of what was cast before.
    public func load(_ media: Media, on device: Device) async throws {
        try await engine.run("cast_load", Load(media, device))
    }

    public func play() async throws { try await engine.run("cast_play") }
    public func pause() async throws { try await engine.run("cast_pause") }
    public func seek(to seconds: Double) async throws { try await engine.run("cast_seek", ["sec": seconds]) }
    public func stop() async throws { try await engine.run("cast_stop") }

    /// Nil when nothing is being cast or the receiver has gone.
    public func status() async throws -> Status? { try await engine.call("cast_status") }

    /// Whether ffmpeg is there, which films no receiver takes as they are need.
    public func canConvert() async throws -> Bool { try await engine.call("cast_ffmpeg_present") }

    /// This Mac's address on the network, when it has one.
    public func networkAddress() async throws -> String? { try await engine.call("lan_ip") }

    // MARK: The torrent server for other devices

    public struct ServerStatus: Decodable, Equatable, Sendable {
        public let running: Bool
        public let port: Int?
        public let lastError: String?
    }

    public func serverStatus() async throws -> ServerStatus { try await engine.call("cast_server_status") }
    public func startServer() async throws { try await engine.run("cast_server_restart") }
    public func stopServer() async throws { try await engine.run("cast_server_stop") }

    private struct Load: Encodable {
        let host: String, port: Int, kind: Device.Kind, controlUrl: String?
        let url: String, headers: [String: String], title: String?, poster: String?, contentType: String?
        let startTimeSec: Double, transcode: Bool, profile: TranscodeProfile?
        let subtitle: Subtitle?, subStyle: SubtitleStyle?
        let audioOnly: Bool, audioTrackOrdinal: Int?, audioStartPaused: Bool

        init(_ media: Media, _ device: Device) {
            host = device.host
            port = device.port
            kind = device.kind
            controlUrl = device.controlURL
            url = media.url
            headers = media.headers
            title = media.title
            poster = media.poster
            contentType = media.contentType
            startTimeSec = media.start
            transcode = media.transcode
            profile = media.profile
            subtitle = media.subtitle
            subStyle = media.subtitle == nil ? nil : media.subtitleStyle
            audioOnly = media.soundOnly
            audioTrackOrdinal = media.audioTrack
            audioStartPaused = media.paused
        }
    }
}
