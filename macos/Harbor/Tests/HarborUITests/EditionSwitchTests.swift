import CryptoKit
import Foundation
@testable import HarborKit
import Testing
@testable import HarborUI

/// Changing over to the React edition, against a server on this Mac and apps made for it in a temporary folder.
@MainActor @Suite struct EditionSwitchTests {
    private final class Bench {
        let folder = FileManager.default.temporaryDirectory.appending(path: "edition-test-\(UUID().uuidString)", directoryHint: .isDirectory)
        let key = Curve25519.Signing.PrivateKey()
        var app: URL { folder.appending(path: "Harbor.app", directoryHint: .isDirectory) }
        var file: URL { folder.appending(path: "download/a.tar.gz") }
        var version: String? { NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String }
        var edition: String? { NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))?["HarborEdition"] as? String }

        init() throws { try bundle(app, "1.1.0", "swift") }
        deinit { try? FileManager.default.removeItem(at: folder) }

        private func bundle(_ at: URL, _ version: String, _ edition: String) throws {
            let program = at.appending(path: "Contents/MacOS/harbor")
            try FileManager.default.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: URL(filePath: "/usr/bin/true"), to: program)
            let info = ["CFBundleIdentifier": "app.harbor.edition.test", "CFBundleShortVersionString": version, "CFBundleExecutable": "harbor", "CFBundlePackageType": "APPL", "HarborEdition": edition]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: at.appending(path: "Contents/Info.plist"))
            try run("/usr/bin/codesign", "--force", "--sign", "-", at.path(percentEncoded: false))
        }

        func archive(_ version: String, _ edition: String) throws -> Data {
            let from = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            try bundle(from.appending(path: "Harbor.app", directoryHint: .isDirectory), version, edition)
            try run("/usr/bin/tar", "-czf", from.appending(path: "a").path, "-C", from.path, "Harbor.app")
            return try Data(contentsOf: from.appending(path: "a"))
        }

        private func run(_ tool: String, _ arguments: String...) throws {
            let p = Process()
            p.executableURL = URL(filePath: tool); p.arguments = arguments; p.standardError = FileHandle.nullDevice
            try p.run(); p.waitUntilExit()
            try #require(p.terminationStatus == 0)
        }

        var publicKey: String { Data("untrusted comment: test\n\((Data("Ed12345678".utf8) + key.publicKey.rawRepresentation).base64EncodedString())\n".utf8).base64EncodedString() }

        /// A `.sig` as Tauri's signer writes it.
        func signature(_ data: Data) throws -> String {
            var hash = Blake2b()
            hash.update(data)
            let sign = try key.signature(for: hash.finish()), comment = "made for a test"
            let whole = try key.signature(for: sign + Data(comment.utf8))
            return Data("untrusted comment: x\n\((Data("ED12345678".utf8) + sign).base64EncodedString())\ntrusted comment: \(comment)\n\(whole.base64EncodedString())\n".utf8).base64EncodedString()
        }
    }

    private enum Trouble { case none, cut, signature, edition, reopening }
    private struct Refused: Error {}

    private func change(_ version: String = "1.1.0", _ trouble: Trouble = .none, way: Bool = true, cancel: Bool = false) async throws -> (phase: EditionSwitch.Phase, bench: Bench, reopened: Bool, asked: [String]) {
        let bench = try Bench(), data = try bench.archive(version, trouble == .edition ? "swift" : "react")
        let signature = try bench.signature(trouble == .signature ? data + Data([0]) : data)
        let place = Locked("")
        let server = try await Loopback { r in
            switch r.path {
            case "/latest.json":
                let archive: JSON = ["url": .string(place.withLock { $0 } + "/a"), "signature": .string(signature)]
                return .text(JSON.object(["version": .string(version), "platforms": ["darwin-aarch64": archive]]).serialized, type: "application/json")
            case "/a": return trouble == .cut ? .text("", status: 503) : .init(body: data)
            default: return .text("", status: 404)
            }
        }
        place.withLock { $0 = server.origin }
        let reopened = Locked(false)
        let edition = EditionSwitch(
            source: UpdateSource(feed: URL(string: server.origin + "/latest-swift.json")!, other: URL(string: server.origin + "/latest.json"), key: bench.publicKey),
            installer: UpdateInstaller(app: bench.app, current: "1.1.0", bundleId: "app.harbor.edition.test"), file: bench.file, makeWay: { way }) { _, _ in
                if trouble == .reopening { throw Refused() }
                reopened.withLock { $0 = true }
            }
        let work = edition.start { if cancel { edition.cancel() } }
        #expect((work != nil) == way)
        #expect(edition.start {} == nil, "once is enough")
        await work?.value
        #expect(!FileManager.default.fileExists(atPath: bench.file.path))
        return (edition.phase, bench, reopened.withLock { $0 }, server.requests.map(\.path))
    }

    @Test(arguments: ["1.1.0", "1.1.1"]) func theReactEditionTakesItsPlace(_ version: String) async throws {
        let r = try await change(version)
        #expect(r.phase == .restarting && r.reopened)
        #expect(r.bench.version == version && r.bench.edition == "react")
    }

    @Test func anOlderOneIsNotEvenFetched() async throws {
        let r = try await change("1.0.55")
        #expect(r.phase == .failed(.older("1.0.55"), version: "") && r.bench.edition == "swift")
        #expect(r.asked == ["/latest.json"])
    }

    @Test func whatGoesWrongIsSaidAndLeavesTheAppAsItWas() async throws {
        for (trouble, why) in [(Trouble.cut, UpdateFailure.offline), (.signature, .notGenuine), (.edition, .notGenuine)] {
            let r = try await change("1.1.0", trouble)
            #expect(r.phase == .failed(why, version: "1.1.0") && !r.reopened)
            #expect(r.bench.version == "1.1.0" && r.bench.edition == "swift")
        }
    }

    @Test func anAppThatWouldNotOpenAgainIsPutBack() async throws {
        let r = try await change("1.1.1", .reopening)
        guard case .failed(.install, "1.1.1") = r.phase else { Issue.record("\(r.phase)"); return }
        #expect(r.bench.version == "1.1.0" && r.bench.edition == "swift")
    }

    @Test func cancelledItChangesNothing() async throws {
        let r = try await change(cancel: true)
        #expect(r.phase == .idle && !r.reopened && r.bench.edition == "swift")
    }

    @Test func itWaitsForAnUpdateToBeThrough() async throws {
        let r = try await change(way: false)
        #expect(r.phase == .idle && r.asked.isEmpty && r.bench.edition == "swift")
    }

    /// The other way round: nothing of an update begins, and no note of one is written.
    @Test func noUpdateBeginsMeanwhile() async {
        let store = MemoryStore(), updater = Updater(store: store)
        updater.held = { true }
        #expect(!updater.settled)
        updater.fetch(); updater.install()
        await updater.check(asked: true)
        #expect(updater.phase == .idle && !updater.busy && store.keys.isEmpty)
        updater.held = { false }
        #expect(updater.settled && updater.makeWay())
    }
}
