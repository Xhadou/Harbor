import AppKit
import HarborKit
import Observation

/// Looks for a new version when Harbor starts and every six hours, fetches it when asked to, and
/// changes over to it. One per app; `UpdateSpot` draws it and Settings has a row for it.
@MainActor
@Observable
final class Updater {
    enum Phase: Equatable {
        case idle, checking, upToDate, available, downloading(UpdateDownload.Progress), checkingDownload, ready, installing
        case failed(UpdateFailure, whileFetching: Bool)
    }
    struct Finished: Equatable { var version: String; var from: String?; var notes: String? }

    static let shared = Updater()

    private(set) var phase = Phase.idle
    private(set) var release: UpdateRelease?
    /// Bytes of the archive, once the server has said.
    private(set) var size: Int64?
    /// This start is the first one on a new version.
    private(set) var finished: Finished?
    /// The card is open rather than the small pill.
    var open = false
    /// The last look was asked for by hand, so its answer is shown.
    private(set) var asked = false
    private(set) var dismissed: String?
    /// Early builds too (channel.ts).
    private(set) var beta: Bool
    /// The versions there are, once Settings asked; nil while they come.
    private(set) var versions: [UpdateListed]?
    private(set) var versionsFailed = false
    /// `release` is an earlier one someone chose.
    private(set) var goingBack = false

    @ObservationIgnored private let source: UpdateSource?
    @ObservationIgnored private let store: any Store
    @ObservationIgnored private let installer: UpdateInstaller
    @ObservationIgnored private var download: Task<Void, Never>?
    @ObservationIgnored private var prepared: UpdateInstaller.Ready?
    @ObservationIgnored private var looking: Task<Void, Never>?

    /// False for a build no release stands for; then nothing is ever asked.
    var follows: Bool { source != nil }
    var version: String { installer.current }

    private static let pause = Duration.seconds(6 * 3600)
    private static let pending = "update.pending", dismissedKey = "update.dismissed"

    init(bundle: Bundle = .main, store: any Store = DefaultsStore()) {
        source = UpdateSource(bundleId: bundle.bundleIdentifier, info: bundle.infoDictionary ?? [:])
        self.store = store
        installer = UpdateInstaller(app: bundle.bundleURL, current: AppModel.version, bundleId: bundle.bundleIdentifier ?? "")
        dismissed = store.string(Self.dismissedKey)
        beta = UpdateChannel.beta(store) ?? DeviceSettings(store: store).document()["betaUpdates"]?.bool ?? false
    }

    var offered: Bool {
        switch phase {
        case .available, .downloading, .checkingDownload, .ready: true
        default: false
        }
    }

    /// Whether there is something to say while nobody asked.
    var waiting: Bool {
        if case .failed(_, true) = phase { return true }
        if phase == .installing || finished != nil { return true }
        return offered && release?.version != dismissed
    }

    func start() {
        guard follows, looking == nil else { return }
        settlePending()
        looking = Task {
            // Launch has the network and the processor to itself first.
            try? await Task.sleep(for: .seconds(4))
            while !Task.isCancelled {
                await check(asked: false)
                try? await Task.sleep(for: Self.pause)
            }
        }
    }

    // MARK: What the last update came to

    private func settlePending() {
        guard let o = store.string(Self.pending).flatMap({ try? JSON(parsing: $0) }), let wanted = o["version"]?.string, let goal = UpdateVersion(wanted) else { return }
        store.remove(Self.pending)
        if let now = UpdateVersion(version), o["back"]?.bool == true ? now == goal : now >= goal {
            finished = Finished(version: version, from: o["from"]?.string, notes: o["notes"]?.string)
        } else {
            release = UpdateRelease(version: wanted, notes: nil, archive: nil)
            phase = .failed(.install(""), whileFetching: false)
            open = true
        }
    }

    func dismissFinished() { finished = nil; open = false }

    // MARK: Looking

    func check(asked: Bool) async {
        guard let source else { return }
        switch phase {
        case .idle, .upToDate, .available, .failed: break
        default: return
        }
        // A failed update stays on screen until it is answered, not until the next look.
        if case .failed(_, let fetching) = phase, !asked, fetching || open { return }
        let before = phase
        self.asked = asked
        phase = .checking
        do {
            goingBack = false
            guard let new = try await UpdateFeed(source).newer(than: version, beta: beta) else {
                release = nil
                phase = .upToDate
                return
            }
            if new != release { size = nil }
            release = new
            phase = .available
            if asked || (new.version != dismissed && before != .available) { open = true; finished = nil }
            if size == nil, let archive = new.archive { size = await Self.length(archive.url) }
        } catch {
            phase = asked || before != .available ? .failed(.offline, whileFetching: false) : before
        }
    }

    private static func length(_ url: URL) async -> Int64? {
        var ask = URLRequest(url: url, timeoutInterval: 15)
        ask.httpMethod = "HEAD"
        guard let answer = try? await URLSession.shared.data(for: ask).1, answer.expectedContentLength > 0 else { return nil }
        return answer.expectedContentLength
    }

    func later() {
        dismissed = release?.version
        if let dismissed { store.set(dismissed, for: Self.dismissedKey) }
        open = false
    }

    // MARK: Early builds and earlier ones

    /// Nothing is under way that a change of channel would pull from under.
    var settled: Bool {
        switch phase { case .checking, .downloading, .checkingDownload, .ready, .installing: false; default: true }
    }

    func take(beta on: Bool) {
        guard settled, on != beta else { return }
        beta = on
        UpdateChannel.set(on, in: store)
        Task { await check(asked: false) }
    }

    func readVersions() async {
        guard let source else { return }
        versionsFailed = false
        do { versions = try await UpdateFeed(source).listed() } catch { versionsFailed = true }
    }

    /// Fetches an earlier version. The newest is put off, or the next look would offer it at once.
    func goBack(to l: UpdateListed) async {
        guard settled, let source, let mine = UpdateVersion(version), let theirs = UpdateVersion(l.version), theirs < mine else { return }
        phase = .checking
        do {
            release = try await UpdateFeed(source).release(l)
            size = nil
            goingBack = true
            if let newest = versions?.first?.version, newest != version { dismissed = newest; store.set(newest, for: Self.dismissedKey) } else { dismissed = version; store.set(version, for: Self.dismissedKey) }
            phase = .available
            open = true
            fetch()
        } catch { phase = .failed(error as? UpdateFailure ?? .offline, whileFetching: false); open = true }
    }

    // MARK: Fetching

    func fetch() {
        guard phase == .available, download == nil, let source, let release else { return }
        guard let archive = release.archive else { return openPage() }
        do { try installer.checkPlace() } catch { phase = .failed(error, whileFetching: true); return }
        phase = .downloading(.init(received: 0, total: size))
        download = Task {
            defer { download = nil }
            do {
                let file = AppPaths.caches.appending(path: "update/harbor.app.tar.gz")
                defer { try? FileManager.default.removeItem(at: file) }
                let shown = Locked(ContinuousClock.now)
                _ = try await UpdateDownload.fetch(archive.url, to: file) { progress in
                    // It reports far more often than anything is drawn.
                    let due = shown.withLock { last in
                        let now = ContinuousClock.now
                        guard now - last > .milliseconds(80) || progress.received == progress.total else { return false }
                        last = now
                        return true
                    }
                    if due { Task { @MainActor in self.moved(progress) } }
                }
                phase = .checkingDownload
                let key = source.key
                let genuine = await Task.detached(priority: .userInitiated) { () -> Bool in
                    (try? Minisign(publicKey: key).check(file, signature: archive.signature)) != nil
                }.value
                guard genuine else { throw UpdateFailure.notGenuine }
                prepared = try await installer.prepare(file, version: release.version, older: goingBack)
                phase = .ready
                open = true
            } catch is CancellationError {
                phase = .available
            } catch {
                phase = .failed(error as? UpdateFailure ?? .install(error.localizedDescription), whileFetching: true)
            }
        }
    }

    private func moved(_ progress: UpdateDownload.Progress) { if case .downloading = phase { phase = .downloading(progress) } }

    /// Looks again, and goes on to the download if that is what had failed.
    func retry() async {
        guard case .failed(_, let fetching) = phase else { return }
        if goingBack, fetching { phase = .available; return fetch() }
        await check(asked: true)
        if fetching { fetch() }
    }

    // MARK: Changing over

    func install() {
        guard phase == .ready, let prepared, let release else { return }
        phase = .installing
        let note: JSON.Object = ["version": .string(release.version), "from": .string(version), "notes": JSON(release.notes), "at": JSON(nowMs()), "back": JSON(goingBack)]
        store.set(JSON.object(note).serialized, for: Self.pending)
        do {
            try installer.install(prepared)
            try installer.relaunch(clearing: prepared.folder)
            NSApp.terminate(nil)
        } catch {
            store.remove(Self.pending)
            phase = .failed(error as? UpdateFailure ?? .install(error.localizedDescription), whileFetching: false)
        }
    }

    /// The release's page, for a version that can't put itself in place.
    func openPage() {
        NSWorkspace.shared.open(release.map { UpdateRelease.page.appending(path: "tag/v\($0.version)") } ?? UpdateRelease.page)
    }
}
