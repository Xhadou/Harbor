import AppKit
import HarborKit
import SwiftUI

/// The keys that work on every page: Focus search and Open settings as picked in Settings, the ones that go from
/// section to section, and F11.
struct AppKeys: ViewModifier {
    let model: AppModel
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard monitor == nil else { return }
                FullScreen.shared.watch(model)
                PageScroll.shared.watch(model)
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    MainActor.assumeIsolated { taken(event) } ? nil : event
                }
            }
            .onDisappear { monitor.map(NSEvent.removeMonitor); monitor = nil }
    }

    /// Never while something is typed, over a question, or while a shortcut is being picked.
    private func taken(_ e: NSEvent) -> Bool {
        guard !KeyCapture.busy, let window = e.window, window.attachedSheet == nil, !(window.firstResponder is NSText) else { return false }
        // F11, over a film too.
        if e.keyCode == 103, e.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]), window === PlayerModel.window {
            if !e.isARepeat { FullScreen.shared.toggle() }
            return true
        }
        guard !PanelDesk.hasKeys, model.phase == .main, model.playback == nil || model.docked else { return false }
        if FreeKeys.taken(e, model) { return true }
        guard !e.isARepeat else { return false }
        if section(e) { return true }
        let picked = Hotkeys.picked(model.settings), key = e.webKey
        guard let hit = Hotkeys.app.first(where: { Hotkeys.binding($0, picked) == key }) else { return false }
        switch hit.id {
        case "globalSearchFocus" where model.center.isOpen && model.center.dialog == nil: model.center.searchAsked += 1
        case "globalSearchFocus" where model.canSearch: model.openSearch()
        case "globalSettingsOpen" where model.canOpenSettings: model.openSettings()
        default: return false
        }
        return true
    }

    private func section(_ e: NSEvent) -> Bool {
        guard model.flag("tabHotkeys"), model.active != nil, !model.covered, model.desk.dialog == nil, model.center.dialog == nil else { return false }
        let m = e.modifierFlags
        // The digit on the key, whatever Control or the keyboard's language make of it.
        let digits: [UInt16: String] = [18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9"]
        let key = e.keyCode == 48 ? "Tab" : digits[e.keyCode] ?? ""
        switch SectionKeys.step(key, control: m.contains(.control), shift: m.contains(.shift), others: !m.isDisjoint(with: [.command, .option])) {
        case .by(let n): model.cyclePlace(n)
        case .to(let i):
            let all = model.places
            guard all.indices.contains(i) else { return false }
            model.goTo(all[i])
        case nil: return false
        }
        return true
    }
}
