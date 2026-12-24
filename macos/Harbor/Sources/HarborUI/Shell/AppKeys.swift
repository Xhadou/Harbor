import AppKit
import HarborKit
import SwiftUI

/// The shortcuts that work on every page (Focus search, Open settings), as picked in Settings.
struct AppKeys: ViewModifier {
    let model: AppModel
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard monitor == nil else { return }
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    MainActor.assumeIsolated { taken(event) } ? nil : event
                }
            }
            .onDisappear { monitor.map(NSEvent.removeMonitor); monitor = nil }
    }

    /// Never while something is typed, over a question, or while a shortcut is being picked.
    private func taken(_ e: NSEvent) -> Bool {
        guard !PanelDesk.hasKeys, !e.isARepeat, model.phase == .main, model.playback == nil || model.docked, !KeyCapture.busy, let window = e.window, window.attachedSheet == nil, !(window.firstResponder is NSText) else { return false }
        let picked = Hotkeys.picked(model.settings), key = e.webKey
        guard let hit = Hotkeys.app.first(where: { Hotkeys.binding($0, picked) == key }) else { return false }
        switch hit.id {
        case "globalSearchFocus" where model.canSearch: model.openSearch()
        case "globalSettingsOpen" where model.canOpenSettings: model.openSettings()
        default: return false
        }
        return true
    }
}
