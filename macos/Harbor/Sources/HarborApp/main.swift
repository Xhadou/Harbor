import AppKit
import HarborUI
import SwiftUI

/// Harbor, native: one window, the app's menus, and the account model behind every screen.
struct HarborApp: App {
    @State private var model = AppModel()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Harbor", id: "main") {
            RootView(model: model)
                .onAppear { Timing.mark("window shown") }
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1440, height: 900)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu(String(localized: "Profile")) {
                Button(String(localized: "Switch profile")) { model.switchProfile() }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                    .disabled(model.active == nil)
                Button(String(localized: "Reload")) { model.refreshHome() }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(model.active == nil)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Timing.mark("launched")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

Timing.mark("main")
HarborApp.main()
