import AppKit
import HarborEngine
import HarborKit
import SwiftUI

/// How a server stands, beside its name.
private struct ServerState: View {
    enum State: Equatable { case idle(String), good(String), bad(String) }
    let state: State

    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(words).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted).lineLimit(1).contentTransition(.opacity)
        }
        .animation(Motion.quick, value: state)
    }

    private var words: String { switch state { case .idle(let w), .good(let w), .bad(let w): w } }
    private var color: Color { switch state { case .idle: Theme.inkSubtle; case .good: Theme.success; case .bad: Theme.danger } }
}

/// A server on another machine that streams from peers in this Mac's place (remote-server-section.tsx).
struct RemoteServerPart: View {
    let model: AppModel
    @State private var draft = ""
    @State private var there: Bool?
    @State private var testing = false
    @State private var result: RemoteServer.Answer?
    @FocusState private var typing: Bool

    private var saved: String { RemoteServer.address(model.setting("remoteStreamServerUrl")?.text ?? "") }

    var body: some View {
        let saved = saved
        SettingLines {
            SettingLine(id: "remoteStreamServerUrl", title: tr("Server address"), desc: tr("The address of the streaming server, including its port."), press: { typing = true }) {
                ServerState(state: saved.isEmpty ? .idle(tr("Not set")) : there == nil ? .idle(tr("Checking")) : there == true ? .good(tr("Connected")) : .bad(tr("Unreachable")))
                SettingField(placeholder: "http://192.168.1.50:11470", text: $draft, width: 270, focus: $typing, submit: keep)
                if !saved.isEmpty {
                    Button(tr("Forget")) { draft = ""; model.change("remoteStreamServerUrl", "") }.buttonStyle(.setting)
                        .accessibilityLabel(tr("Forget remote streaming server")).transition(.opacity)
                }
            }
            if !saved.isEmpty {
                Group {
                    CatalogRow(model: model, row: SettingsCatalog.strictRemote)
                    SettingLine(id: "remote.test", title: tr("Test connection"), desc: tr("Check whether this device can reach the saved server address."), press: test) {
                        Button(action: test) {
                            HStack(spacing: 7) {
                                if testing { ProgressView().controlSize(.small) }
                                Text(testing ? tr("Testing") : tr("Run test"))
                            }
                        }
                        .buttonStyle(.setting).disabled(testing)
                    }
                    if let result { answer(result).padding(.horizontal, 14).padding(.vertical, 12).transition(.opacity) }
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.quick, value: saved.isEmpty)
        .animation(Motion.quick, value: result)
        .animation(Motion.quick, value: testing)
        .onChange(of: typing) { _, now in if !now { keep() } }
        .task(id: saved) {
            draft = saved
            (there, result, testing) = (nil, nil, false)
            guard !saved.isEmpty else { return }
            let ok = await RemoteServer.probe(saved, http: model.outside).ok
            if !Task.isCancelled { there = ok }
        }
    }

    private func answer(_ a: RemoteServer.Answer) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: a.ok ? "checkmark" : "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(a.ok ? Theme.success : Theme.danger)
            VStack(alignment: .leading, spacing: 3) {
                Text(a.ok ? tr("Server reachable") : tr("Test failed")).font(.system(size: 14, weight: .medium)).foregroundStyle(a.ok ? Theme.ink : Theme.danger)
                Text(words(a)).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func words(_ a: RemoteServer.Answer) -> String {
        switch a {
        case .answered(let ms): tr("The server responded in {ms} ms.", ["ms": ms])
        case .refused(let status): tr("The server answered with status {status}. Is that a streaming server?", ["status": status])
        case .silent: tr("Could not reach the server within 1.5 seconds. Check the address and that the server machine is online.")
        }
    }

    private func keep() {
        let now = RemoteServer.address(draft)
        draft = now
        if now != saved { model.change("remoteStreamServerUrl", .string(now)) }
    }

    private func test() {
        guard !testing, !saved.isEmpty else { return }
        let asked = saved
        (testing, result) = (true, nil)
        Task {
            let a = await RemoteServer.probe(asked, http: model.outside)
            guard asked == saved else { return }
            (testing, result, there) = (false, a, a.ok)
        }
    }
}

/// Harbor's own server for other devices: whether it runs, and where they find it (server-address-section.tsx).
struct ServerAddressPart: View {
    let model: AppModel
    private enum Act: String { case stop, restart, start }
    @State private var status: Casting.ServerStatus?
    @State private var asked = false
    @State private var acting: Act?
    @State private var failure: String?
    @State private var network: String?
    @State private var copied: String?

    private var running: Bool { status?.running == true }
    private var port: Int { status?.port ?? 11470 }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingLines {
                SettingLine(id: "server.state", title: tr("Streaming server"), desc: tr("Handles P2P playback and transcoding for this machine.")) {
                    ServerState(state: !asked ? .idle(tr("Checking")) : acting != nil && acting != .stop ? .idle(tr("Starting")) : running ? .good(tr("Running")) : .bad(tr("Not running")))
                    if running {
                        Button(tr("Stop")) { go(.stop) }.buttonStyle(.setting).disabled(acting != nil)
                        Button(tr("Restart")) { go(.restart) }.buttonStyle(.setting).disabled(acting != nil)
                    } else {
                        Button(tr("Start server")) { go(.start) }.buttonStyle(.setting).disabled(acting != nil || !asked)
                    }
                }
                if !running, acting == nil, let why = failure ?? status?.lastError {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(tr("Server couldn't start:")) \(why)").foregroundStyle(Theme.danger).textSelection(.enabled)
                        if why.range(of: "unavailable|in use", options: [.regularExpression, .caseInsensitive]) != nil {
                            Text(tr("Another program already holds this port, usually a Stremio server that is running on this machine. Harbor tried its spare ports too. Stop that server, or leave it running and point Harbor at it in Remote streaming server below."))
                                .foregroundStyle(Theme.inkMuted)
                        }
                    }
                    .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 14).padding(.vertical, 12).transition(.opacity)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                SettingHeading(group: tr("Addresses"))
                SettingLines {
                    address(tr("On this computer"), "127.0.0.1", opens: running)
                    if let network { address(tr("On your local network"), network, opens: false) }
                }
            }
        }
        .animation(Motion.quick, value: running)
        .animation(Motion.quick, value: network)
        .animation(Motion.quick, value: copied)
        .animation(Motion.quick, value: failure)
        .task {
            while !Task.isCancelled {
                if acting == nil { await look() }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func address(_ label: String, _ host: String, opens: Bool) -> some View {
        let url = "http://\(host):\(port)"
        return SettingLine(id: "server.\(host)", title: label, desc: url, press: { copy(url) }) {
            Button { copy(url) } label: {
                Label(copied == url ? tr("Copied") : tr("Copy"), systemImage: copied == url ? "checkmark" : "doc.on.doc").contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.setting).accessibilityLabel(tr("Copy {label} address", ["label": label]))
            if opens, let page = URL(string: url) {
                Button(tr("Open")) { NSWorkspace.shared.open(page) }.buttonStyle(.setting).accessibilityLabel(tr("Open {label} address", ["label": label]))
            }
        }
    }

    private func copy(_ url: String) {
        Clipboard.copy(url)
        copied = url
        Task {
            try? await Task.sleep(for: .milliseconds(1600))
            if copied == url { copied = nil }
        }
    }

    /// Looking at Settings starts nothing: without an engine the server doesn't run.
    private func look() async {
        guard Engine.shared.isRunning else { status = nil; asked = true; return }
        status = try? await Engine.shared.casting.serverStatus()
        network = (try? await Engine.shared.casting.networkAddress()) ?? nil
        asked = true
    }

    private func go(_ what: Act) {
        guard acting == nil else { return }
        (acting, failure) = (what, nil)
        Task {
            defer { acting = nil }
            guard let engine = model.extras.engine() else { return }
            do {
                if what == .stop { try await engine.casting.stopServer() } else {
                    _ = try await model.extras.torrents(evenIfOff: true)
                    try await engine.casting.startServer()
                }
            } catch { failure = error.localizedDescription }
            await look()
        }
    }
}
