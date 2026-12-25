import Foundation
import Testing
@testable import HarborKit

/// Made with `tauri signer` and a key pair that signs nothing else.
private enum Signed {
    static let text = Data("a harbor archive".utf8)
    static let key = "dW50cnVzdGVkIGNvbW1lbnQ6IG1pbmlzaWduIHB1YmxpYyBrZXk6IEE2Q0ZDNEQ1Q0Y3ODkxODYKUldTR2tYalAxY1RQcGxtcE9nck5JbVNoclNmWGZpaXNxdHZUaDIvUWllTXppWnRmZFlLYzJqNjQK"
    static let otherKey = "dW50cnVzdGVkIGNvbW1lbnQ6IG1pbmlzaWduIHB1YmxpYyBrZXk6IEJFMTVDNkI3NUY2NkIzMwpSV1F6YS9aMWExemhDMW5EREdQR2Y3MkJxeXlyNGdWNmFMNDdVLzRCSVZ2YXlkOGpYc2NJR2x0eAo="
    static let signature = "dW50cnVzdGVkIGNvbW1lbnQ6IHNpZ25hdHVyZSBmcm9tIHRhdXJpIHNlY3JldCBrZXkKUlVTR2tYalAxY1RQcGsxZFZZa0h2bDIwZWxCNXg3UjUyd2pRMjMva3B3WThTSHNJR3BhekVyY3RXcmFnVUtKa3lTL2hoMHNKQ0c1OUE0eDNrWE9nN3lWM2ozTWxlUkJEZWdZPQp0cnVzdGVkIGNvbW1lbnQ6IHRpbWVzdGFtcDoxNzk3OTAzMDQxCWZpbGU6c21hbGwuYmluCjZENkhMdFhmWnJkdDNuNDJMNk9xSFZ3ckV6U2NjNXNyUHBsaEQ2S21ibFVQSmNOdzhUOHZsRE56Z1pHS3d1b3BCOVVWWU5FNndMMjYyNW80OXRYOEFRPT0K"
}

@Suite struct Blake2bTests {
    /// Python's hashlib over the bytes 0, 1 … 250, 0, 1 …
    @Test(arguments: [
        (0, "786a02f742015903c6c6fd852552d272912f4740e15847618a86e217f71f5419d25e1031afee585313896444934eb04b903a685b1448b755d56f701afe9be2ce"),
        (1, "2fa3f686df876995167e7c2e5d74c4c7b6e48f8068fe0e44208344d480f7904c36963e44115fe3eb2a3ac8694c28bcb4f5a0f3276f2e79487d8219057a506e4b"),
        (127, "b6292669ccd38d5f01caae96ba272c76a879a45743afa0725d83b9ebb26665b731f1848c52f11972b6644f554c064fa90780dbbbf3a89d4fc31f67df3e5857ef"),
        (128, "2319e3789c47e2daa5fe807f61bec2a1a6537fa03f19ff32e87eecbfd64b7e0e8ccff439ac333b040f19b0c4ddd11a61e24ac1fe0f10a039806c5dcc0da3d115"),
        (129, "f59711d44a031d5f97a9413c065d1e614c417ede998590325f49bad2fd444d3e4418be19aec4e11449ac1a57207898bc57d76a1bcf3566292c20c683a5c4648f"),
        (256, "93463ac058b6163eb43be3f5bb32b28541498f4e3366f1effe253ad44e1e076e41c3616046027c82a7124f8f4746668ad10b12e8e25a95ac8f3151df01cd5a93"),
        (1000, "c11e1c0340bd7e5a1b275f1230c962fad215ecb1391486e74e31b960a2f2996381a5fad092da06841d5f26e38f6ecfeaf441acbcd1c2de61aef121e7927175f5"),
        (1048576, "797c6241704933d0c62cea0793db1dd5c65ffd258f8340d394d2cd26b7bf537046ebb5914fb1fae7635ce1f379fb819abc57ad509c015bb4dba4bc981bb1c446"),
    ])
    func matchesThePublishedHash(_ count: Int, _ hex: String) {
        let data = Data((0..<count).map { UInt8($0 % 251) })
        var whole = Blake2b(), parts = Blake2b()
        whole.update(data)
        var rest = data[...]
        while !rest.isEmpty { parts.update(Data(rest.prefix(77))); rest = rest.dropFirst(77) }
        #expect(whole.finish().map { String(format: "%02x", $0) }.joined() == hex)
        #expect(parts.finish().map { String(format: "%02x", $0) }.joined() == hex)
    }
}

@Suite struct MinisignTests {
    private func file(_ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "minisign-\(UUID().uuidString)")
        try data.write(to: url)
        return url
    }

    private func rewritten(_ change: (inout [String]) -> Void) -> String {
        var lines = String(decoding: Data(base64Encoded: Signed.signature)!, as: UTF8.self).split(separator: "\n").map(String.init)
        change(&lines)
        return Data(lines.joined(separator: "\n").utf8).base64EncodedString()
    }

    @Test func acceptsWhatTheKeySigned() throws {
        let url = try file(Signed.text)
        defer { try? FileManager.default.removeItem(at: url) }
        try Minisign(publicKey: Signed.key).check(url, signature: Signed.signature)
    }

    @Test func refusesAChangedFile() throws {
        let url = try file(Signed.text + Data([0]))
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(throws: Minisign.Failure.wrong) { try Minisign(publicKey: Signed.key).check(url, signature: Signed.signature) }
    }

    @Test func refusesAnotherKey() throws {
        let url = try file(Signed.text)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(throws: Minisign.Failure.otherKey) { try Minisign(publicKey: Signed.otherKey).check(url, signature: Signed.signature) }
    }

    @Test func refusesChangedWordsAndOldForms() throws {
        let url = try file(Signed.text)
        defer { try? FileManager.default.removeItem(at: url) }
        let sign = try Minisign(publicKey: Signed.key)
        #expect(throws: Minisign.Failure.wrong) { try sign.check(url, signature: rewritten { $0[2] += "0" }) }
        // Over the file itself rather than its digest, which the current app refuses too.
        #expect(throws: Minisign.Failure.unreadableSignature) {
            try sign.check(url, signature: rewritten { var raw = Data(base64Encoded: $0[1])!; raw[1] = UInt8(ascii: "d"); $0[1] = raw.base64EncodedString() })
        }
        #expect(throws: Minisign.Failure.unreadableSignature) { try sign.check(url, signature: "") }
        #expect(throws: Minisign.Failure.unreadableSignature) { try sign.check(url, signature: "not base64") }
    }

    @Test func theReleasedKeyReads() throws { _ = try Minisign(publicKey: UpdateSource.released.key) }
}

@Suite struct UpdateFeedTests {
    @Test func versionsCompareByNumber() throws {
        #expect(try #require(UpdateVersion("1.0.9")) < #require(UpdateVersion("1.0.53")))
        #expect(try #require(UpdateVersion("1.0.53")) == #require(UpdateVersion("1.0.53")))
        #expect(try #require(UpdateVersion("1.0.53")) < #require(UpdateVersion("2.0.0")))
        for bad in ["", "1", "1.0", "1.0.x", "1.0.-3", "1.0.0.0"] { #expect(UpdateVersion(bad) == nil) }
    }

    @Test func readsTheReleaseFile() throws {
        let json = try JSON(parsing: #"{"version":"v1.0.54","notes":" ","platforms":{"darwin-aarch64":{"url":"https://a/old","signature":"o"},"darwin-aarch64-app":{"url":"https://a/new","signature":"s"}}}"#)
        let release = try #require(UpdateRelease(json: json))
        #expect(release == UpdateRelease(version: "1.0.54", notes: nil, archive: .init(url: URL(string: "https://a/new")!, signature: "s")))
        #expect(try UpdateRelease(json: JSON(parsing: #"{"version":"next"}"#)) == nil)
        let plain = try JSON(parsing: #"{"version":"1.0.54","platforms":{"darwin-aarch64":{"url":"http://a/x","signature":"s"}}}"#)
        #expect(UpdateRelease(json: plain)?.archive == nil)
        #expect(UpdateRelease(json: plain, secure: false)?.archive != nil)
    }

    @Test func offersOnlyWhatIsNewer() async throws {
        let source = UpdateSource(feed: URL(string: "https://feed/latest.json")!, key: "")
        func answer(_ version: String, from mine: String, status: Int = 200) async throws -> String? {
            try await UpdateFeed(source, http: Answer(status: status, text: #"{"version":"\#(version)"}"#)).newer(than: mine)?.version
        }
        #expect(try await answer("1.0.54", from: "1.0.53") == "1.0.54")
        #expect(try await answer("1.0.53", from: "1.0.53") == nil)
        #expect(try await answer("1.0.9", from: "1.0.53") == nil)
        #expect(try await answer("1.0.54", from: "unknown") == nil)
        await #expect(throws: UpdateFailure.offline) { _ = try await answer("1.0.54", from: "1.0.53", status: 404) }
    }

    @Test func onlyTheReleasedAppFollowsTheReleases() {
        #expect(UpdateSource(bundleId: "app.harbor.mac", info: [:])?.feed == UpdateSource.released.feed)
        #expect(UpdateSource(bundleId: "app.harbor.mac.native", info: [:]) == nil)
        #expect(UpdateSource(bundleId: "x", info: ["HarborUpdateFeed": "http://127.0.0.1/a", "HarborUpdateKey": "k"])?.key == "k")
    }

    @Test func eachEditionHasItsFeed() {
        #expect(UpdateSource.released.feed.absoluteString == "https://github.com/Xhadou/Harbor/releases/latest/download/latest-swift.json")
        #expect(UpdateSource.released.other?.absoluteString == "https://github.com/Xhadou/Harbor/releases/latest/download/latest.json")
        let own = ["HarborUpdateFeed": "http://127.0.0.1/a", "HarborUpdateKey": "k"]
        #expect(UpdateSource(bundleId: "x", info: own)?.other == nil)
        #expect(UpdateSource(bundleId: "x", info: own.merging(["HarborUpdateOther": "http://127.0.0.1/b"]) { $1 })?.other?.path == "/b")
    }

    @Test func theOtherEditionIsTheSameOrNewerNeverOlder() async throws {
        let source = UpdateSource(feed: URL(string: "https://feed/latest-swift.json")!, other: URL(string: "https://feed/latest.json"), key: "")
        func answer(_ version: String, over mine: String, _ source: UpdateSource, status: Int = 200) async throws -> String {
            let http = StubHTTP { r in HTTPResponse(r.url.hasSuffix("/latest.json") ? status : 500, #"{"version":"\#(version)"}"#) }
            return try await UpdateFeed(source, http: http).other(than: mine).version
        }
        #expect(try await answer("1.1.0", over: "1.1.0", source) == "1.1.0")
        #expect(try await answer("1.1.1", over: "1.1.0", source) == "1.1.1")
        await #expect(throws: UpdateFailure.older("1.0.55")) { _ = try await answer("1.0.55", over: "1.1.0", source) }
        await #expect(throws: UpdateFailure.offline) { _ = try await answer("1.1.0", over: "1.1.0", source, status: 404) }
        await #expect(throws: UpdateFailure.offline) { _ = try await answer("1.1.0", over: "1.1.0", UpdateSource(feed: source.feed, key: "")) }
    }

    @Test func theListHoldsOnlyReleasesOfThisEdition() async throws {
        func release(_ tag: String, _ assets: String...) -> String { #"{"tag_name":"\#(tag)","assets":[\#(assets.map { #"{"name":"\#($0)"}"# }.joined(separator: ","))]}"# }
        let list = "[" + [release("v1.0.55", "latest.json", "harbor-v1.0.55.dmg"), release("v1.1.0", "latest.json", "latest-swift.json", "Harbor.dmg"), release("tv-v0.11.0", "latest-swift.json"),
                          release("ios-v1.1.0", "Harbor.ipa"), release("v1.2.0", "latest-swift.json"), release("v1.3.0", "latest.json"), #"{"tag_name":"v1.4.0"}"#].joined(separator: ",") + "]"
        let http = StubHTTP { r in
            switch r.url {
            case "https://list": HTTPResponse(200, list)
            case "https://files/v1.1.0/latest-swift.json": HTTPResponse(200, #"{"version":"1.1.0","platforms":{"darwin-aarch64":{"url":"https://a/x","signature":"s"}}}"#)
            default: HTTPResponse(404, "")
            }
        }
        let feed = UpdateFeed(UpdateSource(feed: URL(string: "https://feed")!, key: "", list: URL(string: "https://list"), downloads: URL(string: "https://files")), http: http)
        let all = try await feed.listed()
        #expect(all.map(\.version) == ["1.2.0", "1.1.0"])
        #expect(try await feed.release(all[1]).archive != nil)
        #expect(try await feed.release(all[0]).archive == nil)
    }

    @Test func notesAreTheChangesOnly() {
        let page = "## New\n\n- **Faster** start\n* See [the page](https://x)\n\n## Download\n\nDownload the file"
        #expect(UpdateRelease.lines(page) == ["Faster start", "See the page"])
        #expect(UpdateRelease.lines("# Harbor\nOne thing.\nRequirements: macOS") == ["One thing."])
        #expect(UpdateRelease.lines(nil) == [])
    }
}

private struct Answer: HTTPClient {
    var status: Int, text: String
    func send(_ request: HTTPRequest) async throws -> HTTPResponse { HTTPResponse(status: status, body: Data(text.utf8)) }
}

/// On bundles of its own in a temporary folder: a copy of a small system tool as the app's program.
@Suite struct UpdateInstallerTests {
    private final class Bench {
        let folder = FileManager.default.temporaryDirectory.appending(path: "update-test-\(UUID().uuidString)", directoryHint: .isDirectory)
        var app: URL { folder.appending(path: "Installed.app", directoryHint: .isDirectory) }
        deinit { try? FileManager.default.removeItem(at: folder) }

        func bundle(_ at: URL, id: String = "app.harbor.update.test", version: String, edition: String? = "swift", needs: String = "14.0", signed: Bool = true) throws {
            let program = at.appending(path: "Contents/MacOS/harbor")
            try FileManager.default.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: URL(filePath: "/usr/bin/true"), to: program)
            var info: [String: Any] = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundleExecutable": "harbor",
                                       "CFBundlePackageType": "APPL", "LSMinimumSystemVersion": needs]
            info["HarborEdition"] = edition
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: at.appending(path: "Contents/Info.plist"))
            if signed { try run("/usr/bin/codesign", "--force", "--sign", "-", at.path(percentEncoded: false)) }
        }

        func archive(id: String = "app.harbor.update.test", version: String, edition: String? = "swift", needs: String = "14.0", signed: Bool = true, spoil: Bool = false) throws -> URL {
            let from = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory), new = from.appending(path: "Harbor.app", directoryHint: .isDirectory)
            try bundle(new, id: id, version: version, edition: edition, needs: needs, signed: signed)
            if spoil { try Data("x".utf8).write(to: new.appending(path: "Contents/extra")) }
            let file = from.appending(path: "a.tar.gz")
            try run("/usr/bin/tar", "-czf", file.path(percentEncoded: false), "-C", from.path(percentEncoded: false), "Harbor.app")
            return file
        }

        func installer(_ version: String = "1.0.53") -> UpdateInstaller { UpdateInstaller(app: app, current: version, bundleId: "app.harbor.update.test") }

        private func run(_ tool: String, _ arguments: String...) throws {
            let p = Process()
            p.executableURL = URL(filePath: tool); p.arguments = arguments; p.standardError = FileHandle.nullDevice
            try p.run(); p.waitUntilExit()
            try #require(p.terminationStatus == 0)
        }
    }

    private func version(_ app: URL) -> String? {
        NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
    }

    @Test func takesTheNewVersionAndKeepsTheFolder() async throws {
        let bench = Bench()
        try bench.bundle(bench.app, version: "1.0.53")
        let node = { try FileManager.default.attributesOfItem(atPath: bench.app.path(percentEncoded: false))[.systemFileNumber] as? Int }
        let before = try node()
        let ready = try await bench.installer().prepare(bench.archive(version: "1.0.54"), version: "1.0.54")
        #expect(version(bench.app) == "1.0.53")
        try bench.installer().install(ready)
        #expect(version(bench.app) == "1.0.54")
        #expect(version(ready.app) == "1.0.53")
        #expect(try node() == before)
        try? FileManager.default.removeItem(at: ready.folder)
    }

    /// The feed's own number is not signed: an old release's archive offered as a new one.
    @Test func refusesAnythingButTheReleaseItWasToldOf() async throws {
        let bench = Bench()
        try bench.bundle(bench.app, version: "1.0.53")
        for archive in [
            try bench.archive(version: "1.0.40"), try bench.archive(version: "1.0.53"), try bench.archive(id: "app.other", version: "1.0.54"),
            try bench.archive(version: "1.0.54", edition: "react"), try bench.archive(version: "1.0.54", edition: nil),
            try bench.archive(version: "1.0.54", signed: false), try bench.archive(version: "1.0.54", spoil: true),
        ] {
            await #expect(throws: UpdateFailure.notGenuine) { _ = try await bench.installer().prepare(archive, version: "1.0.54") }
        }
        await #expect(throws: UpdateFailure.notGenuine) { _ = try await bench.installer().prepare(bench.archive(version: "1.0.40"), version: "1.0.40") }
        #expect(version(bench.app) == "1.0.53")
    }

    @Test func changesToTheReactEditionOfTheSameVersionOrANewerOne() async throws {
        let bench = Bench()
        try bench.bundle(bench.app, version: "1.1.0")
        let installer = bench.installer("1.1.0")
        for version in ["1.1.0", "1.1.1"] {
            let ready = try await installer.prepare(bench.archive(version: version, edition: "react"), version: version, for: .edition)
            try FileManager.default.removeItem(at: ready.folder)
        }
        for (version, edition) in [("1.0.55", "react"), ("1.1.0", "swift"), ("1.1.1", nil)] {
            await #expect(throws: UpdateFailure.notGenuine) { _ = try await installer.prepare(bench.archive(version: version, edition: edition), version: version, for: .edition) }
        }
        // Done twice, everything is where it was.
        let ready = try await installer.prepare(bench.archive(version: "1.1.1", edition: "react"), version: "1.1.1", for: .edition)
        try installer.install(ready)
        #expect(version(bench.app) == "1.1.1")
        try installer.install(ready)
        #expect(version(bench.app) == "1.1.0")
        try FileManager.default.removeItem(at: ready.folder)
    }

    @Test func goesBackOnlyToAnEarlierOneOfThisEdition() async throws {
        let bench = Bench()
        try bench.bundle(bench.app, version: "1.2.0")
        let ready = try await bench.installer("1.2.0").prepare(bench.archive(version: "1.1.0"), version: "1.1.0", for: .back)
        try FileManager.default.removeItem(at: ready.folder)
        for (version, edition) in [("1.1.0", "react"), ("1.2.0", "swift"), ("1.3.0", "swift")] {
            await #expect(throws: UpdateFailure.notGenuine) { _ = try await bench.installer("1.2.0").prepare(bench.archive(version: version, edition: edition), version: version, for: .back) }
        }
    }

    // MARK: Opening again

    /// What is opened, and which apps lie there then, with a script in the place of `open`.
    private func reopened(_ name: String, beside: String? = nil, renames: Bool = true, locked: Bool = false) throws -> (opened: String, there: [String]) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "reopen test-\(UUID().uuidString)", directoryHint: .isDirectory), files = FileManager.default
        let apps = folder.appending(path: "apps", directoryHint: .isDirectory), app = apps.appending(path: name, directoryHint: .isDirectory), old = folder.appending(path: "old")
        for f in [app, old] { try files.createDirectory(at: f, withIntermediateDirectories: true) }
        defer {
            try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: apps.path)
            try? files.removeItem(at: folder)
        }
        if let beside { try files.createDirectory(at: apps.appending(path: beside), withIntermediateDirectories: true) }
        if locked { try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: apps.path) }
        let open = folder.appending(path: "open")
        try Data("#!/bin/sh\nprintf '%s\\n' \"$@\" > \"$(dirname \"$0\")/said\"\n".utf8).write(to: open)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: open.path)
        // A process that ends in a moment, as the app does.
        let running = Process()
        running.executableURL = URL(filePath: "/bin/sleep"); running.arguments = ["0.3"]
        try running.run()
        let helper = UpdateInstaller(app: app, current: "1.1.0", bundleId: "x")
            .reopening(after: running.processIdentifier, clearing: old, renames: renames, environment: ["HARBOR_X": "a b"], with: open.path)
        try helper.run()
        Thread.sleep(forTimeInterval: 0.1)
        #expect(files.fileExists(atPath: app.path), "nothing moves while it runs")
        running.waitUntilExit(); helper.waitUntilExit()
        #expect(!files.fileExists(atPath: old.path))
        let said = try String(contentsOf: folder.appending(path: "said"), encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(said.prefix(2) == ["--env", "HARBOR_X=a b"])
        #expect(files.fileExists(atPath: said[2]))
        return (URL(filePath: said[2]).lastPathComponent, try files.contentsOfDirectory(atPath: apps.path).sorted())
    }

    @Test func theFirstNameGivesWayToTheOneItHasNow() throws {
        #expect(try reopened("Harbor Mac.app") == ("Harbor.app", ["Harbor.app"]))
        #expect(try reopened("Harbor Mac.app", beside: "Harbor.app") == ("Harbor Mac.app", ["Harbor Mac.app", "Harbor.app"]))
        #expect(try reopened("Harbor Mac.app", locked: true) == ("Harbor Mac.app", ["Harbor Mac.app"]))
        #expect(try reopened("Harbor Mac.app", renames: false) == ("Harbor Mac.app", ["Harbor Mac.app"]))
        #expect(try reopened("My Harbor.app") == ("My Harbor.app", ["My Harbor.app"]))
        #expect(try reopened("Harbor.app") == ("Harbor.app", ["Harbor.app"]))
    }

    @Test func saysWhatTheNewVersionNeeds() async throws {
        let bench = Bench()
        try bench.bundle(bench.app, version: "1.0.53")
        await #expect(throws: UpdateFailure.system("99.0")) { _ = try await bench.installer().prepare(bench.archive(version: "1.0.54", needs: "99.0"), version: "1.0.54") }
    }

    @Test func leavesAnAppItCannotReplaceAlone() async throws {
        let bench = Bench()
        try bench.bundle(bench.app, version: "1.0.53")
        let path = bench.app.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path) }
        #expect(throws: UpdateFailure.place) { try bench.installer().checkPlace() }
    }
}
