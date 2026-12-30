import AppKit
import HarborKit
import HarborPlayer
import Observation

/// One recording: a second connection to the channel, written to a file as it comes (dvr.rs).
struct Recording: Identifiable {
    enum State { case recording, done, failed }
    let id = UUID()
    var channelId: String
    var channel: String
    var programme: String?
    var file: URL
    var seconds: Int
    var started = Date()
    var bytes = 0
    var elapsed = 0
    var state = State.recording

    var share: Double { seconds > 0 ? min(1, Double(elapsed) / Double(seconds)) : 0 }
    var left: Int { max(0, seconds - elapsed) }
}

/// Records channels, whatever else the app does meanwhile. Each has an mpv of its own without
/// picture or sound: it reads the stream as the player does, and keeps it as sent.
@MainActor
@Observable
final class Recorder {
    private(set) var all: [Recording] = []
    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private var players: [UUID: Player] = [:]
    @ObservationIgnored private var ticking: Task<Void, Never>?
    @ObservationIgnored private var awake: NSObjectProtocol?

    init(app: AppModel) { self.app = app }

    static let folderKey = "harbor.dvr.lastDir"

    /// The released app's own folder until another is picked.
    var folder: URL {
        if let kept = app.store.string(Self.folderKey), !kept.isEmpty { return URL(filePath: kept, directoryHint: .isDirectory) }
        if let test = HarborEnvironment.current["HARBOR_DEV_MOVIES"] { return URL(filePath: test, directoryHint: .isDirectory) }
        return URL.moviesDirectory.appending(path: "Harbor DVR", directoryHint: .isDirectory)
    }
    func use(folder: URL) { app.store.set(folder.path, for: Self.folderKey) }

    var active: [Recording] { all.filter { $0.state == .recording } }
    /// Of a channel: the one that runs, else the last that is still listed.
    func of(_ channelId: String) -> Recording? { active.first { $0.channelId == channelId } ?? all.last { $0.channelId == channelId } }

    /// Nil when it runs, or why not.
    func start(_ ch: LiveChannel, name: String, programme: String?, seconds: Int) -> String? {
        let folder = folder
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) } catch { return error.localizedDescription }
        guard FileManager.default.isWritableFile(atPath: folder.path), LiveAddress.isPlayable(ch.url) else { return tr("Couldn't save the file") }
        let file = RecordingPlan.path(in: folder, name: name)
        let r = Recording(channelId: ch.id, channel: ch.name, programme: programme, file: file, seconds: seconds)
        // Every frame but the whole ones is passed over: nobody sees them, and all of it is written.
        let player = Player(PlayerConfiguration(video: .none, audio: false, extra: [("vd-lavc-skipframe", "nonkey"), ("sid", "no")]))
        for (k, v) in StreamSetup.options(StreamOpening(url: ch.url, headers: ch.headers, live: true, networkOnly: true)) { player.set(k, v) }
        if !ch.url.lowercased().contains(".m3u8") {
            // One unbroken stream: picked up again where a connection drops. The parts of a list end one by one, and must not be.
            player.set("stream-lavf-o", "reconnect=1,reconnect_streamed=1,reconnect_delay_max=10,reconnect_on_network_error=1")
        }
        player.set("stream-record", file.path)
        player.count(as: .init(.live))
        player.load(ch.url)
        players[r.id] = player
        all.append(r)
        log.info("recording started")
        run()
        return nil
    }

    private func run() {
        if awake == nil { awake = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .userInitiated], reason: "Harbor recording") }
        guard ticking == nil else { return }
        ticking = Task { [weak self] in
            while let self, !active.isEmpty {
                try? await Task.sleep(for: .seconds(1))
                look()
            }
            self?.rest()
        }
    }

    private func rest() {
        ticking = nil
        if let awake { ProcessInfo.processInfo.endActivity(awake); self.awake = nil }
    }

    private func look() {
        for i in all.indices where all[i].state == .recording {
            let r = all[i]
            guard let state = players[r.id]?.state else { continue }
            let size = (try? FileManager.default.attributesOfItem(atPath: r.file.path)[.size] as? Int) ?? 0
            all[i].bytes = size
            all[i].elapsed = Int(Date().timeIntervalSince(r.started))
            if all[i].elapsed >= r.seconds { finish(r.id, ok: size > 0) } else if state.error != nil { finish(r.id, ok: false) } else if state.ended { finish(r.id, ok: size > 0) }
        }
    }

    func stop(_ id: UUID) { if let r = all.first(where: { $0.id == id }) { finish(id, ok: r.bytes > 0 || r.elapsed < 3) } }

    private func finish(_ id: UUID, ok: Bool) {
        guard let i = all.firstIndex(where: { $0.id == id }), all[i].state == .recording else { return }
        all[i].state = ok ? .done : .failed
        let r = all[i], player = players.removeValue(forKey: id)
        Task {
            await player?.shutdown()
            // What was still on its way to the file.
            if let i = all.firstIndex(where: { $0.id == id }) { all[i].bytes = (try? FileManager.default.attributesOfItem(atPath: r.file.path)[.size] as? Int) ?? r.bytes }
        }
        app.say(ok ? tr("Recording finished") : tr("Recording failed"), ok ? "checkmark.circle" : "exclamationmark.triangle")
    }

    func dismiss(_ id: UUID) { all.removeAll { $0.id == id && $0.state != .recording } }

    func reveal(_ r: Recording) { NSWorkspace.shared.activateFileViewerSelecting([r.file]) }

    /// Before the app goes: each file is closed as it is.
    func quit() async {
        let left = players
        players = [:]
        for p in left.values { await p.shutdown() }
    }
}
