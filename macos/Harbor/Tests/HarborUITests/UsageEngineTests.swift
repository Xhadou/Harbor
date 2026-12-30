import Foundation
import HarborEngine
@testable import HarborKit
@testable import HarborUI
import Testing

extension Households {
    /// Storage and Data usage with the engine itself: a torrent made, seeded and saved on this Mac. Needs
    /// `macos/scripts/build-engine.sh --tests`.
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(3)))
    struct UsageEngineTests {
        nonisolated static let seeder = URL(filePath: #filePath).appending(path: "../../../../HarborEngine/lib/loopback_seed").standardizedFileURL
        private struct Seed: Decodable {
            struct File: Decodable { let path: String, length: Int64 }
            let infoHash: String, tracker: String, files: [File]
        }

        @Test(.enabled(if: Engine.isBuilt && FileManager.default.isExecutableFile(atPath: seeder.path))) func aTorrentIsSavedCountedAndClearedAway() async throws {
            let house = Household(), me = house.me, web = try await house.serve(), store = MemoryStore(), secrets = MemoryStore()
            try? FileManager.default.removeItem(at: AppPaths.support.appending(path: "downloads.json"))
            house.signIn(store, secrets)
            let app = AppModel(environment: ["HARBOR_SERVICE_URL": web.origin, "HARBOR_DEV_OUTSIDE": web.origin, "HARBOR_DEV_LANGUAGE": "en", "HARBOR_DEV_ISOLATED": "1",
                                             "HARBOR_DEV_SETTINGS": #"{"homeMode":"classic","heroFeed":"classic","torrentsDisabled":false,"directTorrentStream":true}"#], store: store, secrets: secrets)
            try await house.until { app.accountRead > 0 }
            app.enter(me)
            try await house.until { app.phase == .main && app.browse != nil && app.libraryIsOurs && !app.homeLoading }
            let extras = app.extras, center = extras.downloads, desk = extras.storage, usage = extras.usage
            desk.leave(); usage.leave()
            await usage.reset()

            let process = Process(), (input, output) = (Pipe(), Pipe())
            process.executableURL = Self.seeder
            process.arguments = [FileManager.default.temporaryDirectory.appending(path: "seed-\(UUID().uuidString)").path]
            process.standardInput = input; process.standardOutput = output
            try process.run()
            defer { try? input.fileHandleForWriting.close() }
            var line = Data()
            for try await byte in output.fileHandleForReading.bytes { if byte == 10 { break }; line.append(byte) }
            let seed = try JSONDecoder().decode(Seed.self, from: line)

            var s = AddonStream(addonId: "a", addonName: "Ember"); s.name = "1080p"; s.infoHash = seed.infoHash; s.sources = ["tracker:\(seed.tracker)"]
            let id = try #require(center.add(TitleRef(id: "tt1", type: "movie", name: "Low Tide"), video: nil, videoId: "tt1", source: StreamParser.parse(s)))
            try await house.until { center[id].map { !$0.active } ?? true }
            let saved = try #require(center[id])
            #expect(saved.status == .done && FileManager.default.fileExists(atPath: saved.path), "\(saved.error ?? "")")
            let film = try #require(seed.files.first { $0.length == saved.received })

            // The engine tells what came, and it counts once, as the download it was.
            await usage.gather()
            let sum = usage.sum(.today)
            #expect((sum.kinds[.download] ?? 0) >= film.length && (sum.kinds[.download] ?? 0) < film.length * 2 && (sum.kinds[.film] ?? 0) == 0)
            #expect(usage.titles(.today).map(\.name) == ["Low Tide"])

            // One that was only watched stays in the cache until it is cleared.
            let torrents = try await extras.torrents(evenIfOff: true)
            let t = try await torrents.add(magnet: "magnet:?xt=urn:btih:\(seed.infoHash)", trackers: [seed.tracker]), file = try #require(t.files.first { $0.path == film.path })
            try await torrents.select(file: file.index, of: t.infoHash)
            _ = try await URLSession(configuration: .ephemeral).data(from: #require(URL(string: t.streamURL(for: file.index))))
            await desk.measure()
            #expect((desk.parts.first { $0.id == .streams }?.bytes ?? 0) >= film.length)
            #expect(!desk.streamsInUse)
            #expect(await desk.clear([.streams]))
            #expect((desk.parts.first { $0.id == .streams }?.bytes ?? 0) < film.length)
            #expect(try await torrents.list().isEmpty)
            #expect(FileManager.default.fileExists(atPath: saved.path))

            #expect(await desk.clear([.downloads]))
            #expect(center[id] == nil && !FileManager.default.fileExists(atPath: saved.path))
            await extras.stop()
        }
    }
}
