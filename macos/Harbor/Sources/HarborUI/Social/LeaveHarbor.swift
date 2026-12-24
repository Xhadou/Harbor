import AppKit
import HarborKit
import SwiftUI
import WebKit

extension AppModel {
    /// Asks before an address somebody wrote is gone to (link-out.ts).
    func leave(to raw: String) {
        let model = self, link = LinkOut.read(raw)
        desk.ask { close in LeaveDialog(model: model, raw: raw, link: link, close: close) }
    }
}

/// link-out-interstitial.tsx.
private struct LeaveDialog: View {
    let model: AppModel
    let raw: String
    let link: Result<LinkOut, LinkOut.Refusal>
    let close: () -> Void
    @State private var refused = false

    var body: some View {
        let to = try? link.get()
        VStack(alignment: .leading, spacing: 18) {
            DialogText(title: tr("You're leaving Harbor"), text: tr("This link goes to an external site that Harbor does not control or vouch for. Triple-check the address before you continue, and never enter your Harbor password anywhere but Harbor."))
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Destination")).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.inkSubtle)
                Text(to?.host ?? raw).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                ScrollView {
                    Text(to?.url.absoluteString ?? raw).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.inkMuted).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize).frame(maxHeight: 96).fixedSize(horizontal: false, vertical: true)
            }
            .environment(\.layoutDirection, .leftToRight)
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.fillWell, in: .rect(cornerRadius: Theme.controlRadius))
            VStack(alignment: .leading, spacing: 8) {
                Label(tr("Only continue if you fully trust this link"), systemImage: "exclamationmark.triangle").foregroundStyle(Theme.danger)
                if let problem { Text(problem).foregroundStyle(Theme.danger) }
                if let to, !to.staysInHarbor { Text(tr("Harbor's temporary viewer requires HTTPS.")).foregroundStyle(Theme.inkMuted) }
            }
            .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Button(tr("Go back"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                if let to { choices(to) }
            }
        }
        .frame(width: 440)
        .animation(Motion.quick, value: refused)
    }

    private var problem: String? {
        if refused { return tr("Harbor could not open your browser.") }
        guard case .failure(let why) = link else { return nil }
        return switch why {
        case .unsupported: tr("Harbor can open only HTTP or HTTPS destinations.")
        case .credentials: tr("Harbor cannot open links that include embedded credentials.")
        case .notAnAddress: tr("Harbor could not verify this destination.")
        }
    }

    @ViewBuilder private func choices(_ to: LinkOut) -> some View {
        let ways = to.ways(model.store.string(LinkOut.wayKey).flatMap(LinkOut.Way.init) ?? .browser)
        // Not Return's: going somewhere a stranger names takes a press of its own.
        Button(word(ways.main)) { go(ways.main, to) }.buttonStyle(.settingMain)
        if let other = ways.other {
            PanelMenu {
                Button(word(other)) { model.store.set(other.rawValue, for: LinkOut.wayKey); go(other, to) }
            } label: { Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink).frame(width: 34, height: 34).background(Theme.fill, in: .rect(cornerRadius: Theme.controlRadius)).contentShape(Rectangle()) }
                .buttonStyle(.plain).fixedSize().accessibilityLabel(tr("More"))
        }
    }

    private func word(_ w: LinkOut.Way) -> String { w == .harbor ? tr("Continue in Harbor") : tr("Continue in browser") }

    private func go(_ w: LinkOut.Way, _ to: LinkOut) {
        if w == .harbor {
            let model = model
            model.desk.ask { close in LinkViewer(model: model, link: to, close: close) }
        } else if NSWorkspace.shared.open(to.url) { close() } else { refused = true }
    }
}

/// The page in Harbor, over the window and forgotten with it (external-link-viewer.tsx).
private struct LinkViewer: View {
    let model: AppModel
    let link: LinkOut
    let close: () -> Void
    @State private var ready = false
    @State private var slow = false
    @State private var turn = 0

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                Label(tr("External | {hostname}", ["hostname": link.host]), systemImage: "arrow.up.forward.square").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer(minLength: 12)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { buttons }.fixedSize()
                    HStack(spacing: 10) { buttons }.labelStyle(.iconOnly).fixedSize()
                }
            }
            // The window's own buttons stand in this corner.
            .padding(.top, 16)
            ZStack {
                Theme.elevated
                OutsidePage(link: link, turn: turn, quiet: model.environment["HARBOR_DEV_ISOLATED"] != nil, arrived: { on in withAnimation(Motion.quick) { ready = on; slow = false } }).opacity(ready ? 1 : 0)
                if slow, !ready {
                    VStack(spacing: 16) {
                        Text(tr("Still loading?")).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                        HStack(spacing: 10) {
                            Button(tr("Retry"), action: again).buttonStyle(.setting)
                            Button(tr("Open in browser"), action: browser).buttonStyle(.settingMain)
                        }
                    }
                    .transition(.opacity)
                } else if !ready {
                    VStack(spacing: 14) {
                        ProgressView().controlSize(.large)
                        Text(tr("Loading {hostname}", ["hostname": link.host])).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted)
                    }
                    .transition(.opacity)
                }
            }
            .clipShape(.rect(cornerRadius: 14))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: turn) {
            try? await Task.sleep(for: .milliseconds(7500))
            if !Task.isCancelled, !ready { withAnimation(Motion.quick) { slow = true } }
        }
    }

    @ViewBuilder private var buttons: some View {
        Button(tr("Reload"), systemImage: "arrow.clockwise", action: again).buttonStyle(.setting).help(tr("Reload original link"))
        Button(tr("Open in browser"), systemImage: "safari", action: browser).buttonStyle(.setting).help(tr("Open in system browser"))
        Button(tr("Close"), systemImage: "xmark", action: close).labelStyle(.iconOnly).buttonStyle(.setting).keyboardShortcut(.cancelAction).help(tr("Close"))
    }

    private func again() { withAnimation(Motion.quick) { ready = false; slow = false }; turn += 1 }
    private func browser() { if !NSWorkspace.shared.open(link.url) { model.say(tr("Harbor could not open your browser."), "exclamationmark.triangle") } }
}

/// Keeps nothing, asks for nothing, and opens no windows.
private struct OutsidePage: NSViewRepresentable {
    let link: LinkOut
    let turn: Int
    /// A test's: nothing is asked for.
    let quiet: Bool
    let arrived: (Bool) -> Void

    func makeCoordinator() -> Guard { Guard(self) }

    func makeNSView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent()
        c.preferences.javaScriptCanOpenWindowsAutomatically = false
        let v = WKWebView(frame: .zero, configuration: c)
        v.navigationDelegate = context.coordinator
        v.uiDelegate = context.coordinator
        context.coordinator.turn = turn
        if !quiet { v.load(URLRequest(url: link.url)) }
        return v
    }

    func updateNSView(_ v: WKWebView, context: Context) {
        context.coordinator.parent = self
        guard context.coordinator.turn != turn else { return }
        context.coordinator.turn = turn
        if !quiet { v.load(URLRequest(url: link.url)) }
    }

    static func dismantleNSView(_ v: WKWebView, coordinator: Guard) { v.stopLoading() }

    final class Guard: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: OutsidePage
        var turn = 0
        init(_ parent: OutsidePage) { self.parent = parent }

        func webView(_ v: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            action.shouldPerformDownload || !["https", "about", "data", "blob"].contains(action.request.url?.scheme?.lowercased() ?? "") ? .cancel : .allow
        }
        func webView(_ v: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin, initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision { .deny }
        func webView(_ v: WKWebView, didCommit navigation: WKNavigation!) { parent.arrived(true) }
    }
}
