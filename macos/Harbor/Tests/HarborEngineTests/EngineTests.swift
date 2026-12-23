import CryptoKit
import Foundation
import Testing
@testable import HarborEngine

/// The engine itself, through the typed calls. Everything stays on this Mac: servers and receivers
/// are fakes on loopback, the torrent is made and seeded here.
@Suite(.serialized, .enabled(if: Engine.isBuilt, "macos/scripts/build-engine.sh has not been run"))
struct EngineTests {
    static let macos = URL(filePath: #filePath).appending(path: "../../../..").standardizedFileURL
    /// Each checkout its own: two that test at once would empty the other's.
    static let home = URL(filePath: "/private/tmp/harbor-engine-swift-\(String(macos.path.utf8.reduce(UInt32(5381)) { $0 &* 33 &+ UInt32($1) }, radix: 16))")
    static let seeder = macos.appending(path: "HarborEngine/lib/loopback_seed")

    static let configuration: Engine.Configuration = {
        try? FileManager.default.removeItem(at: home)
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        var configuration = Engine.Configuration(
            dataDirectory: home.appending(path: "data"),
            cacheDirectory: home.appending(path: "cache"),
            downloadDirectory: home.appending(path: "downloads")
        )
        // Stands in for yt-dlp: slow for one trailer, without an answer for the rest.
        let ytDlp = home.appending(path: "yt-dlp")
        try? "#!/bin/sh\ncase \"$*\" in *slow*) exec sleep 20 ;; esac\necho 'ERROR: private video' >&2\nexit 1\n"
            .write(to: ytDlp, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: ytDlp.path())
        configuration.ytDlp = ytDlp
        configuration.isolated = true
        return configuration
    }()

    let engine = Engine.shared

    init() throws {
        if !engine.isRunning { try engine.start(Self.configuration) }
    }

    private func bytes(_ count: Int) -> Data { Data((0 ..< count).map { UInt8($0 * 7 % 251) }) }

    private func get(_ url: String, range: String? = nil) async throws -> (Data, Int) {
        var request = URLRequest(url: try #require(URL(string: url)))
        if let range { request.setValue(range, forHTTPHeaderField: "Range") }
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    private func eventually(_ what: String, within limit: Duration = .seconds(20), _ check: () async throws -> Bool) async throws {
        let end = ContinuousClock.now + limit
        while try await !check() {
            guard ContinuousClock.now < end else {
                Issue.record("timed out waiting for \(what)")
                return
            }
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    // MARK: Life

    @Test(.timeLimit(.minutes(1))) func stopsWithWorkOpenAndStartsAgain() async throws {
        let silent = try await Loopback { _ in nil }
        #expect(throws: EngineError("the engine is already running")) { try engine.start(Self.configuration) }
        let download = Task {
            for try await _ in engine.downloads.start(.init(url: silent.origin, destination: Self.home.appending(path: "never.mp4"))) {}
        }
        try await eventually("the request") { !silent.requests.isEmpty }
        await engine.stop()
        await #expect(throws: EngineError.stopped) { try await download.value }
        #expect(!engine.isRunning)
        await #expect(throws: EngineError.notRunning) { try await engine.torrents.list() }
        await engine.stop()

        try engine.start(Self.configuration)
        try await eventually("the torrent engine") { try await engine.torrents.status().ready }
        #expect(try await engine.torrents.list().isEmpty)
    }

    @Test(.timeLimit(.minutes(1))) func aCancelledTaskStopsWaiting() async throws {
        let slow = Task { try await engine.trailers.save("slow") }
        try await Task.sleep(for: .milliseconds(200))
        let asked = ContinuousClock.now
        slow.cancel()
        await #expect(throws: CancellationError.self) { try await slow.value }
        #expect(ContinuousClock.now - asked < .seconds(2))
        // One that was cancelled before it asked.
        let late = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await engine.torrents.list()
        }
        await #expect(throws: CancellationError.self) { try await late.value }
        #expect(try await engine.torrents.list().isEmpty)
    }

    // MARK: Areas

    @Test func proxyServesASourceThatWantsHeaders() async throws {
        let film = bytes(100_000)
        let host = try await Loopback { request in
            request.headers["x-fixture"] == "yes" ? .video(film, request) : .text("no", status: 403)
        }
        let session = try await engine.proxy.open(.init("\(host.origin)/film.mp4", headers: ["X-Fixture": "yes"]))
        let (part, status) = try await get(session.url, range: "bytes=500-1499")
        #expect(status == 206)
        #expect(part == film[500 ..< 1500])
        try await engine.proxy.close(session)
        #expect(try await get(session.url).1 == 404)
        #expect(try await engine.proxy.resolveRedirect(host.origin) == nil)
    }

    @Test func downloadsReportAndGoOn() async throws {
        let film = bytes(800_000)
        let host = try await Loopback { .video(film, $0) }
        let place = Self.home.appending(path: "downloads/film.mp4")
        try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        try film.prefix(200_000).write(to: place.appendingPathExtension("part"))

        let events = engine.events
        var steps: [Downloads.Progress] = []
        for try await step in engine.downloads.start(.init(id: "film", url: "\(host.origin)/film.mp4", destination: place)) {
            steps.append(step)
        }
        #expect(steps.first == .started(resumed: 200_000, total: 800_000))
        #expect(steps.last == .finished(800_000))
        #expect(try Data(contentsOf: place) == film)
        #expect(host.requests.first?.headers["range"] == "bytes=200000-")
        // The same is told to whoever listens to everything.
        for await case .download("film", .finished) in events { break }

        let info = try await engine.downloads.info(place)
        #expect(info.isFile)
        await #expect(throws: EngineError.self) { try await engine.downloads.delete(place, playing: place) }
        await #expect(throws: EngineError.self) { try await engine.downloads.delete(place, playing: nil, inUse: [place]) }
        try await engine.downloads.delete(place, playing: nil, expected: info)
        #expect(try await !engine.downloads.info(place).exists)
    }

    @Test(.timeLimit(.minutes(1))) func downloadsFailAndCancel() async throws {
        let place = Self.home.appending(path: "downloads/other.mp4")
        let refusing = try await Loopback { _ in .text("gone", status: 410) }
        await #expect(throws: EngineError("HTTP 410")) {
            for try await _ in engine.downloads.start(.init(url: refusing.origin, destination: place)) {}
        }

        let silent = try await Loopback { _ in nil }
        let request = Downloads.Request(id: "silent", url: silent.origin, destination: place)
        let first = Task {
            var steps: [Downloads.Progress] = []
            for try await step in engine.downloads.start(request) { steps.append(step) }
            return steps
        }
        try await eventually("the request") { !silent.requests.isEmpty }
        await #expect(throws: EngineError.self) { for try await _ in engine.downloads.start(request) {} }
        try await engine.downloads.cancel("silent")
        #expect(try await first.value == [.cancelled(0)])

        // Cancelling the task that reads it does the same.
        let events = engine.events
        let second = Task { for try await _ in engine.downloads.start(request) {} }
        try await eventually("the second request") { silent.requests.count == 2 }
        second.cancel()
        for await case .download("silent", .cancelled) in events { break }
        try await eventually("its end") { engine.state.withLock { $0.downloads.isEmpty } }
    }

    @Test func castsToAFakeSpeakerAndTelevision() async throws {
        let playlist = try await Loopback { _ in .text("#EXTM3U\n", type: "application/vnd.apple.mpegurl") }
        var film = Casting.Media("\(playlist.origin)/main.m3u8", title: "A fixture")
        film.start = 30
        #expect(try await engine.casting.status() == nil)

        let roku = try await Loopback { request in
            switch request.path {
            case "/query/apps": .text(#"<apps><app id="782875">Media Assistant</app></apps>"#)
            case "/query/media-player": .text(#"<player error="false" state="pause"><position>31000 ms</position></player>"#)
            default: .text("")
            }
        }
        func television(_ origin: String) -> Casting.Device {
            .init(id: "roku", name: "Fixture", host: "127.0.0.1", port: 1, kind: .roku, controlURL: "\(origin)/")
        }
        try await engine.casting.load(film, on: television(roku.origin))
        let status = try #require(try await engine.casting.status())
        #expect(status.position == 31)
        #expect(status.state == .paused)
        #expect(status.connected)
        try await engine.casting.stop()
        #expect(roku.requests.contains { $0.path.hasPrefix("/launch/782875?") && $0.path.contains("startMS=30000") })

        let bare = try await Loopback { $0.path == "/query/apps" ? .text("<apps></apps>") : .text("", status: 404) }
        do {
            try await engine.casting.load(film, on: television(bare.origin))
            Issue.record("a Roku without the channel was accepted")
        } catch let error as EngineError {
            #expect(error.code == "ROKU_MEDIA_ASSISTANT_MISSING")
        }

        let dlna = try await Loopback { _ in .text("<Envelope></Envelope>") }
        let speaker = Casting.Device(id: "tv", name: "Fixture", host: "127.0.0.1", port: 1, kind: .dlna, controlURL: "\(dlna.origin)/control")
        film.start = 0
        try await engine.casting.load(film, on: speaker)
        try await engine.casting.seek(to: 90)
        try await engine.casting.stop()
        #expect(dlna.requests.first?.body.contains("main.m3u8") == true)
        #expect(dlna.requests.contains { $0.body.contains("0:01:30") || $0.body.contains("00:01:30") })
        #expect(try await engine.casting.status() == nil)
    }

    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/mpv")), .timeLimit(.minutes(1)))
    func thumbnailsFollowAsEvents() async throws {
        let film = Self.macos.appending(path: "Harbor/Tests/HarborPlayerTests/Fixtures/Test.Show.S01E02.mkv")
        let events = engine.events
        let session = try await engine.thumbnails.open(film.path(percentEncoded: false))
        try await session.prepare()
        if try await session.picture(at: 20.3) == nil {
            for await case let .thumbnail(picture) in events where picture.session == session.id && picture.jpeg != nil {
                #expect(picture.time == Thumbnails.time(near: 20.3))
                break
            }
        }
        let jpeg = try #require(try await session.picture(at: 20))
        #expect(jpeg.starts(with: [0xFF, 0xD8]))
        try await engine.thumbnails.stop()
    }

    @Test func trailersSayWhyThereIsNone() async throws {
        do {
            _ = try await engine.trailers.save("fixture")
            Issue.record("there is no trailer")
        } catch let error as EngineError {
            #expect(error.message.contains("requires account access"))
        }
    }

    /// Never switched on here: that would show it in the Discord of whoever runs the tests.
    @Test func discordTakesAnActivity() async throws {
        var activity = DiscordPresence.Activity(details: "A fixture")
        activity.start = .now
        activity.partySize = 2
        try await engine.discord.show(activity)
        try await engine.discord.clear()
    }

    private struct Seed: Decodable {
        struct File: Decodable { let path: String, length: Int64, sha256: String }
        let infoHash: String, magnet: String, tracker: String, files: [File]
    }

    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: seeder.path())), .timeLimit(.minutes(3)))
    func streamsATorrentSeededHere() async throws {
        let process = Process()
        let (input, output) = (Pipe(), Pipe())
        process.executableURL = Self.seeder
        process.arguments = [Self.home.appending(path: "seed").path()]
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        // It seeds until its input closes.
        defer { try? input.fileHandleForWriting.close() }
        var line = Data()
        for try await byte in output.fileHandleForReading.bytes {
            if byte == UInt8(ascii: "\n") { break }
            line.append(byte)
        }
        let seed = try JSONDecoder().decode(Seed.self, from: line)

        let torrents = engine.torrents
        let torrent = try await torrents.add(magnet: seed.magnet, trackers: [seed.tracker])
        #expect(torrent.infoHash == seed.infoHash)
        #expect(!torrent.alreadyManaged)
        #expect(Set(torrent.files.map(\.path)) == Set(seed.files.map(\.path)))
        #expect(try await torrents.list().first?.paused == true)

        let file = try #require(torrent.files.first { $0.name == "Episode 01.mkv" })
        let expected = try #require(seed.files.first { $0.path == file.path })
        try await torrents.select(file: file.index, of: torrent.infoHash)
        let (film, _) = try await get(torrent.streamURL(for: file.index))
        #expect(SHA256.hash(data: film).map { String(format: "%02x", $0) }.joined() == expected.sha256)
        try await eventually("the whole episode") {
            let stats = try await torrents.stats(of: torrent.infoHash, file: file.index)
            return stats.streamLen == file.length && stats.streamProgress == file.length
        }

        try await torrents.pause(torrent.infoHash)
        #expect(try await torrents.list().first?.paused == true)
        try await torrents.resume(torrent.infoHash)
        try await torrents.remove(torrent.infoHash, deleteFiles: true)
        #expect(try await torrents.list().isEmpty)
        let status = try await torrents.setOptions(.init(retentionHours: 24, maxGigabytes: 10))
        #expect(status.ready)
    }
}
