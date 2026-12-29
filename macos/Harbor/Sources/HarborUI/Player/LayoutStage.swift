import AppKit
import HarborKit
import SwiftUI

/// The layout editor out of Settings: the player's bars over a picture, with nothing playing
/// (player-layout-panel/editor-overlay.tsx).
struct LayoutStage: View {
    /// What it grew from, in the window.
    struct Opened: Equatable { let id = UUID(); var origin: CGRect? }

    let app: AppModel
    @State private var model: PlayerModel
    @State private var keys = KeyWatch()
    @FocusState private var focused: Bool

    init(app: AppModel) {
        self.app = app
        _model = State(initialValue: PlayerModel(posingFor: app))
    }

    var body: some View {
        ZStack {
            Color.black
            GeometryReader { g in
                RemoteImage(model.request.title.backdrop, width: g.size.width, height: g.size.height).frame(width: g.size.width, height: g.size.height).clipped()
            }
            .opacity(0.8)
            ControlsOverlay(model: model)
            PanelGhosts(model: model)
            LayoutEditor(model: model)
            PlayerToast(model: model)
        }
        .environment(\.blackMenus, model.extras.blackMenus)
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .focusable().focusEffectDisabled().focused($focused)
        .onAppear { [model] in
            model.editLayout()
            model.tools.endEditing = { [app] in withAnimation(Motion.close) { app.extras.layoutStage = nil } }
            focused = true
            keys.start { [weak model] e in
                guard let model, let window = NSApp.keyWindow, window === PlayerModel.window, e.type == .keyDown, !KeyWatch.typing || KeyStroke(e).key == "Escape" else { return false }
                return model.editKey(KeyStroke(e))
            }
        }
        .onDisappear { keys.stop() }
        .accessibilityAddTraits(.isModal)
    }
}

extension AppModel {
    func openLayoutStage(from origin: CGRect?) {
        guard playback == nil, extras.layoutStage == nil else { return }
        withAnimation(Motion.open) { extras.layoutStage = .init(origin: origin) }
    }
}

extension AppModel {
    func askToResetLayout() {
        center.ask { [self] close in
            ConfirmDialog(title: tr("Reset layout"), text: tr("Reset this profile to factory defaults? Your tweaks on it will be lost."), action: tr("Reset"), danger: true,
                          go: { self.playerLayout = .standard(self.layoutStyle) }, close: close)
        }
    }
}

extension PlayerModel {
    /// The arrows go from control to control; with Option they move the one that is picked.
    func editKey(_ k: KeyStroke) -> Bool {
        guard tools.editing, !k.ctrl, !k.meta else { return false }
        if k.key == "Escape" { _ = tools.closeTop(); return true }
        let by = ["ArrowLeft": -1, "ArrowRight": 1, "ArrowUp": -1, "ArrowDown": 1][k.key], along = k.key == "ArrowLeft" || k.key == "ArrowRight"
        if let by {
            withAnimation(Motion.quick) {
                if k.alt, let c = tools.editedControl {
                    if along { layout.shift(c, by: by, in: tools.scene) } else { layout.carry(c, by: by) }
                } else if along { tools.editedControl = layout.next(from: tools.editedControl, by: by, in: tools.scene) }
            }
            return along || k.alt
        }
        guard ["Delete", "Backspace"].contains(k.key), let c = tools.editedControl, c.canHide else { return false }
        withAnimation(Motion.quick) { layout.move(c, to: layout.slot(of: c) == nil ? PlayerLayout.standard(layout.style).slot(of: c) ?? .bottomRight : nil) }
        return true
    }
}

/// The bar of a channel, before there is one.
struct PosedLiveBar: View {
    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) {
                Circle().fill(Theme.danger).frame(width: 8, height: 8)
                Text(tr("Live")).font(.system(size: 12, weight: .bold)).textCase(.uppercase)
            }
            .fixedSize()
            Capsule().fill(.white.opacity(0.18)).frame(height: 5)
                .overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(.white).frame(width: g.size.width * 0.6) } }
        }
        .frame(height: 24)
    }
}
