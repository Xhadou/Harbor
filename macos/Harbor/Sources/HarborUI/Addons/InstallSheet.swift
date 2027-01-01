import AppKit
import HarborKit
import SwiftUI
import WebKit

/// The sheets of `AddonDesk`, over whatever page is there: a link from outside opens one too.
struct AddonSheets: ViewModifier {
    let model: AppModel
    @Bindable var desk: AddonDesk

    init(model: AppModel) { self.model = model; desk = model.extras.addons }

    /// AppKit leaves them with a split column, where no page can claim them.
    private static func giveKeysBack() {
        guard let w = NSApp.keyWindow ?? NSApp.mainWindow, w.firstResponder !== w.contentView else { return }
        w.makeFirstResponder(w.contentView)
    }

    func body(content: Content) -> some View {
        content.sheet(item: $desk.sheet, onDismiss: Self.giveKeysBack) { s in
            Group {
                switch s {
                case .install(let url): InstallSheet(model: model, desk: desk, link: url, managed: nil)
                case .manage(let a): InstallSheet(model: model, desk: desk, link: "", managed: a)
                case .setup(let a, let managed): SetupSheet(model: model, desk: desk, addon: a, managed: managed)
                }
            }
            .panelHost()
            .environment(\.layoutDirection, model.language == "ar" ? .rightToLeft : .leftToRight)
        }
    }
}

/// An addon from its address (install-modal.tsx): read, shown, and installed only when asked to.
struct InstallSheet: View {
    let model: AppModel
    let desk: AddonDesk
    @State var link: String
    let managed: JSON.Object?
    @State private var found: JSON.Object?
    @State private var here = false
    @State private var match = AddonInstall.Match.new
    @State private var problem: String?
    @State private var phase = Phase.asking
    @FocusState private var typing: Bool
    @Environment(\.dismiss) private var dismiss

    private enum Phase { case asking, reading, installing, done }

    private var update: Bool { switch match { case .update, .replace, .there: true; case .new: false } }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text(managed == nil ? tr("Install addon") : tr("Manage addon")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                Text(managed.map(AddonManager.nameOf) ?? tr("Add from URL")).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink)
            }
            switch phase {
            case .asking, .reading: form.transition(.opacity)
            case .installing: working.transition(.opacity)
            case .done: done.transition(.opacity)
            }
        }
        .padding(28).frame(width: 520).background(Theme.surface)
        .animation(Motion.pick(Motion.quick, reduce: model.reduceMotion), value: phase)
        .animation(Motion.pick(Motion.quick, reduce: model.reduceMotion), value: found)
        .animation(Motion.quick, value: problem)
        .task {
            if link.isEmpty { typing = managed == nil } else { read() }
        }
        .onChange(of: link) { if phase == .asking { found = nil; problem = nil } }
        .interactiveDismissDisabled(phase == .installing)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let managed {
                VStack(alignment: .leading, spacing: 12) {
                    Text("1  \(tr("Configure on the addon's setup page"))").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(tr("Click below to open {name}'s setup page in Loaf's built-in browser. Pick your options. When you click Install on their page, Loaf catches the link automatically and updates the addon.", ["name": AddonManager.nameOf(managed)]))
                        .font(Typeface.body).foregroundStyle(Theme.inkMuted).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    Button { desk.sheet = .setup(DirectoryAddon(descriptor: managed), managed: AddonManager.urlOf(managed)) } label: { Label { Text(tr("Open setup page")) } icon: { NavigationMark("advanced", size: 16, fallback: "slider.horizontal.3") } }
                        .buttonStyle(PillButton(on: found == nil, large: true))
                    Text("2  \(tr("Or paste the install link manually"))").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink).padding(.top, 8)
                }
            }
            AddonField(prompt: "https://...manifest.json or stremio://...", text: $link, symbol: "link", focus: $typing, submit: go)
            if let problem { Text(problem).font(Typeface.body).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true).transition(.opacity) }
            if let found { preview(found).transition(.opacity.combined(with: .offset(y: 8))) }
            HStack {
                Spacer()
                Button(tr("Cancel")) { dismiss() }.buttonStyle(PillButton(large: true)).keyboardShortcut(.cancelAction)
                Button(found == nil ? phase == .reading ? tr("Reading") : tr("Continue") : update ? tr("Update") : tr("Install"), action: go)
                    .buttonStyle(PillButton(on: managed == nil || found != nil, large: true)).keyboardShortcut(.defaultAction)
                    .disabled(phase == .reading || link.trimmingCharacters(in: .whitespaces).isEmpty || match == .there && found != nil).opacity(phase == .reading ? 0.6 : 1)
            }
        }
    }

    private func preview(_ a: JSON.Object) -> some View {
        let m = a["manifest"]?.object
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 16) {
                AddonMark(addon: a, size: 56)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(AddonManager.nameOf(a)).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                        if match == .there { Text(tr("Installed")).font(Typeface.small).foregroundStyle(Theme.inkMuted) } else if update { Text(tr("Update")).font(Typeface.small).foregroundStyle(Theme.inkMuted) }
                    }
                    Text(verbatim: [m?["version"]?.text.map { "v\($0)" }, AddonManager.urlOf(a).flatMap { URL(string: $0)?.host() }].compactMap { $0 }.joined(separator: " · ")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                    if let d = m?["description"]?.text, !d.isEmpty { Text(d).font(Typeface.body).foregroundStyle(Theme.inkMuted).lineSpacing(2).lineLimit(4) }
                }
            }
            if case .replace(_, let name) = match {
                Text(tr("Looks like a re-configure of {name}. We'll replace the existing entry so you don't end up with two copies.", ["name": name]))
                    .font(Typeface.body).foregroundStyle(Theme.ink.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            }
            let tags = (m?.strings("types") ?? []) + AddonManager.resources(a)
            if !tags.isEmpty {
                Flow(spacing: 6) {
                    ForEach(Array(tags.enumerated()), id: \.offset) { _, t in Text(verbatim: t).font(Typeface.small).foregroundStyle(Theme.inkMuted).padding(.horizontal, 9).frame(height: 22).background(Theme.fill, in: .capsule) }
                }
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Theme.fillWell, in: .rect(cornerRadius: Theme.cardRadius))
    }

    private var working: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.regular).padding(.bottom, 4)
            Text(update ? tr("Updating {name}", ["name": found.map(AddonManager.nameOf) ?? tr("addon")]) : tr("Installing {name}", ["name": found.map(AddonManager.nameOf) ?? tr("addon")]))
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
            Text(tr("Hang tight, won't be a sec.")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 28)
    }

    private var done: some View {
        VStack(spacing: 12) {
            InstallDone(name: found.map(AddonManager.nameOf) ?? "", update: update, here: here)
            Button(tr("Done")) { dismiss() }.buttonStyle(PillButton(on: true, large: true)).keyboardShortcut(.defaultAction).padding(.top, 8)
                .background { Button("") { dismiss() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12)
    }

    private func go() {
        guard phase == .asking else { return }
        found == nil ? read() : install()
    }

    private func read() {
        guard let url = AddonManager.normalise(link) else { problem = tr("Couldn't read that addon URL."); return }
        phase = .reading
        problem = nil
        Task {
            if model.center.shelf == nil { await model.readShelf() }
            let a = await desk.read(url)
            if let a { match = AddonInstall.match(a, in: desk.all, managed: managed.flatMap(AddonManager.urlOf)) } else { problem = tr("Couldn't read that addon URL.") }
            found = a
            phase = .asking
        }
    }

    private func install() {
        guard let found else { return }
        phase = .installing
        Task {
            // Long enough to be seen; most answers come at once.
            async let shown: Void? = try? Task.sleep(for: .milliseconds(500))
            let kept = await desk.apply(found, managed: managed.flatMap(AddonManager.urlOf))
            _ = await shown
            if let kept { here = kept == .here; phase = .done } else { problem = tr("Install failed."); phase = .asking }
        }
    }
}

struct InstallDone: View {
    let name: String
    let update: Bool
    /// Only on this Mac: the account couldn't be written.
    var here = false

    var body: some View {
        VStack(spacing: 10) {
            NavigationMark(symbol: "checkmark", size: 26).foregroundStyle(Theme.ink).frame(width: 64, height: 64).background(Theme.fill, in: .circle)
            Text(update ? tr("Updated") : here ? tr("Installed locally") : tr("Installed")).font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.ink)
            Text("\(name) \(update ? tr("is now using your new configuration.") : tr("is ready. Open Discover or hit Play on a title to use it."))")
                .font(Typeface.lead).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: The addon's own page

/// An addon's page of options (installer-viewport.tsx) in a window of its own store: no cookies of other pages,
/// nothing kept. The link its Install button makes is caught and installed.
struct SetupSheet: View {
    let model: AppModel
    let desk: AddonDesk
    let addon: DirectoryAddon
    let managed: String?
    @State private var link = ""
    @State private var here = false
    @State private var phase = Phase.asking
    @State private var state = SetupState.loading
    @State private var turn = 0
    @FocusState private var typing: Bool
    @Environment(\.dismiss) private var dismiss

    private enum Phase: Equatable { case asking, installing, done(String, update: Bool), failed(String) }

    var body: some View {
        let page = AddonManager.optionsPage(addon.url).flatMap(URL.init)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                AddonMark(addon: addon.descriptor, size: 30)
                Text(tr("Setup · {title}", ["title": addon.name])).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer()
                Button { state = .loading; turn += 1 } label: { Label { Text(tr("Reload")) } icon: { NavigationMark("refresh", size: 16, fallback: "arrow.clockwise") } }.buttonStyle(PillButton())
                if let page { Button { NSWorkspace.shared.open(page) } label: { Label(tr("Open in browser"), systemImage: "arrow.up.forward.square") }.buttonStyle(PillButton()) }
                Button(tr("Close")) { dismiss() }.buttonStyle(PillButton()).keyboardShortcut(.cancelAction).disabled(phase == .installing)
            }
            .padding(.horizontal, 20).frame(height: 56)
            ZStack {
                Theme.canvas
                if let page { SetupWeb(page: page, turn: turn, blocks: model.flag("blockTrackers"), state: $state, caught: install).opacity(state == .ready ? 1 : 0) }
                if state == .loading {
                    VStack(spacing: 14) { ProgressView(); Text(tr("Loading {title}", ["title": addon.name])).font(Typeface.body).foregroundStyle(Theme.inkMuted) }.transition(.opacity)
                }
                if state == .failed || page == nil {
                    PageNote(symbol: "wifi.slash", title: tr("{title} won't load inside Loaf.", ["title": addon.name]),
                             text: tr("Open it in a regular browser, set it up there, then come back and paste the install link below."))
                }
                over
            }
            .animation(Motion.pick(Motion.open, reduce: model.reduceMotion), value: state)
            .animation(Motion.pick(Motion.open, reduce: model.reduceMotion), value: phase)
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("Paste the manifest URL, or click Install on the addon's configuration page above.")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                HStack(spacing: 10) {
                    AddonField(prompt: tr("stremio://… or https://…/manifest.json"), text: $link, symbol: "link", focus: $typing) { install(link) }
                    Button(tr("From clipboard")) { if let s = NSPasteboard.general.string(forType: .string) { link = s; install(s) } }.buttonStyle(PillButton(large: true))
                    Button(tr("Install")) { install(link) }.buttonStyle(PillButton(on: true, large: true)).disabled(link.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if case .failed(let why) = phase { Text(why).font(Typeface.body).foregroundStyle(Theme.danger).transition(.opacity) }
            }
            .padding(20)
        }
        .frame(width: 980, height: 720)
        .background(Theme.surface)
        .interactiveDismissDisabled(phase == .installing)
    }

    @ViewBuilder private var over: some View {
        switch phase {
        case .asking, .failed: EmptyView()
        case .installing:
            VStack(spacing: 14) { ProgressView(); Text(tr("Installing {name}", ["name": addon.name])).font(Typeface.lead).foregroundStyle(Theme.ink) }
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.canvas.opacity(0.94)).transition(.opacity)
        case .done(let name, let update): InstallDone(name: name, update: update, here: here).frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.canvas.opacity(0.94)).transition(.opacity)
        }
    }

    private func install(_ raw: String) {
        if phase == .installing { return }
        if case .done = phase { return }
        guard let url = AddonManager.normalise(raw) else { phase = .failed(tr("Paste a stremio:// link or an https://…/manifest.json URL.")); return }
        phase = .installing
        Task {
            guard let a = await desk.read(url) else { phase = .failed(tr("Couldn't read that addon URL.")); return }
            if model.center.shelf == nil { await model.readShelf() }
            let update = AddonInstall.match(a, in: desk.all, managed: managed) != .new
            guard let kept = await desk.apply(a, managed: managed) else { phase = .failed(tr("Install failed.")); return }
            here = kept == .here
            phase = .done(AddonManager.nameOf(a), update: update)
            try? await Task.sleep(for: .seconds(2))
            dismiss()
        }
    }
}

enum SetupState { case loading, ready, failed }

private struct SetupWeb: NSViewRepresentable {
    let page: URL
    let turn: Int
    /// Requests for ads and trackers don't leave the page.
    let blocks: Bool
    @Binding var state: SetupState
    let caught: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent()
        // Pages made to stand in another app tell their link by a message.
        c.userContentController.addUserScript(WKUserScript(source: """
            window.addEventListener("message", (e) => {
              const d = e.data, u = typeof d === "string" ? d : d && (typeof d.url === "string" ? d.url : d.manifestUrl);
              if (typeof u === "string" && u.length < 65536) window.webkit.messageHandlers.link.postMessage(u);
            });
            """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        c.userContentController.add(Weak(context.coordinator), name: "link")
        let v = WKWebView(frame: .zero, configuration: c)
        v.navigationDelegate = context.coordinator
        v.uiDelegate = context.coordinator
        if blocks {
            Task {
                await c.userContentController.stopAds()
                v.load(URLRequest(url: page))
            }
        } else { v.load(URLRequest(url: page)) }
        context.coordinator.turn = turn
        return v
    }

    func updateNSView(_ v: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.turn != turn { context.coordinator.turn = turn; v.load(URLRequest(url: page)) }
    }

    static func dismantleNSView(_ v: WKWebView, coordinator: Coordinator) {
        v.stopLoading()
        v.configuration.userContentController.removeAllScriptMessageHandlers()
    }

    /// The content controller keeps what handles its messages; this keeps the page from keeping itself.
    private final class Weak: NSObject, WKScriptMessageHandler {
        weak var to: Coordinator?
        init(_ to: Coordinator) { self.to = to }
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { if let s = m.body as? String { to?.take(s) } }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: SetupWeb
        var turn = 0

        init(_ parent: SetupWeb) { self.parent = parent }

        /// True when `s` is a link to an addon, which is then on its way in.
        @discardableResult
        func take(_ s: String) -> Bool {
            guard s.lowercased().hasPrefix("stremio://") || (s.lowercased().hasPrefix("http") && s.contains("manifest.json")) else { return false }
            parent.caught(s)
            return true
        }

        func webView(_ v: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = action.request.url else { return .cancel }
            let scheme = url.scheme?.lowercased() ?? ""
            if scheme == "stremio" { take(url.absoluteString); return .cancel }
            if action.targetFrame?.isMainFrame != false, action.navigationType == .linkActivated, url.path().hasSuffix("manifest.json") { take(url.absoluteString); return .cancel }
            return ["http", "https", "about", "data", "blob"].contains(scheme) ? .allow : .cancel
        }

        /// A page for a window of its own goes to the browser: a key's sign-up, a guide.
        func webView(_ v: WKWebView, createWebViewWith c: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url, !take(url.absoluteString), ["http", "https"].contains(url.scheme?.lowercased() ?? "") { NSWorkspace.shared.open(url) }
            return nil
        }

        func webView(_ v: WKWebView, didFinish navigation: WKNavigation!) { parent.state = .ready }
        func webView(_ v: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { fail(error) }
        func webView(_ v: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { fail(error) }

        private func fail(_ e: Error) {
            // A link that was caught ends its navigation too.
            let e = e as NSError
            if e.code == NSURLErrorCancelled || (e.domain == "WebKitErrorDomain" && e.code == 102) { return }
            if parent.state != .ready { parent.state = .failed }
        }
    }
}
