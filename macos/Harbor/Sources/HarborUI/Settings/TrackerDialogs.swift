import AppKit
import HarborKit
import SwiftUI

/// A step of connecting: what to do, over the thing to press.
private struct ConnectStep<Content: View>: View {
    let label: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted)
            content
        }
    }
}

/// The name of what is being connected, over what the window is at.
private struct ConnectTitle: View {
    let service: String
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(service).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkSubtle)
            DialogText(title: title)
        }
    }
}

private struct ConnectDone: View {
    let text: String
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.success)
            Text(text).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink)
        }
        .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
    }
}

private struct ConnectWait: View {
    let text: String
    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(text).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Trakt and Simkl: open the site, enter the code, and it is connected (trakt-device-modal.tsx, simkl-device-modal.tsx).
struct DeviceCodeDialog: View {
    enum Step: Equatable { case asking, waiting(DeviceCode), connected(String), stopped(String, String) }

    let model: AppModel
    let tracker: Tracker
    let close: () -> Void
    @State private var step = Step.asking
    @State private var copied = false
    @State private var turn = 0

    private var trakt: Bool { tracker == .trakt }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ConnectTitle(service: tr("Connect {service}", ["service": tracker.label]), title: title)
            switch step {
            case .asking:
                ConnectWait(text: trakt ? tr("Requesting code from Trakt…") : tr("Requesting code from Simkl…")).frame(minHeight: 72).transition(.opacity)
            case .waiting(let c):
                steps(c).transition(.opacity)
            case .connected(let text):
                ConnectDone(text: text).transition(.opacity)
            case .stopped(let name, let why):
                VStack(alignment: .leading, spacing: 6) {
                    Text(name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.danger)
                    Text(why).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                }
                .frame(minHeight: 72)
                .transition(.opacity)
            }
            HStack(spacing: 10) {
                Spacer()
                if case .connected = step {} else { Button(tr("common.cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction) }
                switch step {
                case .waiting(let c):
                    Button(tr("Open {site}", ["site": trakt ? "trakt.tv" : "simkl.com"])) { open(c) }.buttonStyle(.settingMain).keyboardShortcut(.defaultAction)
                case .stopped:
                    Button(tr("Try again")) { turn += 1 }.buttonStyle(.settingMain).keyboardShortcut(.defaultAction)
                default: EmptyView()
                }
            }
        }
        .frame(width: 440)
        .task(id: turn) { await connect() }
    }

    private var title: String {
        if case .connected = step { return tr("Connected") }
        return trakt ? tr("Authorize Harbor on Trakt") : tr("Authorize Harbor on Simkl")
    }

    private func steps(_ c: DeviceCode) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            ConnectStep(label: trakt ? tr("Step 1 · Open Trakt") : tr("Step 1 · Open Simkl")) {
                WellButton(action: { open(c) }) {
                    Text(c.url).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Image(systemName: "arrow.up.forward").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkMuted)
                }
            }
            ConnectStep(label: tr("Step 2 · Enter this code")) {
                WellButton(action: { copy(c.userCode) }) {
                    Text(c.userCode).font(.system(size: 28, weight: .semibold, design: .monospaced)).kerning(3).foregroundStyle(Theme.ink)
                        .environment(\.layoutDirection, .leftToRight)
                    Spacer()
                    Label(copied ? tr("Copied") : tr("Copy"), systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted).contentTransition(.symbolEffect(.replace))
                }
            }
            ConnectWait(text: trakt ? tr("Waiting for you to authorize on trakt.tv…") : tr("Waiting for you to authorize on simkl.com…"))
        }
    }

    private func open(_ c: DeviceCode) { if let page = URL(string: "https://" + c.url) { BrowserSignIn.open(page) } }

    private func copy(_ code: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        withAnimation(Motion.quick) { copied = true }
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            withAnimation(Motion.quick) { copied = false }
        }
    }

    private func go(_ next: Step) { withAnimation(Motion.quick) { step = next } }

    private func connect() async {
        guard let p = model.active else { return }
        let lost = trakt ? tr("Couldn't reach Trakt") : tr("Couldn't reach Simkl")
        go(.asking)
        do {
            let c = try await model.trackers.deviceCode(tracker)
            go(.waiting(c))
            let why = await model.trackers.await(p.syncId, c)
            guard !Task.isCancelled else { return }
            switch why {
            case nil:
                await model.readConnections()
                go(.connected(said(model.center.connections[tracker]?.name)))
                try? await Task.sleep(for: .seconds(1.4))
                if !Task.isCancelled { close() }
                model.browseAgain()
            case Trackers.ranOut?: go(.stopped(tr("Code expired"), tr("The authorization code timed out before you finished. Try again.")))
            case Trackers.toldNo?: go(.stopped(tr("Access denied"), tr("Trakt reported that authorization was denied. Try again if this was unintentional.")))
            case let why?: go(.stopped(lost, tr(why)))
            }
        } catch is CancellationError {
        } catch let e as TrackerRefused {
            go(.stopped(lost, tr(e.message)))
        } catch { if !Task.isCancelled { go(.stopped(lost, tr("Something went wrong. Try again."))) } }
    }

    private func said(_ name: String?) -> String {
        guard let name else { return trakt ? tr("Connected to Trakt") : tr("Connected to Simkl") }
        return trakt ? tr("Connected as @{username}", ["username": name]) : tr("Connected as {username}", ["username": name])
    }
}

/// Something to press, as wide as the window's words.
private struct WellButton<Content: View>: View {
    let action: () -> Void
    @ViewBuilder var content: Content
    @State private var over = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) { content }
                .padding(.horizontal, 16).padding(.vertical, 13).frame(minHeight: 46)
                .background(Theme.fillWell, in: .rect(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).fill(Theme.ink.opacity(over ? 0.06 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
        .animation(.easeOut(duration: 0.15), value: over)
    }
}

/// MyAnimeList: its page hands the code back by itself, or it is pasted here (mal-connect-modal.tsx).
struct MalDialog: View {
    private enum Step: Equatable { case code, checking, connected(String), stopped(String) }

    let model: AppModel
    let close: () -> Void
    @State private var step = Step.code
    @State private var draft = ""
    @State private var attempt = BrowserSignIn.Mal()
    @State private var turn = 0
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ConnectTitle(service: tr("Connect MyAnimeList"), title: title)
            switch step {
            case .code:
                VStack(alignment: .leading, spacing: 14) {
                    Text(tr("Approve Harbor in your browser, then return here. If Harbor does not open automatically, use Open Harbor on the confirmation page or paste the code below."))
                        .font(.system(size: 14)).foregroundStyle(Theme.inkMuted).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    SettingField(placeholder: tr("Paste the code or page URL"), text: $draft, width: 440, focus: $focused, submit: { check(malCode(draft)) })
                }
                .transition(.opacity)
            case .checking: ConnectWait(text: tr("Checking with MyAnimeList...")).frame(minHeight: 72).transition(.opacity)
            case .connected(let text): ConnectDone(text: text).transition(.opacity)
            case .stopped(let why):
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("Couldn't connect to MyAnimeList")).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.danger)
                    Text(why).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
                .frame(minHeight: 72)
                .transition(.opacity)
            }
            HStack(spacing: 10) {
                if step == .code { Button(tr("Open MyAnimeList again")) { turn += 1 }.buttonStyle(.setting) }
                Spacer()
                if case .connected = step {} else { Button(tr("common.cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction) }
                switch step {
                case .code: Button(tr("Connect")) { check(malCode(draft)) }.buttonStyle(.settingMain).disabled(malCode(draft).isEmpty)
                case .stopped: Button(tr("Try again")) { go(.code); turn += 1 }.buttonStyle(.settingMain).keyboardShortcut(.defaultAction)
                default: EmptyView()
                }
            }
        }
        .frame(width: 440)
        .task(id: turn) { await ask() }
        .task { focused = true; try? await Task.sleep(for: .milliseconds(120)); focused = true }
        .onDisappear { BrowserSignIn.putAway() }
    }

    private var title: String {
        switch step {
        case .connected: tr("Connected")
        case .checking: tr("Verifying")
        default: tr("Authorize Harbor on MyAnimeList")
        }
    }

    private func go(_ next: Step) { withAnimation(Motion.quick) { step = next } }

    private func ask() async {
        BrowserSignIn.putAway()
        attempt = BrowserSignIn.Mal()
        let mine = turn
        if let code = await attempt.ask(), mine == turn, step == .code { check(code) }
    }

    private func check(_ code: String) {
        guard step == .code, !code.isEmpty, let p = model.active else { return }
        go(.checking)
        BrowserSignIn.putAway()
        Task {
            do {
                let answer = try await attempt.tokens(code, model.outside)
                if let why = await model.trackers.signedIn(p.syncId, .mal, answer: answer) { return go(.stopped(tr(why))) }
                await model.readConnections()
                go(.connected(model.center.connections[.mal]?.name.map { tr("Connected as {username}", ["username": $0]) } ?? tr("Connected to MyAnimeList")))
                try? await Task.sleep(for: .seconds(1.4))
                close()
                model.browseAgain()
            } catch { go(.stopped(tr("Something went wrong. Try again."))) }
        }
    }
}
