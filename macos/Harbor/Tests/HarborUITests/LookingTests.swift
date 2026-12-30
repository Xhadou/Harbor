import AppKit
import Foundation
@testable import HarborKit
import ScreenCaptureKit
import SwiftUI
import Testing
@testable import HarborUI

/// Play looks for a source by itself: how long it waits for the addon the video was last played from.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(2)))
struct LookingTests {
    private nonisolated static let episode = SourcesRequest(title: TitleRef(id: "tt1234567", type: "series", name: "Severance"), videoId: "tt1234567:2:3", auto: AutoPick(last: true, best: true))

    private nonisolated static func stream(_ release: String, _ n: Int = 0, hash: Bool = false) -> String {
        let link = hash ? #""infoHash":"\#(String(repeating: "0", count: 40 - "\(n)".count) + "\(n)")""# : #""url":"https://x.test/\#(release)/\#(n).mkv""#
        return #"{"name":"Addon 1080p","title":"\#(release)\n💾 2.\#(n % 90) GB",\#(link)}"#
    }

    /// Harbor with these addons, asked for by name; `answers` says what one has, and may take its time.
    private func app(_ names: [String], _ answers: @escaping @Sendable (String) -> [String]) async throws -> (AppModel, Loopback) {
        let web = try await Loopback { q in
            .text(#"{"streams":[\#(answers(String(q.path.split(separator: "/")[0])).joined(separator: ","))]}"#, type: "application/json")
        }
        Household.ownFolder()
        let app = AppModel(environment: ["HARBOR_SERVICE_URL": "http://127.0.0.1:9", "HARBOR_DEV_OUTSIDE": "http://127.0.0.1:9", "HARBOR_DEV_LANGUAGE": "en"], store: MemoryStore(), secrets: MemoryStore())
        app.active = Profile(syncId: "me", name: "Sam", color: "#888888", isPrimary: true, kid: false)
        app.settings = ["instantPlay": true, "rememberLastStream": true, "keepSourceNextEpisode": true]
        app.addons = names.map { Addon(base: "\(web.origin)/\($0)", name: $0, resources: [.init(name: "stream", types: nil, prefixes: nil)], id: $0) }
        return (app, web)
    }

    private func played(_ release: String, from addon: String, _ app: AppModel) {
        var s = AddonStream(addonId: addon, addonName: addon)
        s.title = release; s.url = "https://x.test/old.mkv"
        SourceHistory(app.store).note(PlayedSource(StreamParser.parse(s)), profile: "me", title: "tt1234567", season: 2, episode: 3, locks: false)
    }

    private func look(_ app: AppModel) async -> (took: Double, from: String?) {
        let desk = SourceDesk(), began = ContinuousClock.now
        await desk.run(Self.episode, model: app, partial: false, auto: Self.episode.auto)
        return ((ContinuousClock.now - began) / .seconds(1), desk.order.first?.parsed.stream.addonId)
    }

    @Test func theAddonOfLastTimeIsNotWaitedForWithoutEnd() async throws {
        let (app, _web) = try await app(["quick", "last"]) { name in
            if name == "last" { sleep(40) }
            return [Self.stream("Severance.S02E03.1080p.WEB-DL.H264-\(name == "last" ? "FLUX" : "NTb")")]
        }
        played("Severance.S02E03.1080p.WEB-DL.H264-FLUX", from: "last", app)
        let (took, from) = await look(app)
        // Five seconds here; a busy machine takes longer, but not until the other has answered.
        #expect(from == "quick" && took < 30, "\(took) s")
        _ = _web
    }

    /// Every addon has answered, and a debrid service that says nothing is all that is waited for.
    private func beforeASlowService(_ house: Household, _ work: (AppModel) async throws -> Void) async throws {
        house.cloud.withLock { $0.also = { r in if r.path.contains("api.torbox.app/") { sleep(12); return .text("{}") } else { return nil } } }
        let web = try await house.serve(), set = try await house.tv(web)
        #expect(try await set.vault.writeSealedSetting(house.me.syncId, "tbKey", "sam"))
        let addon = try await Loopback { _ in .text(#"{"streams":[\#(Self.stream("⚡ Severance.S02E03.1080p.WEB-DL.H264-NTb"))]}"#, type: "application/json") }
        let app = try await house.app(web, on: house.me)
        for (k, v) in [("instantPlay", true), ("rememberLastStream", true)] { app.change(k, .bool(v)) }
        app.addons = [Addon(base: "\(addon.origin)/quick", name: "quick", resources: [.init(name: "stream", types: nil, prefixes: nil)], id: "quick")]
        #expect(await app.extras.debrids.current().slugs == [.tb])
        try await work(app)
        withExtendedLifetime((web, addon)) {}
    }

    @Test func aSlowServiceDoesNotHoldUpWhatCanStart() async throws {
        try await beforeASlowService(Household()) { app in
            let (took, from) = await look(app)
            #expect(from == "quick" && took < 11, "\(took) s")
        }
    }

    @Test func theListShowsAtOnceWhileAServiceIsSlow() async throws {
        try await beforeASlowService(Household()) { app in
            let desk = SourceDesk(), run = Task { await desk.run(Self.episode, model: app, partial: false, auto: Self.episode.auto) }
            try await Task.sleep(for: .seconds(1.2))
            desk.leaveToViewer()
            try await Task.sleep(for: .seconds(1.5))
            #expect(desk.found.raw == 1 && desk.gaveUp)
            run.cancel()
        }
    }

    /// Not a check: how evenly the page moves in a window while many sources come in.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HARBOR_MEASURE"] != nil)) func measure() async throws {
        let (app, _web) = try await app((0..<6).map { "a\($0)" } + ["last"]) { name in
            let i = name == "last" ? 7 : Int(name.dropFirst())!
            usleep(UInt32(400_000 * i))
            return (0..<400).map { Self.stream("Severance.S02E03.\(["1080p", "2160p", "720p"][$0 % 3]).WEB-DL.H264-G\($0)", i * 1000 + $0, hash: $0 % 2 == 0) }
        }
        played("Severance.S02E03.1080p.WEB-DL.H264-FLUX", from: "last", app)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        var r = Self.episode
        r.title.background = Self.picture()
        if ProcessInfo.processInfo.environment["HARBOR_LOGO"] != nil { r.title.logo = Self.picture() }
        let desk = SourceDesk(), window = NSWindow(contentRect: NSRect(x: 60, y: 60, width: 1512, height: 860), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: LookingPage(request: r, desk: desk, cancel: {}))
        window.orderFrontRegardless()
        try await Task.sleep(for: .seconds(1.5))
        let film = try await WindowFilm(window)
        try await Task.sleep(for: .seconds(2.5))
        film.mark("quiet")
        var gaps: [Double] = []
        let beat = Task { @MainActor in
            var last = ContinuousClock.now
            while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(4)); let now = ContinuousClock.now; gaps.append((now - last) / .milliseconds(1)); last = now }
        }
        await desk.run(r, model: app, partial: false, auto: r.auto)
        film.mark("searching")
        if let to = ProcessInfo.processInfo.environment["HARBOR_PICTURE"] { try await film.picture(window, to: to) }
        beat.cancel()
        await film.stop()
        window.close()
        print("MEASURE", film.report, "from", desk.order.first?.parsed.stream.addonId ?? "-", "main held:", gaps.filter { $0 > 12 }.map { Int($0) })
        _ = _web
    }

    /// Something with edges, as a still of a film has.
    private static func picture() -> String {
        let url = FileManager.default.temporaryDirectory.appending(path: "looking-\(UUID().uuidString).png")
        let c = CGContext(data: nil, width: 1280, height: 720, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        for i in 0..<60 { c.setFillColor(CGColor(red: Double(i % 7) / 7, green: Double(i % 5) / 5, blue: Double(i % 3) / 3, alpha: 1)); c.fill(CGRect(x: i * 53 % 1200, y: i * 97 % 700, width: 160, height: 120)) }
        try? NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])?.write(to: url)
        return url.absoluteString
    }
}

/// Which frames of a window came out new, and when.
private final class WindowFilm: NSObject, SCStreamOutput, @unchecked Sendable {
    private var stream: SCStream?
    private let lock = NSLock()
    private var times: [Double] = [], parts: [(String, [Double])] = []

    @MainActor func picture(_ window: NSWindow, to path: String) async throws {
        let number = CGWindowID(window.windowNumber), all = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let w = all.windows.first(where: { $0.windowID == number }) else { return }
        let c = SCStreamConfiguration()
        c.width = 1512; c.height = 888; c.showsCursor = false
        let i = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w), configuration: c)
        try NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(filePath: path))
    }

    @MainActor init(_ window: NSWindow) async throws {
        super.init()
        let number = CGWindowID(window.windowNumber), all = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let w = all.windows.first(where: { $0.windowID == number }) else { throw CancellationError() }
        let c = SCStreamConfiguration()
        c.width = 1512; c.height = 860; c.minimumFrameInterval = CMTime(value: 1, timescale: 120); c.queueDepth = 8; c.showsCursor = false
        let s = SCStream(filter: SCContentFilter(desktopIndependentWindow: w), configuration: c, delegate: nil)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: DispatchQueue(label: "film"))
        try await s.startCapture()
        stream = s
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let a = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = a[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete else { return }
        lock.withLock { times.append(CMSampleBufferGetPresentationTimeStamp(b).seconds) }
    }

    func mark(_ name: String) { lock.withLock { parts.append((name, times)); times = times.suffix(1) } }
    func stop() async { try? await stream?.stopCapture() }

    var report: String {
        parts.map { name, t in
            let gaps = zip(t.dropFirst(), t).map { ($0 - $1) * 1000 }, long = gaps.filter { $0 > 25 }
            let span = max((t.last ?? 0) - (t.first ?? 0), 0.001)
            return "\(name): \(Int(Double(gaps.count) / span)) new pictures a second, \(long.count) gaps over 25 ms, the longest \(Int(gaps.max() ?? 0)) ms;"
        }.joined(separator: " ")
    }
}
