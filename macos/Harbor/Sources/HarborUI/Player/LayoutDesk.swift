import AppKit
import HarborKit
import SwiftUI
import UniformTypeIdentifiers

// The player's layouts by name, and the pictures on its buttons: in Settings and in the editor over
// the film (player-layout-panel/).

extension AppModel {
    private var layoutsKey: String { LayoutProfiles.key(active?.syncId ?? "") }
    var layoutStyle: PlayerLayout.Style { setting("playerChromeTheme") == "stremio" ? .stremio : .standard }

    var playerLayouts: LayoutProfiles { _ = extras.layoutChanged; return LayoutProfiles(json: store.string(layoutsKey).flatMap { try? JSON(parsing: $0) }) }

    var playerLayout: PlayerLayout {
        get { playerLayouts.layout(layoutStyle) }
        set { _ = changeLayouts { l throws(LayoutProfiles.Fault) in try l.keep(newValue, first: tr("My layout")) } }
    }

    /// Does it, and says why not where it can't be kept.
    func changeLayouts(_ work: (inout LayoutProfiles) throws(LayoutProfiles.Fault) -> Void) -> String? {
        var l = playerLayouts
        do { try work(&l) } catch {
            let (key, words) = error.words
            return tr(key, words)
        }
        store.set(l.json.serialized, for: layoutsKey)
        extras.layoutChanged += 1
        return nil
    }
}

/// The menu of layouts, with what can be done to the one that is on. A name, or a yes, is asked for beside it.
struct LayoutPicker: View {
    let model: AppModel
    let say: (String) -> Void
    /// Drawn as the menus of Settings are.
    var inSettings = false
    /// What isn't saved yet: a new layout is made of it, and picking another asks first.
    var draft: PlayerLayout?
    /// Another layout is on now.
    var changed: () -> Void = {}
    @State private var asks: Ask?
    @State private var name = ""
    @State private var waiting: (() -> Void)?
    @FocusState private var typing: Bool

    private enum Ask { case new, rename, delete, reset, lose }

    var body: some View {
        let all = model.playerLayouts, style = model.layoutStyle, now = all.current(style)
        HStack(spacing: 8) {
            if let asks { question(asks, now) } else {
                PanelMenu {
                    Section(tr("Profiles")) {
                        ForEach(all.of(style)) { p in Toggle(p.name, isOn: Binding(get: { p.id == now?.id }, set: { _ in if p.id != now?.id { losing { put { $0.pick(p.id) } } } })) }
                        if all.of(style).isEmpty { PanelWords(tr("No saved profiles yet.")) }
                    }
                    Section {
                        Button(tr("Save as new profile..."), systemImage: "plus") { ask(.new, "") }
                        Button(tr("Rename current"), systemImage: "pencil") { ask(.rename, now?.name ?? "") }.disabled(now == nil)
                        Button(tr("Delete current"), systemImage: "trash", role: .destructive) { ask(.delete, "") }.disabled(now == nil)
                    }
                    Section {
                        Button(tr("Export as file"), systemImage: "square.and.arrow.up") { if let now { save(now) } }.disabled(now == nil)
                        Button(tr("Import from file..."), systemImage: "square.and.arrow.down") { losing(take) }
                        Button(tr("Reset to defaults"), systemImage: "arrow.counterclockwise") { ask(.reset, "") }
                    }
                } label: {
                    HStack(spacing: 7) {
                        Text(now?.name ?? tr("No profile")).lineLimit(1).frame(maxWidth: 200).fixedSize()
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).opacity(0.6)
                    }
                    .font(inSettings ? .system(size: 13, weight: .medium) : .system(size: 12, weight: .semibold))
                    .padding(.horizontal, inSettings ? 14 : 13).frame(height: inSettings ? 34 : 30)
                    .background(.white.opacity(inSettings ? 0.08 : 0.13), in: .rect(cornerRadius: inSettings ? 10 : 15)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).fixedSize()
                .accessibilityLabel(tr("Profiles")).accessibilityValue(now?.name ?? tr("No profile"))
            }
        }
        .foregroundStyle(.white)
        .animation(Motion.quick, value: asks)
    }

    @ViewBuilder private func question(_ a: Ask, _ now: LayoutProfiles.Profile?) -> some View {
        switch a {
        case .new, .rename:
            TextField(tr("Profile name"), text: $name).textFieldStyle(.plain).font(.system(size: 13)).padding(.horizontal, 12)
                .frame(width: 190, height: 30).background(Capsule().fill(.white.opacity(0.1)))
                .focused($typing).onSubmit { go(a, now) }.onExitCommand { asks = nil }
            Chip(title: a == .new ? tr("Save") : tr("Rename"), on: true) { go(a, now) }
        case .delete, .reset, .lose:
            Text(a == .lose ? tr("You have unsaved changes that will be lost when switching profiles. Continue?") : a == .delete ? tr("Delete \"{name}\"? This can't be undone.", ["name": now?.name ?? ""]) : tr("Reset this profile to factory defaults? Your tweaks on it will be lost."))
                .font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.8)).lineLimit(2).frame(maxWidth: 300, alignment: .trailing)
            Chip(title: a == .lose ? tr("Continue") : a == .delete ? tr("Delete") : tr("Reset"), on: true) { go(a, now) }
        }
        Chip(title: tr("Cancel")) { asks = nil }
    }

    private func losing(_ go: @escaping () -> Void) {
        if draft == nil { return go() }
        waiting = go
        asks = .lose
    }

    private func ask(_ a: Ask, _ start: String) {
        name = start
        asks = a
        Task { typing = true }
    }

    private func go(_ a: Ask, _ now: LayoutProfiles.Profile?) {
        asks = nil
        let name = name, style = model.layoutStyle
        switch a {
        case .new: put { l throws(LayoutProfiles.Fault) in try l.add(name, draft ?? l.layout(style), over: l.current(style)?.config) }
        case .rename: if let now { put { $0.rename(now.id, to: name) } }
        case .delete: if let now { put { $0.remove(now.id) } }
        case .lose: waiting?(); waiting = nil
        case .reset: put { l throws(LayoutProfiles.Fault) in try l.keep(.standard(style), first: "") }
        }
    }

    private func put(_ work: (inout LayoutProfiles) throws(LayoutProfiles.Fault) -> Void) {
        if let why = model.changeLayouts(work) { say(why) } else { withAnimation(Motion.quick) { changed() } }
    }

    private func save(_ p: LayoutProfiles.Profile) {
        guard let text = model.playerLayouts.export(p.id) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = LayoutProfiles.fileName(p)
        panel.allowedContentTypes = [.json]
        panel.begin { answer in
            guard answer == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated { do { try Data(text.utf8).write(to: url, options: .atomic) } catch { say(tr("Couldn't save")) } }
        }
    }

    private func take() {
        Task {
            guard let url = await PictureChoice.file([.json]) else { return }
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return say(tr("Could not read the file.")) }
            var style: PlayerLayout.Style?
            if let why = model.changeLayouts({ l throws(LayoutProfiles.Fault) in style = try l.take(text, unnamed: tr("Imported")) }) {
                return say(tr("Couldn't import that file. {error}", ["error": why]))
            }
            if let style, style != model.layoutStyle { model.change("playerChromeTheme", .string(style.rawValue)) }
            withAnimation(Motion.quick) { changed() }
        }
    }
}

// MARK: A button's own picture

/// The control's picture: the viewer's own where there is one, else Harbor's.
struct BarIcon: View {
    let model: PlayerModel
    let control: PlayerLayout.Control
    var state: String?
    let symbol: String
    let size: CGFloat
    var weight = Font.Weight.medium

    var body: some View {
        if let own = model.layout.icon(control, state) {
            DataPicture(address: own).frame(width: control == .play ? 34 : 24, height: control == .play ? 34 : 24)
        } else {
            Image(systemName: symbol).font(.system(size: size, weight: weight)).contentTransition(.symbolEffect(.replace))
        }
    }
}

/// What the picked control can be given: its place, its order, whether it shows, its picture.
struct ControlInspector: View {
    let model: PlayerModel
    let control: PlayerLayout.Control
    /// Only the bar below runs left to right in every language.
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        let slot = model.layout.slot(of: control), peers = slot.map { model.layout.shown($0, in: model.tools.scene) } ?? [], at = peers.firstIndex(of: control) ?? 0
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(tr(control.label)).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 8)
                if let slot {
                    IconChip(icon: "chevron.backward", label: tr("Move to previous slot")) { change { $0.carry(control, by: -1) } }
                    Text(tr((model.layout.place(of: control) ?? slot).label)).font(.system(size: 12, weight: .medium)).lineLimit(1).fixedSize()
                    IconChip(icon: "chevron.forward", label: tr("Move to next slot")) { change { $0.carry(control, by: 1) } }
                    Rectangle().fill(.white.opacity(0.12)).frame(width: 1, height: 20)
                    HStack(spacing: 8) {
                        IconChip(icon: "arrow.backward", label: tr("Move up")) { change { $0.shift(control, by: -1, in: model.tools.scene) } }.disabled(at == 0).opacity(at == 0 ? 0.35 : 1)
                        Text("\(at + 1) / \(peers.count)").font(.system(size: 12, weight: .medium).monospacedDigit()).fixedSize()
                        IconChip(icon: "arrow.forward", label: tr("Move down")) { change { $0.shift(control, by: 1, in: model.tools.scene) } }.disabled(at + 1 >= peers.count).opacity(at + 1 >= peers.count ? 0.35 : 1)
                    }
                    .environment(\.layoutDirection, slot == .topLeft || slot == .topRight ? direction : .leftToRight)
                    Rectangle().fill(.white.opacity(0.12)).frame(width: 1, height: 20)
                }
                if control.canHide {
                    IconChip(icon: slot == nil ? "eye" : "eye.slash", label: slot == nil ? tr("Show this control") : tr("Hide this control")) {
                        change { $0.move(control, to: slot == nil ? PlayerLayout.standard(model.layout.style).slot(of: control) ?? .bottomRight : nil) }
                    }
                }
                if model.layout.isChanged(control) { IconChip(icon: "arrow.counterclockwise", label: tr("Reset to default")) { change { $0.reset(control) } } }
                IconChip(icon: "xmark", label: tr("Deselect")) { withAnimation(Motion.quick) { model.tools.editedControl = nil } }
            }
            if let slot, peers.count >= slot.room {
                Text(tr("Slot is getting crowded ({count}/{limit}). May overflow on narrow screens.", ["count": peers.count, "limit": slot.room]))
                    .font(Typeface.small).foregroundStyle(.white.opacity(0.75)).fixedSize(horizontal: false, vertical: true).transition(.opacity)
            }
            if !control.poses.isEmpty {
                let now = model.tools.poses[control]
                FlowRow(spacing: 6) {
                    Text(tr("Preview state")).font(Typeface.small.weight(.semibold)).foregroundStyle(.white.opacity(0.55)).frame(height: 27)
                    ForEach(control.poses, id: \.self) { s in
                        Chip(title: tr(Self.words[s] ?? s), on: now == s) { withAnimation(Motion.quick) { model.tools.poses[control] = now == s ? nil : s } }
                    }
                }
            }
            if PlayerLayout.sized.contains(control) {
                HStack(spacing: 6) {
                    Text(tr("Size")).font(Typeface.small.weight(.semibold)).foregroundStyle(.white.opacity(0.55))
                    let size = model.layout.sizes[control] ?? .auto
                    Chip(title: tr("Auto"), on: size == .auto) { change { $0.setSize(control, .auto) } }
                    Chip(title: tr("Condensed"), on: size == .condensed) { change { $0.setSize(control, .condensed) } }
                    Chip(title: tr("Full"), on: size == .full) { change { $0.setSize(control, .full) } }
                }
            }
            if PlayerLayout.Control.drawable.contains(control) { icons }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.07)))
    }

    private var icons: some View {
        let states = control.states
        return FlowRow(spacing: 8) {
            Text(tr("Icon")).font(Typeface.small.weight(.semibold)).foregroundStyle(.white.opacity(0.55)).frame(height: 34)
            ForEach(states.isEmpty ? [""] : states, id: \.self) { s in
                let state = s.isEmpty ? nil : s, own = model.layout.icons[state.map { "\(control.rawValue):\($0)" } ?? control.rawValue]
                HStack(spacing: 6) {
                    Button { bring(state) } label: {
                        HStack(spacing: 8) {
                            if let own { DataPicture(address: own).frame(width: 20, height: 20) } else { Image(systemName: "square.and.arrow.up").font(.system(size: 12, weight: .semibold)).frame(width: 20, height: 20) }
                            Text(state.map { tr(Self.words[$0] ?? $0) } ?? tr("Upload icon")).font(.system(size: 12, weight: .medium)).fixedSize()
                        }
                        .padding(.horizontal, 10).frame(height: 34).background(Capsule().fill(.white.opacity(0.13))).contentShape(Capsule())
                    }
                    .buttonStyle(.plain).help(tr("Upload icon"))
                    if own != nil { IconChip(icon: "arrow.counterclockwise", label: tr("Reset icon")) { change { $0.setIcon(control, state, nil) } } }
                    if own != nil, states.count > 1 {
                        IconChip(icon: "square.stack", label: tr("Use this icon for all states")) { change { l in for s in states { l.setIcon(control, s, own) } } }
                    }
                }
            }
            if let solid = SolidIcons.of(control) {
                Chip(title: tr("Solid")) { change { l in for (state, address) in solid { l.setIcon(control, state, address) } } }.frame(height: 34)
            }
        }
    }

    private func change(_ work: (inout PlayerLayout) -> Void) {
        var l = model.layout
        work(&l)
        withAnimation(Motion.quick) { model.layout = l }
    }

    private func bring(_ state: String?) {
        Task {
            guard let url = await PictureChoice.file([.png, .svg, .webP, .jpeg]) else { return }
            do throws(PictureChoice.Refused) {
                let address = try await PictureChoice.icon(url)
                change { $0.setIcon(control, state, address) }
            } catch { model.tools.tell(error.words, for: 4) }
        }
    }

    private static let words = [
        "playing": trKey("Playing"), "paused": trKey("Paused"), "fullscreen": trKey("Fullscreen"), "windowed": trKey("Windowed"), "active": trKey("Active"), "inactive": trKey("Inactive"),
        "connected": trKey("Connected"), "idle": trKey("Idle"), "downloading": trKey("Downloading"), "complete": trKey("Complete"), "error": trKey("Error"), "sound": trKey("Sound on"), "muted": trKey("Muted"),
    ]
}

/// The filled set the released app offers (player-icon-presets.ts).
enum SolidIcons {
    static func of(_ c: PlayerLayout.Control) -> [(state: String?, address: String)]? {
        switch c {
        case .play:
            [("playing", svg(#"<rect x="6.5" y="4.5" width="4" height="15" rx="1.3"/><rect x="13.5" y="4.5" width="4" height="15" rx="1.3"/>"#)), ("paused", svg(#"<path d="M8 5v14l11-7z"/>"#))]
        case .seekBack: [(nil, svg(#"<path d="M11 6 3 12l8 6zm9 0-8 6 8 6z"/>"#))]
        case .seekForward: [(nil, svg(#"<path d="M4 6l8 6-8 6zm9 0 8 6-8 6z"/>"#))]
        case .previous: [(nil, svg(#"<rect x="6" y="5.5" width="2.6" height="13" rx="1"/><path d="M19 6l-9 6 9 6z"/>"#))]
        case .next: [(nil, svg(#"<rect x="15.4" y="5.5" width="2.6" height="13" rx="1"/><path d="M5 6l9 6-9 6z"/>"#))]
        default: nil
        }
    }

    private static func svg(_ inner: String) -> String {
        DataImage.address(Data(##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="#ffffff">\##(inner)</svg>"##.utf8), type: "image/svg+xml")
    }
}

/// The bar's style and its layouts, in Settings.
struct LayoutPart: View {
    let model: AppModel
    @State private var place: CGRect?

    private func open() { model.openLayoutStage(from: place) }

    var body: some View {
        SettingLines {
            SettingLine(id: "layout.edit", title: tr("Edit player layout"), desc: tr("A live preview of your player. Open the editor to move, hide, or reorder any control."), press: open) {
                Button(tr("Edit layout"), action: open).buttonStyle(.setting)
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .pages) } action: { place = $0 }
            SettingLine(id: "layout.profiles", title: tr("Profiles"), desc: tr("Each style keeps its own arrangement, icons and profiles, so switching back and forth never loses work.")) {
                LayoutPicker(model: model, say: { model.center.say($0, bad: true) }, inSettings: true)
            }
        }
    }
}
