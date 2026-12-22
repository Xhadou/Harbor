import AppKit
import HarborUI
import HarborKit
import SwiftUI

/// Harbor, native: one window, the app's menus, and the account model behind every screen.
struct HarborApp: App {
    @State private var model = AppModel()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Harbor", id: "main") {
            RootView(model: model)
                .onAppear {
                    Timing.mark("window shown")
                    delegate.model = model
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1440, height: 900)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appSettings) {
                Button(tr("Settings") + "…") { model.toggleSettings() }
                    .keyboardShortcut(",", modifiers: .command)
                    .disabled(!model.canOpenSettings)
            }
            CommandGroup(after: .textEditing) {
                Button(tr("Search")) { model.openSearch() }
                    .keyboardShortcut("f", modifiers: .command)
                    .disabled(!model.canSearch)
            }
            CommandGroup(before: .sidebar) {
                ForEach(Array(model.places.prefix(9).enumerated()), id: \.element) { i, place in
                    Button(place.title) { model.closeSettings(); model.backToPlace(place) }
                        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                }
                .disabled(model.active == nil || model.playerCovers)
                Divider()
                Button(tr("Watch Together") + "…") { model.showParty() }
                    .keyboardShortcut("t", modifiers: [.command, .shift])
                    .disabled(!model.canWatchTogether)
                Divider()
            }
            CommandMenu(tr("Profile")) {
                Button(tr("Switch profile")) { model.switchProfile() }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                    .disabled(model.active == nil)
                Button(tr("Reload")) { model.refreshHome() }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(model.active == nil)
            }
        }
    }
}

/// Closing the window leaves Harbor in the Dock, whose icon brings it back; only Quit ends it.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?
    private let meter = FrameMeter()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Timing.mark("launched")
        meter.start(NSApp.windows.first)
        NotificationCenter.default.addObserver(self, selector: #selector(closed(_:)), name: NSWindow.willCloseNotification, object: nil)
    }

    @MainActor @objc private func closed(_ note: Notification) {
        if (note.object as? NSWindow)?.identifier?.rawValue == "main" { model?.windowClosed() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model else { return .terminateNow }
        Task {
            await model.settle()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

PackageCheck.runIfAsked()
TakeOver.ifFirst()
Timing.mark("main")
HarborApp.main()
