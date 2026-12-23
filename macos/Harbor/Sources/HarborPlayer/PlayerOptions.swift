import Foundation

/// How a player is set up. Options mpv only reads at start live here; everything else is a property
/// that can change while playing.
public struct PlayerConfiguration: Sendable {
    public enum Video: Sendable {
        /// Drawn by `MPVLayer` through the render API.
        case render
        /// Decoded and thrown away: tests and audio-only use.
        case none
    }

    public var video: Video
    public var audio: Bool
    /// Hardware decoding for the render path; ignored without video.
    public var hwdec: String
    /// Applied last, so they win over the defaults (the Advanced setting's free-form options).
    public var extra: [(String, String)]
    /// `PlayerState.preloaded` says which tracks a file starts with.
    public var asksForTracks = false

    public init(video: Video = .render, audio: Bool = true, hwdec: String = "videotoolbox", extra: [(String, String)] = [], asksForTracks: Bool = false) {
        self.video = video
        self.audio = audio
        self.hwdec = hwdec
        self.extra = extra
        self.asksForTracks = asksForTracks
    }

    /// No picture, no sound: what the tests run with.
    public static let headless = PlayerConfiguration(video: .none, audio: false)

    /// What mpv is told before `mpv_initialize`, in order. Mirrors the current Mac app's start
    /// (src-tauri/src/mpv.rs) for a regular, non-live stream.
    public var options: [(String, String)] {
        var o: [(String, String)] = [
            ("title", "Harbor"),
            ("audio-client-name", "Harbor"),
            ("terminal", "no"),
            ("input-default-bindings", "no"),
            ("input-vo-keyboard", "no"),
            ("input-media-keys", "no"),
            ("input-cursor", "no"),
            ("osd-level", "0"),
            ("volume-max", "600"),
            ("sub-codepage", "utf-8"),
            ("ytdl", "no"),
            ("idle", "yes"),
            ("keep-open", "no"),
        ]
        switch video {
        case .render:
            o += [
                ("vo", "libmpv"),
                ("hwdec", hwdec),
                ("force-window", "no"),
                // The render callback wakes at the frame's time instead of ahead of it, so
                // mpv_render_context_render never sleeps inside the draw.
                ("video-timing-offset", "0"),
                ("background-color", "#000000"),
            ]
        case .none:
            o += [("vo", "null"), ("hwdec", "no")]
        }
        if !audio {
            o.append(("ao", "null"))
        } else if ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 27 {
            // macOS 27 can reject planar CoreAudio formats, forcing mpv onto AVFoundation, which
            // can stall when the speed changes.
            o.append(("audio-format", "float"))
        }
        o += [
            // Stream cache: RAM only, never the disk (mpv's disk cache grows with everything played).
            ("cache", "yes"),
            ("cache-on-disk", "no"),
            ("cache-secs", "30"),
            ("cache-pause", "yes"),
            ("cache-pause-initial", "no"),
            ("cache-pause-wait", "1"),
            ("demuxer-max-bytes", "128MiB"),
            ("demuxer-max-back-bytes", "32MiB"),
            ("demuxer-readahead-secs", "30"),
            ("stream-buffer-size", "16MiB"),
            ("network-timeout", "20"),
            // libcurl ignores network-timeout; FFmpeg's networking honours it and the reconnects.
            ("curl-enabled", "no"),
            ("stream-lavf-o", "reconnect=1,reconnect_on_network_error=1,reconnect_on_http_error=429,reconnect_delay_max=10,reconnect_delay_total_max=60"),
            // Sidecar subtitles beside local files show up in the track list; none is picked
            // until Harbor applies the profile's language choice.
            ("sub-auto", "all"),
            ("sid", "no"),
            ("secondary-sid", "no"),
            ("sub-font-provider", "auto"),
            ("sub-font", "sans-serif"),
            ("sub-ass-shaper", "complex"),
            ("embeddedfonts", "yes"),
        ]
        return o + extra
    }
}
