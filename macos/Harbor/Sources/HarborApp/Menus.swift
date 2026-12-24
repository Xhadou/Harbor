import AppKit
import HarborKit
import HarborUI
import SwiftUI

/// The menu bar (src-tauri/src/mac_native/menu.rs). Commands that would go elsewhere wait while a
/// film covers the window, and one chosen while the window is closed brings it back.
struct Menus: Commands {
    let model: AppModel

    var body: some Commands {
        let inside = model.active != nil && model.phase == .main && !model.covered
        CommandGroup(replacing: .newItem) {}
        CommandGroup(replacing: .appSettings) {
            item(tr("Settings") + "…", ",") { model.toggleSettings() }.disabled(!model.canOpenSettings)
        }
        CommandGroup(after: .textEditing) {
            item(tr("Search"), "f") { model.openSearch() }.disabled(!model.canSearch)
        }
        CommandGroup(replacing: .sidebar) {
            item(tr("Toggle sidebar"), "s", [.command, .control]) { model.toggleSidebar() }
                .disabled(!inside)
            item(tr("Reload"), "r") { model.reload() }.disabled(!inside)
            item(tr("Increase interface scale"), "+") { model.scaleInterface(1) }
            item(tr("Decrease interface scale"), "-") { model.scaleInterface(-1) }
            item(tr("Reset interface scale"), "0") { model.scaleInterface(nil) }
            item(tr("Watch Together") + "…", "t", [.command, .shift]) { model.showParty() }.disabled(!model.canWatchTogether)
            Divider()
        }
        CommandMenu(tr("Go")) {
            item(tr("common.back"), "[") { model.goBack() }.disabled(!inside || !model.canGoBack)
            item(tr("Forward"), "]") { model.goForward() }.disabled(!model.canGoForward)
            Divider()
            ForEach(Array(model.menuPlaces.enumerated()), id: \.element) { i, place in
                item(place.title, KeyEquivalent(Character("\(i + 1)"))) { model.goTo(place) }
            }
            .disabled(!inside)
            Divider()
            Button(tr("Open your queue")) { model.showWindow(); model.openQueue() }.disabled(!inside || !model.hasQueue)
            Divider()
            item(tr("Next section"), "]", [.command, .shift]) { model.cyclePlace(1) }.disabled(!inside)
            item(tr("Previous section"), "[", [.command, .shift]) { model.cyclePlace(-1) }.disabled(!inside)
        }
        CommandGroup(replacing: .help) {}
        CommandMenu(tr("Profile")) {
            item(tr("Switch profile"), "p", [.command, .shift]) { model.switchProfile() }.disabled(model.active == nil || model.phase != .main)
        }
    }

    private func item(_ title: String, _ key: KeyEquivalent, _ with: EventModifiers = .command, _ act: @escaping () -> Void) -> some View {
        Button(title) { model.showWindow(); act() }.keyboardShortcut(key, modifiers: with)
    }
}
