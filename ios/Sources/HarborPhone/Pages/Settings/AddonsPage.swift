import HarborKit
import SwiftUI
import WebKit

/// An addon's picture, or its letter on a colour that is always the same for it.
struct AddonMark: View {
    let addon: JSON.Object
    var side: CGFloat = 44
    @Environment(\.displayScale) private var scale
    @State private var image: CGImage?

    var body: some View {
        let id = AddonManager.idOf(addon) ?? "", name = AddonManager.nameOf(addon), c = AddonLooks.colours(id: id, name: name), logo = AddonManager.logo(addon)
        ZStack {
            LinearGradient(colors: [Color(hex: c.from), Color(hex: c.to)], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let image { ZStack { Theme.elevated; Image(decorative: image, scale: 1).resizable().scaledToFit() }.transition(.opacity) } else {
                Text(verbatim: AddonLooks.letter(name)).font(.system(size: side * 0.5, weight: .bold)).foregroundStyle(.white)
            }
        }
        .frame(width: side, height: side).clipShape(.rect(cornerRadius: side * 0.22, style: .continuous)).accessibilityHidden(true)
        .task(id: logo) {
            guard let logo else { return image = nil }
            let pixels = ImageCache.bucket(side * scale)
            if let now = ImageCache.shared.cached(logo, pixels: pixels) { return image = now }
            let found = await ImageCache.shared.image(logo, pixels: pixels)
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.25)) { image = found } }
        }
    }
}

/// The addons the profile watches from: on and off, their order, another by its address.
struct AddonsPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var desk = app.extras.addons
        let all = desk.installed, unread = app.center.shelf?.isEmpty == true && app.center.shelfRead == nil
        List {
            if unread { Section { Button { Task { await app.readShelf() } } label: { Line(tr("Try again"), tr("Couldn't reach Loaf. Check your connection and try again.")) } } }
            if app.center.shelf == nil { Section { ProgressView().frame(maxWidth: .infinity) } } else if !all.isEmpty {
                Section {
                    ForEach(all, id: \.self) { InstalledRow(addon: $0) }
                } header: { Text(tr("Installed addons")) } footer: { if let p = app.active, let id = p.shareWith, let main = app.profiles.first(where: { $0.syncId == id }) { Foot(tr("Using {name}'s addons.", ["name": main.name])) } }
            }
            Section {
                Button { desk.sheet = .install("") } label: { Label { Text(tr("Add from URL")) } icon: { NavigationMark("link", size: 21, fallback: "plus") }.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }
                NavigationLink(value: Stop.directory) { Label { Text(tr("Browse addons")) } icon: { NavigationMark("catalogs", size: 22, fallback: "square.grid.2x2") } }
                if (app.center.shelf?.count ?? 0) > 1 { NavigationLink(value: Stop.addonOrder) { Label { Text(tr("Reorder")) } icon: { NavigationMark("sort", size: 21, fallback: "arrow.up.arrow.down") } } }
            } footer: { if app.center.shelf != nil, all.isEmpty, !unread { Foot(tr("No addons installed yet")) } }
        }
        .settingsList().navigationTitle(tr("Addons")).animation(Motion.quick, value: all)
        .task { await desk.open() }
        .refreshes { await app.readShelf() }
        // A link opened from outside leads here too, with its address.
        .sheet(item: $desk.sheet) { if case .install(let link) = $0 { InstallSheet(link: link).environment(app).says(app) } }
    }
}

private struct InstalledRow: View {
    let addon: JSON.Object
    @Environment(AppModel.self) private var app

    var body: some View {
        let desk = app.extras.addons, url = AddonManager.urlOf(addon) ?? "", name = AddonManager.nameOf(addon), on = desk.isOn(url)
        NavigationLink(value: Stop.addon(addon)) {
            HStack(spacing: 14) {
                AddonMark(addon: addon).opacity(on ? 1 : 0.45)
                Line(name, on ? (desk.isHere(url) ? tr("On this device only") : AddonWords.line(addon)) : tr("Off · catalogs and streams hidden")).lineLimit(2).opacity(on ? 1 : 0.7)
                Toggle(name, isOn: Binding { on } set: { desk.turn(url, on: $0) }).labelsHidden().fixedSize().accessibilityHidden(true)
            }
        }
        .accessibilityValue(on ? tr("On") : tr("Off")).accessibilityAction(named: on ? tr("Turn off") : tr("Turn on")) { desk.turn(url, on: !on) }
        .opacity(desk.busy.contains(url) ? 0.5 : 1).animation(Motion.quick, value: on)
        .swipeActions { if !AddonManager.isProtected(addon) { Button(tr("common.remove"), role: .destructive) { app.askToRemove(addon) } } }
    }
}

extension AppModel {
    func askToRemove(_ a: JSON.Object, _ then: ((JSON.Object) -> Void)? = nil) {
        center.confirm(tr("Remove {name}", ["name": AddonManager.nameOf(a)]), "", tr("common.remove")) { [self] in then?(a) ?? extras.addons.remove(a) }
    }
}

extension AddonWords {
    /// What the protocol calls the things an addon gives, in the app's words.
    private static let names = ["catalog": trKey("Catalogs"), "addon_catalog": trKey("Addons"), "meta": trKey("Metadata"), "stream": trKey("Streams"), "subtitles": trKey("Subtitles"), "movie": trKey("Movies"), "series": trKey("Series"), "anime": trKey("Anime"), "channel": trKey("Channel"), "tv": trKey("Live TV")]

    static func known(_ s: String) -> String { names[s].map { tr($0) } ?? capital(s) }

    /// Under its name: what it says of itself, or what it gives.
    static func line(_ a: JSON.Object) -> String {
        if a["manifest"]?.object?["description"]?.text?.isEmpty == false { return capital(about(a)) }
        return AddonManager.resources(a).map(known).joined(separator: " · ")
    }
}

extension AddonManager {
    /// The shared `move` changes places with one addon; a dragged one goes past those between.
    static func drag(_ list: [JSON.Object], url: String, by: Int) -> [JSON.Object] {
        (0..<abs(by)).reduce(list) { l, _ in move(l, url: url, by: by.signum()) }
    }
}

/// The order addons are asked in, which is the order their results come in too.
struct AddonOrderPage: View {
    @Environment(AppModel.self) private var app
    /// The order just made, until the shelf has it: a row let go must not jump back first.
    @State private var made: [JSON.Object]?
    /// How often one was dragged: the order made last stands until its own save is through.
    @State private var drags = 0

    var body: some View {
        let shelf = made ?? app.center.shelf ?? []
        List {
            Section {
                ForEach(shelf, id: \.self) { a in HStack(spacing: 14) { AddonMark(addon: a, side: 34); Line(AddonManager.nameOf(a)) } }
                    .onMove { from, to in
                        guard let at = from.first, let url = AddonManager.urlOf(shelf[at]) else { return }
                        let by = (to > at ? to - 1 : to) - at
                        guard by != 0 else { return }
                        made = AddonManager.drag(shelf, url: url, by: by)
                        drags += 1
                        let mine = drags
                        Task { _ = await app.changeAddons { AddonManager.drag($0, url: url, by: by) }; if mine == drags { made = nil } }
                    }
            } footer: { Foot(tr("Addons are asked in this order.")) }
        }
        .environment(\.editMode, .constant(.active)).settingsList().navigationTitle(tr("Reorder"))
        .task { if app.center.shelf == nil { await app.readShelf() } }
    }
}

/// One addon: what it is, having it or not, its options.
struct AddonPage: View {
    let addon: DirectoryAddon
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var shown = false
    @State private var setup: AddonDesk.Sheet?
    /// Removed once the page is gone: the list behind misses a row that goes while it slides back in.
    @State private var leaves: JSON.Object?
    private var desk: AddonDesk { app.extras.addons }

    var body: some View {
        // The profile's own copy: the one this page was opened from, or the one with its id.
        let own = desk.all.first { AddonManager.urlOf($0) == addon.url } ?? desk.own(addon.manifestId), a = own ?? addon.descriptor, url = AddonManager.urlOf(a) ?? addon.url
        let busy = desk.busy.contains(addon.id) || desk.busy.contains(url), options = AddonManager.configurable(a), m = a["manifest"]?.object
        List {
            Section {
                VStack(spacing: 12) {
                    AddonMark(addon: a, side: 92)
                    Text(AddonManager.nameOf(a)).font(.title2.bold()).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                    if let d = m?["description"]?.text, !d.isEmpty { Text(d).font(.subheadline).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center) }
                }
                .frame(maxWidth: .infinity).listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            Section {
                if own != nil { Toggle(tr("On"), isOn: Binding { desk.isOn(url) } set: { desk.turn(url, on: $0) }) }
                if options { Button { setup = .setup(DirectoryAddon(descriptor: a), managed: own.flatMap(AddonManager.urlOf)) } label: { Line(own == nil ? tr("Configure & install") : tr("Reconfigure")) } }
                if own == nil, !AddonManager.needsSetup(a) { Button { desk.installAsIs(addon) } label: { HStack { Line(options ? tr("Install default") : tr("Install")); if busy { ProgressView() } } }.disabled(busy) }
                if let own, !AddonManager.isProtected(own) { Button { app.askToRemove(own) { leaves = $0; dismiss() } } label: { Line(tr("common.remove"), danger: true) }.disabled(busy) }
            }
            Section {
                if let v = m?["version"]?.text, !v.isEmpty { fact(tr("Version"), v) }
                let gives = AddonManager.resources(a).map(AddonWords.known), types = (m?.strings("types") ?? []).map(AddonWords.known)
                if !gives.isEmpty { fact(tr("Resources"), gives.joined(separator: ", ")) }
                if !types.isEmpty { fact(tr("Types"), types.joined(separator: ", ")) }
                Button { withAnimation(Motion.quick) { shown.toggle() } } label: { Line(shown ? url : AddonManager.maskedUrl(url), shown ? tr("Hide") : tr("Reveal")) }.environment(\.layoutDirection, .leftToRight)
                Button { System.copy(secret: url); app.say(tr("Manifest URL copied"), "checkmark") } label: { Line(tr("Copy URL")) }
            } footer: { Foot(tr("Hidden by default. Manifest paths often carry API keys (debrid tokens, OMDB keys, etc.) you don't want over a shoulder.")) }
        }
        .settingsList().navigationTitle("").animation(Motion.quick, value: own == nil)
        .onDisappear { if let leaves { desk.remove(leaves) } }
        .sheet(item: $setup) { if case .setup(let a, let managed) = $0 { SetupSheet(addon: a, managed: managed).environment(app).says(app) } }
    }

    private func fact(_ name: String, _ value: String) -> some View {
        LabeledContent { Text(value).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.trailing) } label: { Text(name).foregroundStyle(Theme.ink) }
    }
}

/// The community's list of addons, to look through.
struct DirectoryPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var desk = app.extras.addons
        List {
            Section {
                ForEach(desk.rows) { a in
                    NavigationLink(value: Stop.listed(a)) {
                        HStack(spacing: 14) { AddonMark(addon: a.descriptor); Line(a.name, desk.own(a.manifestId) == nil ? AddonWords.line(a.descriptor) : tr("Installed")).lineLimit(2) }
                    }
                    .onAppear { if a.id == desk.rows.last?.id { desk.more() } }
                }
                if desk.loading { ProgressView().frame(maxWidth: .infinity).id(desk.rows.count) }
            } footer: { if !desk.rows.isEmpty { Foot(tr("From stremio-addons.net")) } }
        }
        .overlay {
            if !desk.loading, desk.rows.isEmpty {
                if desk.unreached { Nothing(symbol: "wifi.slash", title: tr("Couldn't load this page"), action: tr("Try again")) { desk.restart() } }
                else if desk.ended { Unfound(query: desk.query) }
            }
        }
        .settingsList().navigationTitle(tr("Browse addons"))
        .searchable(text: $desk.query, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("Search"))
        .onChange(of: desk.query) { desk.restart() }
        .onAppear { if desk.rows.isEmpty { desk.restart() } }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker(tr("Category"), selection: $desk.category) { Text(tr("All")).tag(String?.none); ForEach(desk.categories, id: \.slug) { Text(tr($0.name)).tag(String?.some($0.slug)) } }.pickerStyle(.inline)
                } label: { NavigationMark(symbol: "line.3.horizontal.decrease", size: 20) }.accessibilityLabel(tr("Category"))
            }
        }
        .onChange(of: desk.category) { desk.restart() }
    }
}

// MARK: Installing

/// An addon by its address: what was typed, and what was found there. Another address begins anew.
@MainActor
@Observable
final class AddonEntry {
    var link: String { didSet { if link != oldValue { found = nil; problem = nil } } }
    private(set) var found: JSON.Object?
    private(set) var match = AddonInstall.Match.new
    var problem: String?
    var busy = false
    init(_ link: String) { self.link = link }

    func read(_ app: AppModel) async {
        guard !busy else { return }
        guard let url = AddonManager.normalise(link) else { return problem = tr("Couldn't read that addon URL.") }
        let asked = link
        busy = true; problem = nil
        if app.center.shelf == nil { await app.readShelf() }
        let a = await app.extras.addons.read(url)
        // Something else was typed or pasted meanwhile: what was read isn't what stands there.
        guard link == asked else { return busy = false }
        if let a { match = AddonInstall.match(a, in: app.extras.addons.all, managed: nil) } else { problem = tr("Couldn't read that addon URL.") }
        found = a
        busy = false
    }
}

/// An addon by its address: read, shown, and installed only when asked to.
struct InstallSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var entry: AddonEntry
    @State private var setup: AddonDesk.Sheet?
    @FocusState private var typing: Bool

    init(link: String) { _entry = State(initialValue: AddonEntry(link)) }

    var body: some View {
        let found = entry.found, problem = entry.problem, busy = entry.busy
        NavigationStack {
            List {
                Section {
                    TextField("https://…/manifest.json", text: $entry.link).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.go).focused($typing).onSubmit(read).environment(\.layoutDirection, .leftToRight).disabled(busy)
                    if found == nil { PasteButton(payloadType: String.self) { s in Task { @MainActor in if let s = s.first { entry.link = s; read() } } }.buttonBorderShape(.capsule).tint(Theme.elevated).disabled(busy) }
                } footer: { if let problem { Text(problem).foregroundStyle(Theme.danger) } else if found == nil { Foot(tr("Paste manifest URL or stremio:// link")) } }
                if let found { preview(found) }
            }
            .settingsList().navigationTitle(tr("Add from URL")).animation(Motion.quick, value: found).animation(Motion.quick, value: problem)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() }.disabled(busy) }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else if found == nil { Button(tr("Continue"), action: read).disabled(entry.link.trimmingCharacters(in: .whitespaces).isEmpty) }
                }
            }
        }
        .task { if entry.link.isEmpty { typing = true } else { read() } }
        .sheet(item: $setup, onDismiss: { dismiss() }) { if case .setup(let a, let managed) = $0 { SetupSheet(addon: a, managed: managed).environment(app) } }
        .interactiveDismissDisabled(busy)
    }

    @ViewBuilder private func preview(_ a: JSON.Object) -> some View {
        Section {
            HStack(alignment: .top, spacing: 14) {
                AddonMark(addon: a, side: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text(AddonManager.nameOf(a)).font(.headline)
                    if let d = a["manifest"]?.object?["description"]?.text, !d.isEmpty { Text(d).font(.subheadline).foregroundStyle(Theme.inkMuted).lineLimit(5) }
                }
            }
            .padding(.vertical, 4)
        } footer: { if case .replace(_, let name) = entry.match { Foot(tr("Looks like a re-configure of {name}. We'll replace the existing entry so you don't end up with two copies.", ["name": name])) } }
        Section {
            if entry.match == .there { Text(tr("Installed")).foregroundStyle(Theme.inkMuted) } else {
                if AddonManager.needsSetup(a) { Button { setup = .setup(DirectoryAddon(descriptor: a), managed: nil) } label: { Line(tr("Configure & install")) } } else {
                    Button { install(a) } label: { Line(entry.match == .new ? tr("Install") : tr("Update")) }.disabled(entry.busy)
                }
            }
        }
    }

    private func read() {
        if AddonManager.normalise(entry.link) != nil { typing = false }
        Task { await entry.read(app) }
    }

    private func install(_ a: JSON.Object) {
        guard !entry.busy else { return }
        entry.busy = true
        Task {
            let kept = await app.extras.addons.apply(a, managed: nil)
            entry.busy = false
            guard let kept else { return entry.problem = tr("Install failed.") }
            app.say("\(AddonDesk.words(kept)) · \(AddonManager.nameOf(a))", "checkmark")
            dismiss()
        }
    }
}

/// An addon's own page of options, with nothing kept of it. The link its Install button makes is caught and installed.
struct SetupSheet: View {
    let addon: DirectoryAddon
    let managed: String?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var state = SetupState.loading
    @State private var turn = 0
    @State private var busy = false

    var body: some View {
        let page = AddonManager.optionsPage(addon.url).flatMap(URL.init)
        NavigationStack {
            ZStack {
                if let page { SetupWeb(page: page, turn: turn, state: $state, caught: install).ignoresSafeArea(edges: .bottom).opacity(state == .ready && !busy ? 1 : 0) }
                if state == .failed || page == nil {
                    Nothing(symbol: "wifi.slash", title: tr("{title} won't load inside Loaf.", ["title": addon.name]), text: tr("Open it in a regular browser, set it up there, then come back and paste the install link."), action: tr("Try again")) { state = .loading; turn += 1 }
                } else if state == .loading || busy { ProgressView(busy ? tr("Installing {name}", ["name": addon.name]) : tr("Loading {title}", ["title": addon.name])).transition(.opacity) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.canvas).animation(Motion.quick, value: state).animation(Motion.quick, value: busy)
            .navigationTitle(addon.name).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() }.disabled(busy) }
                if let page { ToolbarItem(placement: .topBarTrailing) { Button { System.open(page) } label: { NavigationMark(symbol: "safari", size: 20) }.accessibilityLabel(tr("Open in browser")) } }
            }
        }
        .interactiveDismissDisabled(busy)
    }

    private func install(_ raw: String) {
        guard !busy, let url = AddonManager.normalise(raw) else { return }
        busy = true
        Task {
            let desk = app.extras.addons
            if app.center.shelf == nil { await app.readShelf() }
            guard let a = await desk.read(url) else { busy = false; return app.say(tr("Couldn't read that addon URL."), "exclamationmark.triangle") }
            guard let kept = await desk.apply(a, managed: managed) else { busy = false; return app.say(tr("Install failed."), "exclamationmark.triangle") }
            app.say("\(managed == nil ? AddonDesk.words(kept) : tr("Updated")) · \(AddonManager.nameOf(a))", "checkmark")
            dismiss()
        }
    }
}

enum SetupState { case loading, ready, failed }

private struct SetupWeb: UIViewRepresentable {
    let page: URL
    let turn: Int
    @Binding var state: SetupState
    let caught: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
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
        v.isOpaque = false
        v.backgroundColor = .black
        v.load(URLRequest(url: page))
        context.coordinator.turn = turn
        return v
    }

    func updateUIView(_ v: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.turn != turn { context.coordinator.turn = turn; v.load(URLRequest(url: page)) }
    }

    static func dismantleUIView(_ v: WKWebView, coordinator: Coordinator) {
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
            if let url = action.request.url, !take(url.absoluteString), ["http", "https"].contains(url.scheme?.lowercased() ?? "") { System.open(url) }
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
