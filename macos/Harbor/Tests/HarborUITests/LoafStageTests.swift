import AppKit
@testable import HarborKit
import ScreenCaptureKit
import SwiftUI
import Testing
@testable import HarborUI

/// The loader and its opening, looked at in a window: HARBOR_LOAF names the folder the pictures go to.
/// HARBOR_LOAF_ART: the film's picture; HARBOR_LOAF_SIZE: "1200x720"; HARBOR_LOAF_KIND: film, episode, stuck or heavy.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["HARBOR_LOAF"] != nil))
struct LoafStageTests {
    @Observable final class Moment {
        var opens: CFTimeInterval?
        var gone = false
    }

    private struct Page: View {
        let now: Moment, art: String, kind: String

        var body: some View {
            ZStack {
                Color.black
                RemoteImage(art, width: 1200, height: 720).frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity).clipped()
                if !now.gone {
                    let title = TitleRef(id: "tt0017925", type: "movie", name: "The General"), stuck = kind == "stuck"
                    FilmStage(title: title, art: art, line: kind == "film" ? nil : "S1 E3 · The Marietta", alive: !stuck, share: kind == "film" ? nil : stuck ? 0 : 0.62, opens: now.opens, cancel: stuck ? nil : ("Cancel", {})) {
                        if stuck {
                            VStack(spacing: 10) {
                                Text("No peers found").font(Typeface.heading)
                                Text(tr("Couldn't connect to any peers for this torrent. It may be unreachable on your network (some ISPs and VPNs block torrent traffic).")).font(Typeface.lead).foregroundStyle(.white.opacity(0.7)).frame(maxWidth: 440).fixedSize(horizontal: false, vertical: true)
                                HStack { FilmPill("Go back", prominent: false) {}; FilmPill("Try again", prominent: true) {} }.padding(.top, 8)
                            }
                        } else {
                            LoafWords(facts: kind == "film" ? "Connecting" : "Buffering 62% · 14 peers · 6.4 MB/s") {
                                if kind == "heavy" {
                                    Text(tr("This source is slow. Try another.")).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
                                    Text(tr("Heads up: this is a large file for peer-to-peer streaming, so it can take a while to start. A 1080p source or a debrid service will load faster."))
                                        .font(Typeface.small).foregroundStyle(Color(hex: 0xFCD34D).opacity(0.85)).lineSpacing(2).frame(maxWidth: 440).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @Test func look() async throws {
        let env = ProcessInfo.processInfo.environment, folder = URL(filePath: env["HARBOR_LOAF"]!)
        let size = (env["HARBOR_LOAF_SIZE"] ?? "1200x720").split(separator: "x").map { Double($0)! }
        let art = URL(filePath: env["HARBOR_LOAF_ART"]!).absoluteString, now = Moment()
        let window = NSWindow(contentRect: CGRect(x: 40, y: 80, width: size[0], height: size[1]), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Page(now: now, art: art, kind: env["HARBOR_LOAF_KIND"] ?? "film").environment(\.colorScheme, .dark))
        // Covered windows are drawn less often, so its pace is only true in front.
        if env["HARBOR_LOAF_PACE"] == nil { window.orderBack(nil) } else { window.orderFrontRegardless() }
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(400))
        let film = try await Frames(window)
        // Loading, at moments of the loop.
        for t in [0.7, 3.1, 5.2] {
            let at = LoafClock.began + t
            try await Task.sleep(for: .seconds(max(0, at - CACurrentMediaTime())))
            film.want([at], "loading-\(t)")
            try await Task.sleep(for: .milliseconds(250))
        }
        if env["HARBOR_LOAF_KIND"] != "stuck" {
            film.mark()
            let opens = CACurrentMediaTime()
            if env["HARBOR_LOAF_PACE"] == nil { film.want([0.05, 0.15, 0.3, 0.45, 0.6, 0.75, 0.9, 1.05, 1.2, 1.35, 1.5, 1.62].map { opens + $0 }, "open") }
            now.opens = opens
            // What the rest of the app does just then.
            print("commit took \((CACurrentMediaTime() - opens) * 1000) ms")
            try await Task.sleep(for: .seconds(LoafOpening.length))
            print(film.pace)
            now.gone = true
            try await Task.sleep(for: .milliseconds(200))
        }
        try await film.stop(to: folder)
    }

    /// The player itself, with a film (HARBOR_LOAF_FILM) from a server that takes its time.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HARBOR_LOAF_FILM"] != nil)) func play() async throws {
        let env = ProcessInfo.processInfo.environment, folder = URL(filePath: env["HARBOR_LOAF"]!)
        let film = try Data(contentsOf: URL(filePath: env["HARBOR_LOAF_FILM"]!), options: .mappedIfSafe), began = ContinuousClock.now
        let web = try await Loopback { q in
            if ContinuousClock.now - began < .seconds(4) { Thread.sleep(forTimeInterval: 4) }
            return .video(film, q)
        }
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        Household.ownFolder()
        let app = AppModel(environment: ["HARBOR_SERVICE_URL": "http://127.0.0.1:9", "HARBOR_DEV_OUTSIDE": "http://127.0.0.1:9", "HARBOR_DEV_LANGUAGE": "en"], store: MemoryStore(), secrets: MemoryStore())
        app.active = Profile(syncId: "me", name: "Sam", color: "#888888", isPrimary: true, kid: false)
        var title = TitleRef(id: "tt0017925", type: "movie", name: "The General")
        title.background = URL(filePath: env["HARBOR_LOAF_ART"]!).absoluteString
        let window = NSWindow(contentRect: CGRect(x: 40, y: 80, width: 1200, height: 720), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        var request = PlaybackRequest(cloud: title, url: web.origin + "/film.mp4", addon: "Test", file: "The.General.1080p.mp4", startMs: nil)
        request.meta = nil
        window.contentView = NSHostingView(rootView: PlayerScreen(app: app, request: request).environment(\.colorScheme, .dark))
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(600))
        let frames = try await Frames(window)
        if env["HARBOR_LOAF_PACE"] == nil { let now = CACurrentMediaTime(); frames.want((0..<44).map { now + Double($0) * 0.25 }, "play") }
        try await Task.sleep(for: .seconds(11))
        print(frames.pace)
        window.contentView = nil
        try await frames.stop(to: folder)
    }

    private final class Frames: NSObject, SCStreamOutput, @unchecked Sendable {
        private let lock = NSLock(), draws = CIContext()
        private var stream: SCStream?, wanted: [(at: Double, name: String)] = [], kept: [(String, CGImage)] = [], times: [Double] = []

        @MainActor init(_ window: NSWindow) async throws {
            super.init()
            let number = CGWindowID(window.windowNumber), all = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            guard let w = all.windows.first(where: { $0.windowID == number }) else { throw CancellationError() }
            let c = SCStreamConfiguration()
            c.width = Int(window.frame.width) * 2; c.height = Int(window.frame.height) * 2
            c.minimumFrameInterval = CMTime(value: 1, timescale: 120); c.queueDepth = 8; c.showsCursor = false
            let s = SCStream(filter: SCContentFilter(desktopIndependentWindow: w), configuration: c, delegate: nil)
            try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: DispatchQueue(label: "frames"))
            try await s.startCapture()
            stream = s
        }

        func want(_ at: [Double], _ name: String) { lock.withLock { wanted += at.enumerated().map { ($1, at.count == 1 ? name : name + String(format: "-%02d", $0)) } } }
        func mark() { lock.withLock { times = [] } }
        var pace: String {
            let t = lock.withLock { times }, gaps = zip(t, t.dropFirst()).map { ($1 - $0) * 1000 }
            return "\(t.count) frames, longest gap \(gaps.max() ?? 0) ms, over 25 ms: " + zip(t, gaps).filter { $1 > 25 }.map { String(format: "%.0f at %.2f", $1, $0 - t[0]) }.joined(separator: ", ")
        }

        func stream(_ stream: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType) {
            guard let a = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
                  let raw = a[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete, let buffer = b.imageBuffer else { return }
            let at = CMSampleBufferGetPresentationTimeStamp(b).seconds
            lock.withLock {
                times.append(at)
                guard let i = wanted.firstIndex(where: { $0.at <= at }) else { return }
                var image: CGImage?
                let c = CIImage(cvImageBuffer: buffer)
                image = draws.createCGImage(c, from: c.extent)
                if let image { kept.append((wanted.remove(at: i).name, image)) }
            }
        }

        @MainActor func stop(to folder: URL) async throws {
            try await stream?.stopCapture()
            for (name, image) in lock.withLock({ kept }) { try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appending(path: name + ".png")) }
        }
    }
}
