import Foundation
import Testing
@testable import HarborEngine

/// What needs no engine: the JSON on both sides and the errors.
struct ShapesTests {
    private func json(_ value: some Encodable) throws -> NSDictionary {
        try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? NSDictionary)
    }

    @Test func errorsKeepTheirCode() {
        let coded = EngineError(answer: "ROKU_ECP_BLOCKED: this Roku rejected the request.")
        #expect(coded.code == "ROKU_ECP_BLOCKED")
        #expect(coded.localizedDescription == "this Roku rejected the request.")
        #expect(EngineError(answer: "HTTP 404").code == nil)
        #expect(EngineError(answer: "load: refused") == EngineError("load: refused"))
        #expect(EngineError(answer: "engine stopped") == .stopped)
    }

    @Test func directoriesAreSentAsPaths() throws {
        var configuration = Engine.Configuration(
            dataDirectory: URL(filePath: "/tmp/a b"), cacheDirectory: URL(filePath: "/tmp/c"), downloadDirectory: URL(filePath: "/tmp/d")
        )
        configuration.isolated = true
        #expect(try json(configuration) == [
            "dataDir": "/tmp/a b", "cacheDir": "/tmp/c", "downloadDir": "/tmp/d",
            "torrentsEnabled": true, "deferTorrents": false, "isolated": true, "log": false,
        ])
    }

    @Test func anActivityIsWrittenAsTheEngineReadsIt() throws {
        var activity = DiscordPresence.Activity(details: "A fixture", state: "S1 E2")
        activity.start = Date(timeIntervalSince1970: 1_000)
        activity.posterURL = "https://harbor.example/a.jpg"
        activity.partySize = 2
        activity.buttons = [.init(label: "Open", url: "https://harbor.example")]
        #expect(try json(activity) == [
            "activityType": "watching", "details": "A fixture", "state": "S1 E2", "startTs": 1_000,
            "posterUrl": "https://harbor.example/a.jpg", "paused": false, "partySize": [2, 2],
            "buttons": [["label": "Open", "url": "https://harbor.example"]],
        ])
    }

    @Test func subtitlesAndProfilesAreWrittenAsTheEngineReadsThem() throws {
        #expect(try json(Casting.Subtitle.embedded(2)) == ["kind": "embedded", "src_index": 2])
        #expect(try json(Casting.SubtitleStyle()) == [
            "font_size": 24, "font_color": "#FFFFFF", "border_color": "#000000", "border_size": 2, "margin_y": 40, "align_x": "center",
        ])
        #expect(try json(TranscodeProfile()) == [
            "max_height": 1080, "force_h264": true, "force_aac": true, "force_stereo": true, "fragmented_mp4": false,
        ])
    }

    @Test func trailersAreRead() throws {
        let saved = try Engine.decoder.decode(Trailers.Saved.self, from: Data("""
        {"file_path":"/tmp/a b.mp4","stream_url":null,"quality":"720p","duration_seconds":61,"title":"A fixture","size_bytes":4096}
        """.utf8))
        #expect(saved.file.lastPathComponent == "a b.mp4")
        #expect(saved.durationSeconds == 61)
        // The names of headers are not ours to change.
        let live = try Engine.decoder.decode(Trailers.Live.self, from: Data("""
        {"url":"https://v.example","audio_url":"https://a.example","headers":{"user_agent":"x"},"transcode":false}
        """.utf8))
        #expect(live.audioURL == "https://a.example")
        #expect(live.headers == ["user_agent": "x"])
    }

    @Test(.enabled(if: !Engine.isBuilt)) func aBuildWithoutTheLibrarySaysSo() async {
        let directory = URL(filePath: "/tmp")
        #expect(throws: EngineError.notBuilt) {
            try Engine.shared.start(.init(dataDirectory: directory, cacheDirectory: directory, downloadDirectory: directory))
        }
        await #expect(throws: EngineError.notBuilt) { try await Engine.shared.torrents.list() }
        await Engine.shared.stop()
    }
}
