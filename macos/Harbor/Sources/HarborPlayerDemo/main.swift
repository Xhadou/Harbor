import AppKit
import HarborKit
import HarborPlayer
import SwiftUI

// HarborPlayerDemo <file> [--stats] [--smooth] [--quit-after <seconds>]
// Plays a file in a window so the picture can be checked by eye. --stats prints mpv's frame
// counters every two seconds; --quit-after closes the window (mid-play) after that long.

struct Overlay: View {
    let player: Player
    var state: PlayerState { player.state }

    var body: some View {
        ZStack(alignment: .bottom) {
            PlayerVideoView(player: player).ignoresSafeArea()
            HStack(spacing: 16) {
                Button(state.paused ? "Play" : "Pause") { player.togglePause() }
                Text("\(clock(state.position)) / \(clock(state.duration ?? 0))").monospacedDigit()
                Text(chapter).foregroundStyle(.secondary)
                if state.waiting { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .glassEffect(.regular, in: .capsule)
            .padding(32)
        }
    }

    private var chapter: String {
        state.chapters.last { $0.startMs <= state.positionMs }?.title ?? ""
    }

    private func clock(_ seconds: Double) -> String {
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

@MainActor
final class Demo: NSObject, NSWindowDelegate {
    let player = Player()
    let window = NSWindow(
        contentRect: NSRect(x: 200, y: 200, width: 1280, height: 720),
        styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
        backing: .buffered, defer: false)

    func start(file: String, stats: Bool, quitAfter: Double?) {
        window.title = "Harbor Player"
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: Overlay(player: player))
        window.makeKeyAndOrderFront(nil)
        player.load(file)
        if CommandLine.arguments.contains("--smooth") { player.smooth(true) }
        if stats {
            Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
                Task { @MainActor in await self.printStats() }
            }
        }
        if let quitAfter {
            DispatchQueue.main.asyncAfter(deadline: .now() + quitAfter) { self.window.performClose(nil) }
        }
    }

    private func printStats() async {
        var line = "window \(window.windowNumber)"
        for name in ["time-pos", "frame-drop-count", "vo-delayed-frame-count", "mistimed-frame-count", "hwdec-current", "estimated-vf-fps",
                     "display-sync-active", "display-fps", "estimated-display-fps", "vsync-jitter", "vsync-ratio", "avsync", "video-speed-correction", "audio-speed-correction"] {
            line += " \(name)=\(await player.property(name) ?? "-")"
        }
        print(line)
        fflush(stdout)
    }

    func windowWillClose(_ notification: Notification) {
        // Close mid-play: mpv and the GL side are freed off the main thread, then the app quits.
        Task { @MainActor in
            await player.shutdown()
            print("closed cleanly")
            fflush(stdout)
            NSApp.terminate(nil)
        }
    }
}

let args = CommandLine.arguments
guard args.count > 1 else {
    FileHandle.standardError.write(Data("usage: HarborPlayerDemo <file> [--stats] [--smooth] [--quit-after <seconds>]\n".utf8))
    exit(2)
}
let quitAfter = args.firstIndex(of: "--quit-after").flatMap { args.indices.contains($0 + 1) ? Double(args[$0 + 1]) : nil }
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let demo = Demo()
demo.start(file: args[1], stats: args.contains("--stats"), quitAfter: quitAfter)
app.run()
