import AppKit
import HarborKit
import Observation
import SwiftUI

/// Puts the React edition in this one's place, once asked to: fetched and checked as an update is, then changed over to.
/// Neither it nor an update is begun while the other is under way.
@MainActor
@Observable
final class EditionSwitch {
    enum Phase: Equatable {
        case idle, looking, downloading(UpdateDownload.Progress), checking, ready, restarting
        case failed(UpdateFailure, version: String)
    }

    static let shared = EditionSwitch()

    private(set) var phase = Phase.idle

    @ObservationIgnored private let source: UpdateSource?
    @ObservationIgnored private let installer: UpdateInstaller
    @ObservationIgnored private let http: any HTTPClient
    @ObservationIgnored private let file: URL
    @ObservationIgnored private let makeWay: () -> Bool
    /// Opens the app again after this process, and ends it.
    @ObservationIgnored private let restart: (UpdateInstaller, UpdateInstaller.Ready) throws -> Void
    @ObservationIgnored private var work: Task<Void, Never>?

    init(source: UpdateSource? = UpdateSource(bundleId: Bundle.main.bundleIdentifier, info: Bundle.main.infoDictionary ?? [:]),
         installer: UpdateInstaller = UpdateInstaller(app: Bundle.main.bundleURL, current: AppModel.version, bundleId: Bundle.main.bundleIdentifier ?? ""),
         http: any HTTPClient = URLSessionHTTP(), file: URL = AppPaths.caches.appending(path: "update/harbor-react.app.tar.gz"),
         makeWay: @escaping () -> Bool = { Updater.shared.makeWay() }, restart: @escaping (UpdateInstaller, UpdateInstaller.Ready) throws -> Void = EditionSwitch.reopen) {
        self.source = source; self.installer = installer; self.http = http; self.file = file; self.makeWay = makeWay; self.restart = restart
    }

    /// Whether there is another edition to change to.
    var offered: Bool { source?.other != nil }
    var busy: Bool {
        switch phase { case .idle, .failed: false; default: true }
    }
    var cancellable: Bool {
        switch phase { case .looking, .downloading, .checking, .ready: true; default: false }
    }

    /// `before`: what has to be done last; it also waits for as long as Harbor can't be closed.
    @discardableResult
    func start(before: @escaping () async -> Void) -> Task<Void, Never>? {
        guard !busy, let source, makeWay() else { return nil }
        phase = .looking
        let work = Task { await run(source, before) }
        self.work = work
        return work
    }

    func cancel() { if cancellable { work?.cancel() } }

    private func run(_ source: UpdateSource, _ before: () async -> Void) async {
        var version = "", prepared: UpdateInstaller.Ready?
        do {
            try installer.checkPlace()
            let release = try await UpdateFeed(source, http: http).other(than: installer.current)
            version = release.version
            guard let archive = release.archive else { throw UpdateFailure.offline }
            try Task.checkCancellation()
            phase = .downloading(.init(received: 0, total: nil))
            let ready = try await installer.fetch(archive, key: source.key, version: version, for: .edition, to: file) { progress in
                Task { @MainActor in self.moved(progress) }
            } checking: { await self.checks() }
            prepared = ready
            phase = .ready
            await before()
            try Task.checkCancellation()
            phase = .restarting
            try installer.install(ready)
            do { try restart(installer, ready) } catch {
                try? installer.install(ready)
                throw error
            }
        } catch {
            if let prepared { try? FileManager.default.removeItem(at: prepared.folder) }
            phase = Task.isCancelled || error is CancellationError ? .idle : .failed(error as? UpdateFailure ?? .install(error.localizedDescription), version: version)
        }
    }

    private func checks() { phase = .checking }
    private func moved(_ progress: UpdateDownload.Progress) { if case .downloading = phase { phase = .downloading(progress) } }

    nonisolated static func reopen(_ installer: UpdateInstaller, _ ready: UpdateInstaller.Ready) throws {
        try installer.relaunch(clearing: ready.folder, renames: true, environment: HarborEnvironment.current.filter { $0.key.hasPrefix("HARBOR_") })
        // From the run loop, as in `openAfresh`: quitting waits for work on the main actor, which this is.
        Task { @MainActor in NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0, inModes: [.common]) }
    }
}

/// Settings ▸ Advanced ▸ About: which of the two editions this is, and the way to the other.
struct EditionLine: View {
    let model: AppModel
    private let edition = EditionSwitch.shared
    private let updater = Updater.shared

    var body: some View {
        if updater.follows, edition.offered {
            SettingLine(id: "edition", title: tr("Edition"), desc: words, press: press) {
                Group {
                    if edition.busy {
                        HStack(spacing: 12) {
                            progress
                            Button(tr("common.cancel")) { edition.cancel() }.buttonStyle(.setting).disabled(!edition.cancellable)
                        }
                        .transition(.opacity)
                    } else {
                        HStack(spacing: 8) {
                            if failed { Button(tr("Try again"), action: go).buttonStyle(.setting).disabled(updater.busy) }
                            Segments(options: Self.both, picked: HarborEdition.swift) { if $0 == .react { ask() } }.disabled(updater.busy)
                        }
                        .transition(.opacity)
                    }
                }
            }
            .animation(Motion.quick, value: edition.busy)
            .animation(Motion.quick, value: failed)
        }
    }

    private static let both: [(HarborEdition, String)] = [(.swift, "Swift"), (.react, "React")]

    private var press: (() -> Void)? { edition.busy || updater.busy ? nil : { ask() } }
    private var failed: Bool { if case .failed = edition.phase { true } else { false } }

    @ViewBuilder private var progress: some View {
        if case .downloading(let p) = edition.phase, p.total != nil {
            Capsule().fill(Theme.edge).frame(width: 120, height: 4)
                .overlay(alignment: .leading) { Capsule().fill(Theme.ink).frame(width: max(4, 120 * p.share)) }
                .animation(Motion.quick, value: p.share)
        } else { ProgressView().controlSize(.small) }
    }

    private var words: String {
        switch edition.phase {
        case .idle: updater.busy ? tr("Finish the current download or installation before changing the edition.")
            : tr("Swift: made for the Mac, lighter and quicker\nReact: the Harbor you know")
        case .looking: tr("Checking GitHub for a newer build.")
        case .downloading(let p): p.total == nil ? tr("update.fetching") : tr("Downloading {pct}%", ["pct": "\(Int((p.share * 100).rounded()))"])
        case .checking: tr("Downloading {pct}%", ["pct": "100"])
        case .ready: tr("Downloaded. Ready to install and restart.")
        case .restarting: tr("Installing. Harbor will restart.")
        case .failed(let why, let version): Self.words(why, version)
        }
    }

    private static func words(_ why: UpdateFailure, _ version: String) -> String {
        switch why {
        case .offline: tr("The React edition didn't download. Check your connection, then try again.")
        case .older(let theirs): tr("The React edition is still at {version}, which is older than this one. Try again later.", ["version": theirs])
        case .install: tr("The React edition could not be put in place. This one stays as it was.")
        case .notGenuine, .place, .system: UpdateCard.words(why, fetching: true, version: version)
        }
    }

    private func ask() {
        model.center.confirm(
            tr("Switch to the React edition?"),
            tr("Harbor downloads the React edition, replaces this one and opens again. You stay signed in, and settings, profiles and progress come along with your Harbor account. You can switch back there. Downloads made in this edition stay on the disk but aren't in the other one's list."),
            tr("Switch"), danger: false) { go() }
    }

    private func go() {
        edition.start { [weak model] in
            // A film is seen to its end first.
            while model?.playback != nil, !Task.isCancelled { try? await Task.sleep(for: .seconds(1)) }
            if let shared = model?.harbor.shared { await Task.detached { shared.write() }.value }
        }
    }
}
