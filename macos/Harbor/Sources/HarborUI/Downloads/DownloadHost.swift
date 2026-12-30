import AppKit
import HarborEngine
import HarborKit
import SwiftUI

/// What the downloads leave to the app they run in, as the Mac does it: one list for all profiles, a folder of the
/// viewer's choice, and the engine to fetch them.
@MainActor
final class DownloadHost {
    private unowned let extras: Extras
    private let dock = DockProgress()

    init(extras: Extras) { self.extras = extras }

    /// Only what a service or peers hold is saved by itself, as in the released app.
    static let savesLinks = false
    let isShared = true, owner: String? = nil
    private var settings: DownloadSettings { DownloadSettings(settings: extras.app.settings) }
    var folder: URL { settings.folder.map { URL(filePath: $0, directoryHint: .isDirectory) } ?? AppPaths.downloads }
    var folderPerTitle: Bool { settings.folderPerTitle }

    /// In the engine's place, for tests.
    var stand: (any FetchesFiles)?
    var fetcher: (any FetchesFiles)? { stand ?? extras.engine().map(EngineFetcher.init) }
    /// Without starting an engine for it.
    var running: (any FetchesFiles)? { stand ?? (Engine.shared.isRunning ? EngineFetcher(engine: .shared) : nil) }
    /// What becomes of one that nobody here stopped: it has to be asked for again.
    let stopped = DownloadItem.Status.interrupted

    func mayAsk(_ d: DownloadItem) async throws -> Bool { true }
    /// An address that has run out is not looked up anew: the viewer picks another source.
    let renews = false
    func renewed(_ d: DownloadItem) async throws -> (source: DownloadSource, headers: [String: String]?)? { nil }

    func words(_ error: any Error) -> String { (error as? OpenFailure).map { _ in tr("No sources found") } ?? (error as? ServerError)?.text ?? error.localizedDescription }

    func show(_ p: DownloadProgress?) { dock.show(p) }

    // MARK: The list, beside the app's other files

    private var file: URL { AppPaths.support.appending(path: "downloads.json") }

    func kept() -> [DownloadItem] {
        guard let data = try? Data(contentsOf: file), let kept = try? JSONDecoder().decode([DownloadItem].self, from: data) else { return [] }
        return kept.map(\.afterRestart)
    }

    func keep(_ all: [DownloadItem]) {
        guard let data = try? JSONEncoder().encode(all) else { return }
        // Links to sources can be private: for this user's eyes only.
        try? data.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}

/// The engine keeps what is unfinished beside its place, and asks its address for the rest.
struct EngineFetcher: FetchesFiles {
    let engine: Engine

    func start(_ r: Downloads.Request) -> AsyncThrowingStream<Downloads.Progress, any Error> { engine.downloads.start(r) }
    func resume(_ id: String, _ file: URL, if wanted: @escaping @MainActor () -> Bool) async -> AsyncThrowingStream<Downloads.Progress, any Error>? { nil }
    func stop(_ id: String) { Task { try? await engine.downloads.cancel(id) } }
    func info(_ file: URL) async throws -> Downloads.FileInfo { try await engine.downloads.info(file) }
    func delete(_ file: URL, playing: URL?, inUse: [URL], expected: Downloads.FileInfo?) async throws {
        try await engine.downloads.delete(file, playing: playing, inUse: inUse, expected: expected)
    }
}

extension DownloadCenter {
    /// Does it, and says what of it didn't work.
    func run(_ act: Act, on items: [DownloadItem]) {
        Task { [desk] in
            guard let said = await each(items.map(\.id), act).message else { return }
            desk.ask { close in ToldDialog(title: tr("Downloads"), text: said, close: close) }
        }
    }

    func reveal(_ d: DownloadItem) {
        guard FileManager.default.fileExists(atPath: d.path) else { return complain(Trouble.missing) }
        NSWorkspace.shared.activateFileViewerSelecting([d.file])
    }

    func complain(_ error: any Error) {
        let alert = NSAlert()
        alert.messageText = tr("Downloads")
        alert.informativeText = error.localizedDescription
        if let window = PlayerModel.window { alert.beginSheetModal(for: window) } else { alert.runModal() }
    }
}

/// A bar over the Dock icon while something downloads.
@MainActor
final class DockProgress {
    private var shown: DownloadProgress?
    private var view: Bar?

    func show(_ p: DownloadProgress?) {
        guard p != shown, let app = NSApp else { return }
        shown = p
        if let p {
            let bar = view ?? Bar(frame: NSRect(origin: .zero, size: app.dockTile.size))
            view = bar
            bar.progress = p
            app.dockTile.contentView = bar
        } else {
            view = nil
            app.dockTile.contentView = nil
        }
        app.dockTile.display()
    }

    private final class Bar: NSView {
        var progress = DownloadProgress(paused: false, ratio: nil)
        override func draw(_ dirty: NSRect) {
            NSApp.applicationIconImage.draw(in: bounds)
            let track = NSRect(x: bounds.width * 0.12, y: bounds.height * 0.13, width: bounds.width * 0.76, height: bounds.height * 0.075)
            NSColor.black.withAlphaComponent(0.65).setFill()
            NSBezierPath(roundedRect: track.insetBy(dx: -1.5, dy: -1.5), xRadius: track.height, yRadius: track.height).fill()
            var full = track
            full.size.width = max(track.height, track.width * (progress.ratio ?? 0))
            NSColor.white.withAlphaComponent(progress.paused ? 0.5 : 1).setFill()
            NSBezierPath(roundedRect: full, xRadius: track.height / 2, yRadius: track.height / 2).fill()
        }
    }
}
