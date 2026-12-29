import AppKit
import HarborEngine
import HarborKit
import SwiftUI

/// What to try when streams don't start: the engine tested against the network, what it says about
/// itself, and its folder (local-engine-section.tsx, p2p-advanced-section.tsx).
struct EngineTestLines: View {
    let model: AppModel
    /// What the engine is busy with, shared with the rows above: a restart would end the test.
    @Binding var busy: String?
    @State private var result: TorrentEngine.SelfTest?
    @State private var run = 0
    @State private var copied = false

    var body: some View {
        SettingLine(id: "p2p.test", title: tr("Run self-test"), desc: locked ?? tr("Checks that this network can reach trackers and peers."), press: test) {
            Button(action: test) {
                HStack(spacing: 7) {
                    if testing { ProgressView().controlSize(.small) }
                    Text(testing ? tr("Running self-test") : tr("Run self-test"))
                }
            }
            .buttonStyle(.settingMain).disabled(busy != nil || locked != nil)
        }
        .animation(Motion.quick, value: testing)
        if let result { EngineTestResult(result: result).padding(.horizontal, 14).padding(.bottom, 14).transition(.opacity) }
        SettingLine(id: "p2p.copy", title: tr("Copy diagnostics"), desc: tr("Engine status and your P2P settings as JSON, ready to paste into a bug report."), press: copy) {
            Button(action: copy) {
                Label(copied ? tr("Copied") : tr("Copy diagnostics"), systemImage: copied ? "checkmark" : "doc.on.doc").contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.setting)
        }
        .animation(Motion.quick, value: copied)
        SettingLine(id: "p2p.folder", title: tr("Reveal engine folder"), desc: tr("Opens the folder holding the DHT cache and active transfer data."), press: reveal) {
            Button(tr("Reveal engine folder"), action: reveal).buttonStyle(.setting)
        }
    }

    private var testing: Bool { busy == "test" }
    private var locked: String? {
        if model.flag("torrentsDisabled") { return tr("Enable P2P streaming to run the local engine self-test.") }
        return SettingsCatalog.isStrictRemote(model) ? tr("Self-test is disabled while strict remote streaming is on. It downloads a small test file over peer-to-peer on this machine.") : nil
    }

    private func test() {
        guard busy == nil, locked == nil else { return }
        run += 1
        let mine = run
        withAnimation(Motion.quick) { (busy, result) = ("test", nil) }
        Task {
            let said: TorrentEngine.SelfTest
            do { said = try await model.extras.torrents(evenIfOff: true).selfTest() } catch { said = .failed(error.localizedDescription) }
            end(mine, said)
        }
        // The engine's own waits can add up to minutes.
        Task {
            try? await Task.sleep(for: .seconds(75))
            end(mine, .failed("timed out, hit Restart engine"))
        }
    }

    private func end(_ which: Int, _ said: TorrentEngine.SelfTest) {
        guard which == run, testing else { return }
        withAnimation(Motion.quick) { (busy, result) = (nil, said) }
    }

    private func copy() {
        Task {
            let s = Engine.shared.isRunning ? try? await Engine.shared.torrents.status() : nil
            var engine: JSON.Object?
            if let s {
                var o = JSON.Object()
                o["ready"] = JSON(s.ready); o["port"] = s.port.map { JSON($0) } ?? .null; o["active_torrents"] = JSON(s.activeTorrents)
                o["last_error"] = s.lastError.map { .string(LogPrivacy.scrub($0)) } ?? .null; o["dht_nodes"] = JSON(s.dhtNodes)
                engine = o
            }
            Clipboard.copy(EngineReport.text(engine: engine.map(JSON.object), settings: model.settings, agent: "Harbor/\(AppModel.version) macOS \(TroubleDesk.osVersion)"))
            copied = true
            try? await Task.sleep(for: .seconds(1.6))
            copied = false
        }
    }

    /// The folder, or what holds it before the engine ran for the first time.
    private func reveal() {
        let own = TorrentStore(settings: model.settings).folder.map { URL(filePath: $0).appending(path: "harbor-stream-cache") } ?? AppPaths.caches.appending(path: "engine")
        let there = FileManager.default.fileExists(atPath: own.path(percentEncoded: false)) ? own : own.deletingLastPathComponent()
        NSWorkspace.shared.activateFileViewerSelecting([there])
    }
}

extension TorrentEngine.SelfTest {
    static func failed(_ why: String) -> Self { .init(pass: false, steps: [.init(label: "self-test", ok: false, warn: false, detail: why)]) }
}

private struct EngineTestResult: View {
    let result: TorrentEngine.SelfTest

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(tr("Self-test")).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                Label(result.pass ? tr("Pass") : tr("Fail"), systemImage: result.pass ? "checkmark" : "xmark")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(result.pass ? Theme.success : Theme.danger)
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(result.steps, id: \.label) { s in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: s.ok ? "checkmark" : s.warn ? "exclamationmark.triangle" : "xmark").font(.system(size: 12, weight: .bold))
                            .foregroundStyle(s.ok ? Theme.success : s.warn ? Color(hex: 0xF5B83D) : Theme.danger).frame(width: 18)
                        Text(s.label).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                        Spacer(minLength: 12)
                        Text(s.detail).font(.system(size: 12).monospaced()).foregroundStyle(Theme.inkSubtle).multilineTextAlignment(.trailing).textSelection(.enabled)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if EngineReport.udpBlocked(result.steps.map { ($0.label, $0.ok) }) {
                Label(tr("Your network blocks UDP, so DHT is offline, but HTTPS trackers are reachable over TCP. Streams can still find peers, they may just take a little longer to start."), systemImage: "exclamationmark.triangle")
                    .font(.system(size: 13)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 12))
    }
}
