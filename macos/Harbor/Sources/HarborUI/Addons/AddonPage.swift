import HarborKit
import SwiftUI

/// One addon in full (addon-detail.tsx): what it is, installing it and its options, its documentation, what its
/// manifest says, and others like it.
struct AddonPage: View {
    let model: AppModel
    let addon: DirectoryAddon
    let active: Bool
    @State private var keys = SpotKeys()
    @State private var documentation: [Documentation.Block] = []
    @State private var whole = false
    @State private var shown = false
    @State private var copied: String?
    @State private var others: (related: [DirectoryAddon], recommended: [DirectoryAddon]) = ([], [])
    @FocusState private var focused: Bool

    private var desk: AddonDesk { model.extras.addons }
    /// The profile's own copy: the one this page was opened from, or the one with its id.
    private var own: JSON.Object? { desk.all.first { AddonManager.urlOf($0) == addon.url } ?? desk.own(addon.manifestId) }
    private var descriptor: JSON.Object { own ?? addon.descriptor }
    private var url: String { AddonManager.urlOf(descriptor) ?? addon.url }
    private var listed: DirectoryAddon? { addon.slug != nil ? addon : addon.manifestId.flatMap { desk.index[$0] } }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 40) {
                    head
                    if !documentation.isEmpty { docs.padding(.horizontal, Theme.pageInset).transition(.opacity) }
                    project.padding(.horizontal, Theme.pageInset)
                    rail(tr("More like this"), others.related, "related")
                    rail(tr("Recommended for you"), others.recommended, "for")
                }
                .padding(.bottom, 72)
                .background(alignment: .top) { PlaceTop() }
            }
            .topButton()
            .onAppear { keys.moved = { id in withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { proxy.scrollTo(id) } } }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .background(Theme.canvas)
        .holdsKeys($focused, when: active && desk.sheet == nil, model: model)
        .spotKeys(keys, start: "main", back: model.back)
        .task { await load() }
    }

    private func load() async {
        // After the page has opened: ranking the whole directory takes a moment.
        try? await Task.sleep(for: .milliseconds(model.reduceMotion ? 0 : 420))
        if desk.index.isEmpty { await desk.open() }
        let found = desk.others(addon)
        withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { others = found }
        guard let slug = listed?.slug, let text = await desk.directory.detail(slug)?.documentation else { return }
        let blocks = Documentation.blocks(text)
        withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { documentation = blocks }
    }

    // MARK: Head

    private var head: some View {
        HStack(alignment: .top, spacing: 28) {
            AddonMark(addon: descriptor, size: 128)
            VStack(alignment: .leading, spacing: 12) {
                Text([tr("Community"), AddonWords.kind(AddonKind(descriptor))].joined(separator: " · ")).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted)
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(AddonManager.nameOf(descriptor)).pageTitle().foregroundStyle(Theme.ink)
                    if let l = listed, l.stars > 0 { StarCount(stars: l.stars).scaleEffect(1.15) }
                }
                if let up = addon.manifestId.flatMap({ desk.rose[$0] }) {
                    Label(up == 1 ? tr("Rising · +{n} star in 24h", ["n": 1]) : tr("Rising · +{n} stars in 24h", ["n": up]), systemImage: "arrow.up.right")
                        .labelStyle(TightLabel()).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.success)
                }
                if let d = descriptor["manifest"]?.object?["description"]?.text, !d.isEmpty {
                    Text(d).font(Typeface.lead).foregroundStyle(Theme.ink.opacity(0.8)).lineSpacing(4).textSelection(.enabled).frame(maxWidth: 720, alignment: .leading)
                }
                if AddonManager.isAdult(descriptor) { Text(tr("Adult")).font(Typeface.small.weight(.medium)).foregroundStyle(Theme.inkMuted).padding(.horizontal, 9).frame(height: 22).background(Theme.fill, in: .capsule) }
                buttons.padding(.top, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Theme.pageInset).padding(.top, 88).padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .top) {
            // One without a picture of its own has Loaf's coastline behind it.
            let own = descriptor["manifest"]?.object?["background"]?.text.flatMap { $0.hasPrefix("http") ? $0 : nil }
            if let b = own ?? Bundle.main.url(forResource: "coastline", withExtension: "svg", subdirectory: "addon-logos")?.absoluteString {
                Color.clear.overlay(alignment: own == nil ? .bottom : .center) {
                    RemoteImage(b, width: 1600, height: 900).frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                }
                .clipped().allowsHitTesting(false)
                .opacity(own == nil ? 0.6 : 0.4)
                .overlay(LinearGradient(colors: [Theme.canvas.opacity(own == nil ? 0.32 : 0.2), Theme.canvas], startPoint: .top, endPoint: .bottom))
                .underSidebar()
            }
        }
    }

    private var buttons: some View {
        let busy = desk.busy.contains(addon.id) || desk.busy.contains(url), options = AddonManager.configurable(descriptor)
        let setup = { desk.sheet = .setup(DirectoryAddon(descriptor: descriptor), managed: own.flatMap(AddonManager.urlOf)) }
        return Flow(spacing: 10) {
            if let own {
                if options { main(tr("Reconfigure"), "slider.horizontal.3", "main", go: setup) }
                if !AddonManager.isProtected(own) { side(busy ? tr("Removing") : tr("Remove"), "trash", "remove") { desk.remove(own) }.disabled(busy) }
                else { Label { Text(tr("Installed")) } icon: { NavigationMark("check", size: 16, fallback: "checkmark") }.font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted).frame(height: 36).padding(.trailing, 8) }
            } else if options {
                main(tr("Configure & install"), "slider.horizontal.3", "main", go: setup)
                if !AddonManager.needsSetup(descriptor) { side(busy ? tr("Installing") : tr("Install default"), "plus", "default") { desk.installAsIs(addon) }.disabled(busy) }
            } else {
                main(busy ? tr("Installing") : tr("Install"), "plus", "main") { desk.installAsIs(addon) }.disabled(busy)
            }
            side(copied == "https" ? tr("Copied") : tr("Copy URL"), copied == "https" ? "checkmark" : "doc.on.doc", "copy") { copy("https", url) }
            side(copied == "stremio" ? tr("Copied") : tr("stremio:// link"), copied == "stremio" ? "checkmark" : "link", "link") { copy("stremio", AddonManager.stremioLink(url)) }
            if let store = AddonLooks.hostedElsewhere(id: AddonManager.idOf(descriptor) ?? "", name: AddonManager.nameOf(descriptor), url: url) {
                let go = { _ = NSWorkspace.shared.open(store) }
                Button(action: go) {
                    HStack(spacing: 7) {
                        RemoteImage(Bundle.main.url(forResource: "elfhosted", withExtension: "svg", subdirectory: "addon-logos")?.absoluteString, width: 16, height: 16, contentMode: .fit).frame(width: 16, height: 16)
                        Text(tr("Hosted elsewhere"))
                        NavigationMark(symbol: "arrow.up.right", size: 16).imageScale(.small).foregroundStyle(Theme.inkMuted)
                    }
                }
                .buttonStyle(PillButton(large: true)).help(store.host() ?? "").spot("hosted", radius: 22, press: go)
            }
            if let slug = listed?.slug {
                side(tr("On Stremio-Addons"), "arrow.up.forward.square", "site") { go(AddonDirectory.page(of: slug)) }
                side(tr("Rate"), "star", "rate") {
                    go(AddonDirectory.rating(of: slug))
                    model.say(tr("Opening stremio-addons.net in your browser to sign in and rate"), "star")
                }
            }
        }
        .animation(Motion.quick, value: own == nil)
    }

    private func main(_ label: String, _ symbol: String, _ id: String, go: @escaping () -> Void) -> some View {
        Button(action: go) { Label(label, systemImage: symbol) }.buttonStyle(PillButton(on: true, large: true)).spot(id, radius: 22, press: go)
    }

    private func side(_ label: String, _ symbol: String, _ id: String, go: @escaping () -> Void) -> some View {
        Button(action: go) { Label(label, systemImage: symbol).contentTransition(.symbolEffect(.replace)) }.buttonStyle(PillButton(large: true)).spot(id, radius: 22, press: go)
    }

    private func go(_ address: String) { if let u = URL(string: address) { NSWorkspace.shared.open(u) } }

    private func copy(_ kind: String, _ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        withAnimation(Motion.quick) { copied = kind }
        model.say(kind == "stremio" ? tr("Stremio link copied") : tr("Manifest URL copied"), "checkmark")
        Task { try? await Task.sleep(for: .milliseconds(1600)); withAnimation(Motion.quick) { if copied == kind { copied = nil } } }
    }

    // MARK: Documentation

    private var docs: some View {
        let long = documentation.count > 12
        return VStack(alignment: .leading, spacing: 16) {
            AddonHeading(title: tr("Documentation"), note: tr("From stremio-addons.net"))
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(documentation.prefix(whole || !long ? documentation.count : 10).enumerated()), id: \.offset) { _, b in DocBlock(block: b).transition(.opacity) }
            }
            .frame(maxWidth: 760, alignment: .leading)
            .environment(\.openURL, OpenURLAction { u in
                guard ["http", "https"].contains(u.scheme?.lowercased() ?? "") else { return .discarded }
                return .systemAction
            })
            if long {
                let turn = { withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { whole.toggle() } }
                Button(whole ? tr("Show less") : tr("Show full documentation"), action: turn).buttonStyle(PillButton()).spot("docs", radius: 19, press: turn)
            }
        }
    }

    // MARK: Project

    private var facts: [(String, String)] {
        guard let m = descriptor["manifest"]?.object else { return [] }
        var out: [(String, String)] = []
        if let v = m["version"]?.text, !v.isEmpty { out.append((tr("Version"), v)) }
        let gives = AddonManager.resources(descriptor).map(AddonWords.capital), types = (m.strings("types") ?? []).map(AddonWords.capital), ids = m.strings("idPrefixes") ?? []
        if !gives.isEmpty { out.append((tr("Resources"), gives.joined(separator: ", "))) }
        if !types.isEmpty { out.append((tr("Types"), types.joined(separator: ", "))) }
        if !ids.isEmpty { out.append((tr("ID prefixes"), ids.prefix(3).joined(separator: ", ") + (ids.count > 3 ? " +\(ids.count - 3)" : ""))) }
        if let n = m["catalogs"]?.array?.count, n > 0 { out.append((tr("Catalogs"), "\(n)")) }
        if m["behaviorHints"]?.object?["p2p"]?.bool == true { out.append((tr("P2P"), tr("Yes"))) }
        if let id = AddonManager.idOf(descriptor) { out.append((tr("ID"), id)) }
        return out
    }

    private var project: some View {
        VStack(alignment: .leading, spacing: 16) {
            AddonHeading(title: tr("Project information"), note: tr("Pulled from manifest"))
            VStack(alignment: .leading, spacing: 0) {
                ForEach(facts, id: \.0) { k, v in line(k) { Text(v).textSelection(.enabled).multilineTextAlignment(.trailing) } }
                line(tr("Manifest URL"), last: true) {
                    HStack(spacing: 10) {
                        Text(shown ? url : AddonManager.maskedUrl(url)).font(.system(size: 12.5, design: .monospaced)).lineLimit(shown ? 4 : 1).textSelection(.enabled).contentTransition(.opacity)
                        let turn = { withAnimation(Motion.quick) { shown.toggle() } }
                        Button(shown ? tr("Hide") : tr("Reveal"), action: turn).buttonStyle(PillButton()).spot("reveal", radius: 19, press: turn)
                            .help(shown ? tr("Hide the full URL") : tr("URLs can carry debrid keys or tokens; reveal when you need to copy"))
                    }
                }
            }
            .frame(maxWidth: 760)
            if !shown {
                Text(tr("Hidden by default. Manifest paths often carry API keys (debrid tokens, OMDB keys, etc.) you don't want over a shoulder."))
                    .font(Typeface.small).foregroundStyle(Theme.inkSubtle).frame(maxWidth: 760, alignment: .leading)
            }
        }
    }

    private func line<V: View>(_ label: String, last: Bool = false, @ViewBuilder _ value: () -> V) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 24) {
            Text(label).foregroundStyle(Theme.inkMuted)
            Spacer(minLength: 0)
            value().foregroundStyle(Theme.ink)
        }
        .font(.system(size: 13.5)).padding(.vertical, 12).frame(minHeight: 44)
        .overlay(alignment: .bottom) { if !last { Rectangle().fill(Theme.ink.opacity(0.06)).frame(height: 1) } }
    }

    @ViewBuilder private func rail(_ title: String, _ list: [DirectoryAddon], _ place: String) -> some View {
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                AddonHeading(title: title).padding(.horizontal, Theme.pageInset)
                AddonCards(model: model, desk: desk, addons: list, place: place)
            }
            .transition(.opacity)
        }
    }
}

private struct DocBlock: View {
    let block: Documentation.Block

    var body: some View {
        switch block {
        case .heading(let n, let s): words(s).font(.system(size: n <= 1 ? 18 : n == 2 ? 16 : 14.5, weight: .semibold)).foregroundStyle(Theme.ink).padding(.top, 8)
        case .text(let s): body(s)
        case .item(let deep, let mark, let s):
            HStack(alignment: .firstTextBaseline, spacing: 8) { Text(verbatim: mark).foregroundStyle(Theme.inkSubtle).monospacedDigit(); body(s) }
                .font(.system(size: 14)).padding(.leading, CGFloat(deep) * 18)
        case .quote(let s): body(s).padding(.leading, 14).overlay(alignment: .leading) { Capsule().fill(Theme.edge).frame(width: 3) }
        case .code(let s):
            Text(verbatim: s).font(.system(size: 12.5, design: .monospaced)).foregroundStyle(Theme.ink.opacity(0.85)).textSelection(.enabled)
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Theme.fillWell, in: .rect(cornerRadius: 10))
        case .picture(let u): RemoteImage(u, width: 760, height: 400, contentMode: .fit).frame(maxWidth: 760, maxHeight: 360, alignment: .leading).clipShape(.rect(cornerRadius: 10))
        case .line: Rectangle().fill(Theme.ink.opacity(0.08)).frame(height: 1).padding(.vertical, 6)
        }
    }

    private func body(_ s: String) -> some View {
        words(s).font(.system(size: 14)).foregroundStyle(Theme.ink.opacity(0.78)).lineSpacing(4).textSelection(.enabled).tint(Theme.ink).fixedSize(horizontal: false, vertical: true)
    }

    private func words(_ s: String) -> Text {
        guard var a = try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return Text(verbatim: s) }
        for r in a.runs where r.link != nil { a[r.range].underlineStyle = .single }
        return Text(a)
    }
}
