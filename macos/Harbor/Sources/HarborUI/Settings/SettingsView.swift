import AppKit
import HarborKit
import SwiftUI

/// Settings, over the place it was opened from: a page's name, its tabs, and its rows in one calm
/// column. The sidebar beside it lists the pages (SettingsSidebar).
struct SettingsView: View {
    let model: AppModel
    @State private var keys = SettingsKeys()
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var center: SettingsCenter { model.center }
    private var page: SettingsPage { SettingsCatalog.page(center.page) ?? SettingsCatalog.pages[0] }

    var body: some View {
        let page = page, tab = center.tab(of: page)
        VStack(spacing: 0) {
            header(page, tab)
            ZStack {
                Group {
                    if let inner = center.inner.last {
                        SettingsInnerPage(model: model, inner: inner).id(inner)
                    } else {
                        TabPage(model: model, tab: tab).id("\(page.id).\(tab.id)")
                    }
                }
                .transition(slide)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.canvas)
        .coordinateSpace(.named("settings"))
        .overlay(alignment: .bottom) { note }
        .environment(\.settingsKeys, keys)
        .sounds(.open)
        .holdsKeys($focused, when: center.isOpen && center.dialog == nil, model: model)
        .onKeyPress(.upArrow) { onPage { keys.move(-1) } }
        .onKeyPress(.downArrow) { onPage { keys.move(1) } }
        .onSideKeys { by in onPage { if keys.lit == nil { nextTab(by) } else { keys.step(by) } } }
        .onKeyPress(.return) { onPage { keys.press() } }
        .onKeyPress(.space) { onPage { keys.press() } }
        .onKeyPress(.escape) { escape(); return .handled }
        .overlay { dialog }
        .environment(\.settingsLeaveField) { focused = true }
        .onChange(of: center.page) { keys.clear(); focused = true }
        .onChange(of: center.inner) { keys.clear(); focused = true }
        // Escape from wherever the keyboard is (the page list, a button just pressed).
        .background { Button("", action: escape).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
    }

    /// The page's keys, which a field being typed in keeps for itself, and a question over the page.
    private func onPage(_ act: () -> Void) -> KeyPress.Result {
        if center.dialog != nil || NSApp.keyWindow?.firstResponder is NSTextView { return .ignored }
        act()
        return .handled
    }

    private func escape() {
        if center.dialog != nil { center.waveDialogAway(); return }
        if keys.lit != nil, center.inner.isEmpty { keys.clear() } else if !center.inner.isEmpty { center.pop() } else { model.closeSettings() }
    }

    private func nextTab(_ by: Int) {
        guard center.inner.isEmpty, case let tabs = page.tabs.filter({ $0.shown(model) }), let i = tabs.firstIndex(where: { $0.id == center.tab(of: page).id }), tabs.indices.contains(i + by) else { return }
        center.show(tab: tabs[i + by].id)
    }

    private var slide: AnyTransition {
        if reduceMotion { return .opacity }
        let way: CGFloat = (center.forward ? 1 : -1) * (model.language == "ar" ? -1 : 1)
        return .asymmetric(insertion: .opacity.combined(with: .offset(x: 48 * way)), removal: .opacity.combined(with: .offset(x: -48 * way)))
    }

    // MARK: Header

    private func header(_ page: SettingsPage, _ tab: SettingsTab) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                if let inner = center.inner.last {
                    Text(inner.title(model)).font(Typeface.title).foregroundStyle(Theme.ink).lineLimit(1)
                } else {
                    Text(tr(page.label)).font(Typeface.title).foregroundStyle(Theme.ink)
                }
                Spacer()
                if center.inner.isEmpty, let says = page.says?(model) {
                    HStack(spacing: 8) {
                        Circle().fill(Theme.success).frame(width: 7, height: 7)
                        Text(says).font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.inkMuted).lineLimit(1).contentTransition(.numericText())
                    }
                    .transition(.opacity)
                }
            }
            .frame(height: 34)
            .animation(Motion.quick, value: page.says?(model))
            if page.tabs.count > 1, center.inner.isEmpty {
                SettingsTabs(model: model, tabs: page.tabs.filter { $0.shown(model) }, picked: tab.id) { center.show(tab: $0) }.transition(.opacity)
            }
        }
        .settingsColumn()
        .padding(.top, 60)
        .padding(.bottom, 4)
    }

    private var dialog: some View {
        ZStack {
            if let d = center.dialog {
                Rectangle().fill(.black.opacity(0.55)).onTapGesture { center.waveDialogAway() }.transition(.opacity)
                d.content
                    .padding(28)
                    .background(Theme.surface, in: .rect(cornerRadius: 22))
                    .shadow(color: .black.opacity(0.5), radius: 40, y: 20)
                    // Clear of the button back in a low window.
                    .padding(.vertical, 54).padding(.horizontal, 12)
                    .environment(\.settingsKeys, nil)
                    .id(d.id)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.95)))
            }
        }
    }

    private var note: some View {
        ZStack {
            if let n = center.note {
                Text(n.text).font(.system(size: 13, weight: .medium)).foregroundStyle(n.bad ? Theme.danger : Theme.ink)
                    .padding(.horizontal, 18).padding(.vertical, 11)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.bottom, 28)
                    .transition(.opacity.combined(with: .offset(y: 10)))
            }
        }
    }
}

extension View {
    /// The column every page keeps to, with the page's own margin beside it.
    func settingsColumn() -> some View {
        frame(maxWidth: 860, alignment: .leading).padding(.horizontal, Theme.pageInset).frame(maxWidth: .infinity)
    }
}

/// The tabs of a page, with a line that slides under the open one.
private struct SettingsTabs: View {
    let model: AppModel
    let tabs: [SettingsTab]
    let picked: String
    let pick: (String) -> Void
    @Namespace private var space

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(26)
            row(16)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) { row(16) }.scrollIndicators(.never)
                    .onAppear { proxy.scrollTo(picked) }
                    .onChange(of: picked) { withAnimation(Motion.quick) { proxy.scrollTo(picked) } }
            }
        }
        .background(alignment: .bottom) { Rectangle().fill(Theme.ink.opacity(0.07)).frame(height: 1) }
    }

    private func row(_ gap: CGFloat) -> some View {
        HStack(spacing: gap) {
            ForEach(tabs) { t in
                let on = t.id == picked
                Button { pick(t.id) } label: {
                    let dot = t.dot(model)
                    HStack(spacing: 7) {
                        if let logo = t.logo { TrackerLogo(file: logo, size: 16).opacity(on ? 1 : 0.65) }
                        Text(tr(t.label))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(on ? Theme.ink : Theme.inkSubtle)
                            .lineLimit(1).fixedSize()
                        if dot { Circle().fill(Theme.success).frame(width: 6, height: 6).transition(.scale.combined(with: .opacity)).accessibilityLabel(tr("Connected")) }
                    }
                    .animation(Motion.quick, value: dot)
                        .padding(.vertical, 10)
                        .overlay(alignment: .bottom) {
                            if on { Capsule().fill(Theme.ink).frame(height: 2).matchedGeometryEffect(id: "line", in: space) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .fixedSize()
            }
            Spacer(minLength: 0)
        }
    }
}

/// A page's scrolling column, which follows the row the keyboard is on and the one search opened.
struct SettingsScroll<Content: View>: View {
    let model: AppModel
    @ViewBuilder var content: Content
    @Environment(\.settingsKeys) private var keys
    @State private var position = ScrollPosition(edge: .top)
    @State private var off = 0.0

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 34) { content }
                    .settingsColumn()
                    .padding(.top, 34)
                    .padding(.bottom, 96)
            }
            .scrollPosition($position)
            .onScrollGeometryChange(for: Double.self) { $0.contentOffset.y + $0.contentInsets.top } action: { off = $1 }
            .task {
                // Growing out of the button leaves AppKit's scroll view a few points off its top.
                var last = off
                for _ in 0..<9 {
                    try? await Task.sleep(for: .milliseconds(220))
                    if abs(off) > 0.1, abs(off) < 16, abs(off - last) < 1 { position.scrollTo(edge: .top) }
                    last = off
                }
            }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 18)
                    Color.black
                }
            }
            .onChange(of: keys?.lit) { _, id in if let id { withAnimation(Motion.quick) { proxy.scrollTo(id) } } }
            .task(id: model.center.found) {
                guard let id = model.center.found else { return }
                // After the page has slid in, so the rows are where they stay.
                try? await Task.sleep(for: .milliseconds(420))
                withAnimation(Motion.quick) { proxy.scrollTo(id, anchor: .center) }
                keys?.lit = id
                try? await Task.sleep(for: .seconds(1.6))
                if keys?.lit == id { keys?.lit = nil }
                model.center.found = nil
            }
        }
    }
}

/// One tab: its sections, each a heading over rows or a part of its own.
private struct TabPage: View {
    let model: AppModel
    let tab: SettingsTab

    var body: some View {
        SettingsScroll(model: model) {
            ForEach(Array(tab.sections.enumerated()), id: \.offset) { _, section in
                if section.shown(model) {
                    VStack(alignment: .leading, spacing: 12) {
                        if section.title != nil || section.group != nil || section.subtitle != nil {
                            SettingHeading(title: section.title.map { tr($0) }, subtitle: section.subtitle.map { tr($0, section.filled.mapValues { tr($0) }) }, group: section.group.map { tr($0) })
                        }
                        if let part = section.view {
                            SettingsPartView(model: model, part: part)
                        } else {
                            SettingLines {
                                ForEach(section.rows.filter { $0.shown(model) }) { CatalogRow(model: model, row: $0) }
                            }
                            .animation(Motion.quick, value: section.rows.map { $0.shown(model) })
                        }
                    }
                }
            }
        }
    }
}

private struct SettingsPartView: View {
    let model: AppModel
    let part: SettingsPart

    var body: some View {
        switch part {
        case .you: YouPart(model: model)
        case .profiles: ProfilesPart(model: model)
        case .harborAccount: HarborAccountPart(model: model)
        case .stremio: StremioPart(model: model)
        case .addons: AddonsPart(model: model)
        case .letterboxd: LetterboxdPart(model: model)
        case .appLanguage: AppLanguagePart(model: model)
        case .homeRows: HomeRowsPart(model: model)
        case .pageLayouts: PageLayoutsPart(model: model)
        case .streamPriority: StreamPriorityPart(model: model)
        case .streamFilters: StreamFiltersPart(model: model)
        case .subtitlePreview: SubtitlePreviewPart(model: model)
        case .savedLooks: SavedLooksPart(model: model)
        case .subtitleFonts: SubtitleFontsPart(model: model)
        case .dials: DialsPart(model: model)
        case .mpvOptions: MpvOptionsPart(model: model)
        case .shortcuts: ShortcutsPart(model: model)
        case .subtitleSources: SubtitleSourcesPart(model: model)
        case .subtitleSync: SubtitleSyncPart(model: model)
        case .communitySync: CommunitySyncPart(model: model)
        case .subtitleOrder: SubtitleOrderPart(model: model)
        case .homeServers: HomeServersPart(model: model)
        case .keys(let rows): KeysPart(model: model, rows: rows)
        case .languages(let field, let original): LanguageListPart(model: model, field: field, original: original)
        case .homeLanguages: HomeLanguagesPart(model: model)
        case .metaSources: MetaSourcesPart(model: model)
        case .about: AboutPart(model: model)
        case .choices(let field, let list): ChoicesPart(model: model, field: field, list: list)
        case .note(let text): NotePart(text: text)
        case .shaderPacks(let ids): ShaderPacksPart(model: model, ids: ids)
        case .anime4k: Anime4KPart(model: model)
        case .torrentEngine: TorrentEnginePart(model: model)
        case .relay: RelayPart(model: model)
        case .backup: BackupPart(model: model)
        case .repair: RepairPart(model: model)
        case .made(let part): part(model)
        case .caches(let which): CachesPart(model: model, which: which)
        case .licences: LicencesPart(model: model)
        case .credits: CreditsPart()
        case .plugins: InstalledPluginsPart(model: model)
        case .pluginRepos: PluginReposPart(model: model)
        case .player(let p): PlayerPartView(model: model, part: p)
        case .debridKeys(let rows): DebridKeysPart(model: model, rows: rows)
        case .usenet: UsenetPart(model: model)
        case .streamingCatalogs: StreamingCatalogsPart(model: model)
        }
    }
}

struct SettingsInnerPage: View {
    let model: AppModel
    let inner: SettingsInner

    var body: some View {
        SettingsScroll(model: model) {
            switch inner {
            case .profile(let id): ProfileEditorPart(model: model, id: id)
            case .filter(let id): StreamFilterEditorPart(model: model, id: id)
            case .plugin(let id): PluginSettingsPart(model: model, id: id)
            }
        }
    }
}

extension SettingsInner {
    @MainActor func title(_ model: AppModel) -> String {
        switch self {
        case .profile(let id): model.profiles.first { $0.syncId == id }.map { tr("Edit {name}", ["name": $0.name]) } ?? tr("Profiles")
        case .filter(let id): model.streamFilter(id)?.name ?? tr("New filter")
        case .plugin(let id): PluginDesk.shared.plugin(id)?.entry.name ?? tr("Plugins")
        }
    }
}

// MARK: Opening

/// Tells where a view stands in the window, without drawing anything anew.
struct WindowFrame: NSViewRepresentable {
    let changed: (CGRect) -> Void

    final class Probe: NSView {
        var changed: ((CGRect) -> Void)?
        private var last = CGRect.null

        override func layout() { super.layout(); tell() }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); tell() }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func tell() {
            guard let content = window?.contentView else { return }
            let r = convert(bounds, to: nil)
            let now = CGRect(x: r.minX, y: content.bounds.height - r.maxY, width: r.width, height: r.height)
            guard now != last, now.width > 0 else { return }
            last = now
            Task { @MainActor in changed?(now) }
        }
    }

    func makeNSView(context: Context) -> Probe {
        let v = Probe()
        v.changed = changed
        return v
    }

    func updateNSView(_ v: Probe, context: Context) { v.changed = changed; v.tell() }
}

/// Settings growing out of the button that was pressed, and shrinking back into it: one rectangle
/// from the button's place to the page's, the page scaled to its width inside.
struct GrowFromButton: ViewModifier, Animatable {
    var progress: Double
    let button: CGRect
    let container: CGRect
    @Environment(\.layoutDirection) private var direction

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = progress, full = container.size
        let start = CGRect(x: button.minX - container.minX, y: button.minY - container.minY, width: max(button.width, 1), height: max(button.height, 1))
        let width = start.width + (full.width - start.width) * p, height = start.height + (full.height - start.height) * p
        // Drawn, not laid out: a view on its way out keeps the size it had.
        let pane = Pane(size: CGSize(width: width, height: height), radius: p < 1 ? 14 * (1 - p) + 2 : 0)
        content
            .environment(\.layoutDirection, direction)
            .frame(width: full.width, height: full.height)
            .opacity(min(1, max(0, p * 2.2 - 0.25)))
            .scaleEffect(max(width / max(full.width, 1), 0.01), anchor: .topLeading)
            .background(pane.fill(p < 1 ? Theme.elevated.mix(with: Theme.canvas, by: min(1, p * 1.6)) : Theme.canvas))
            .overlay(alignment: .topLeading) {
                Image(systemName: "gearshape").font(.system(size: 15)).foregroundStyle(Theme.ink)
                    .frame(width: start.width, height: start.height)
                    .offset(x: (width - start.width) / 2, y: (height - start.height) / 2)
                    .opacity(max(0, 1 - p * 5)).allowsHitTesting(false)
            }
            .clipShape(pane)
            .shadow(color: .black.opacity(0.45 * (1 - p)), radius: 24, y: 10)
            .offset(x: container.minX + start.minX * (1 - p), y: container.minY + start.minY * (1 - p))
            .environment(\.layoutDirection, .leftToRight) // the rectangles are measured from the left
    }
}

private struct Pane: Shape {
    let size: CGSize
    let radius: Double

    func path(in rect: CGRect) -> Path {
        Path(roundedRect: CGRect(origin: rect.origin, size: size), cornerRadius: radius, style: .continuous)
    }
}

/// Settings over the page, beneath the sidebar that lists its own.
struct SettingsLayer: View {
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        GeometryReader { geo in
            let own = geo.frame(in: .global)
            ZStack(alignment: .topLeading) {
                if model.center.isOpen, own.width > 0 {
                    let place = CGRect(origin: .zero, size: own.size), button = model.center.button.offsetBy(dx: -own.minX, dy: -own.minY)
                    let page = SettingsView(model: model)
                        .besideSidebar()
                        .environment(\.layoutDirection, direction)
                        .frame(width: place.width, height: place.height)
                        .clipped()
                    if reduceMotion {
                        page.offset(x: place.minX, y: place.minY).transition(.opacity)
                    } else {
                        page.transition(.modifier(
                            active: GrowFromButton(progress: 0, button: button, container: place),
                            identity: GrowFromButton(progress: 1, button: button, container: place)))
                    }
                }
            }
            .frame(width: own.width, height: own.height, alignment: .topLeading)
            .environment(\.layoutDirection, .leftToRight)
        }
        .ignoresSafeArea()
        .allowsHitTesting(model.center.isOpen)
    }
}

// MARK: The PIN before Settings

/// Asked for before Settings opens, when the profile keeps places behind its PIN.
struct SettingsPinGate: View {
    let model: AppModel

    var body: some View {
        ZStack {
            if model.center.asksPin || model.center.asksParent, let p = model.active {
                let parent = model.center.asksParent
                Rectangle().fill(.black.opacity(0.5)).ignoresSafeArea().onTapGesture { model.cancelSettingsPin() }.transition(.opacity)
                PinPad(model: model, profile: p, title: parent ? tr("Grown-ups only") : tr("Enter your PIN"),
                       note: parent ? tr("Ask a grown-up to enter the parent PIN.") : tr("Parental controls are on. Enter your PIN to access settings."),
                       done: parent ? { model.leaveProfile(for: model.center.leavingFor) } : model.settingsPinProved, cancel: model.cancelSettingsPin)
                    .padding(36)
                    .glassEffect(.regular, in: .rect(cornerRadius: 24))
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
    }
}
