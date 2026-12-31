import AppKit
import HarborUI
import HarborKit
import SwiftUI

/// Loaf, native: one window, the app's menus, and the account model behind every screen.
struct HarborApp: App {
    @State private var model = AppModel()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Loaf", id: "main") {
            RootView(model: model)
                .onAppear {
                    Timing.mark("window shown")
                    delegate.model = model
                    model.menuBar.start()
                }
                .modifier(Reopens(model: model))
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified)
        .defaultWindowPlacement { _, context in
            WindowPlacement(size: WindowRules.firstSize(in: context.defaultDisplay.visibleRect.size))
        }
        .commands { Menus(model: model) }
    }
}

/// Lets the menus open the window again after it was closed.
private struct Reopens: ViewModifier {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.onAppear {
            model.showWindow = {
                NSApp.activate()
                let main = NSApp.windows.first { $0.identifier?.rawValue == "main" }
                if main?.isMiniaturized == true { main?.deminiaturize(nil) }
                // Put away with a film in it, it is there still.
                if let main, model.playback != nil { main.makeKeyAndOrderFront(nil) } else if main?.isVisible != true { openWindow(id: "main") }
            }
        }
    }
}

/// Closing the window leaves Loaf in the Dock, whose icon brings it back; only Quit ends it.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel? {
        didSet {
            let kept = handed
            handed = []
            for u in kept { model?.open(link: u) }
        }
    }
    /// Links and files that started Loaf, until its window is up.
    private var handed: [URL] = []
    private let meter = FrameMeter()
    private let keeper = WindowKeeper()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Timing.mark("launched")
        meter.start(NSApp.windows.first)
        NotificationCenter.default.addObserver(self, selector: #selector(closed(_:)), name: NSWindow.willCloseNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(cameUp(_:)), name: NSWindow.didBecomeMainNotification, object: nil)
        // Opened behind another app, it is seen before it is ever the main one.
        NotificationCenter.default.addObserver(self, selector: #selector(cameUp(_:)), name: NSWindow.didChangeOcclusionStateNotification, object: nil)
    }

    @MainActor @objc private func cameUp(_ note: Notification) {
        if let w = note.object as? NSWindow, w.identifier?.rawValue == "main" { keeper.keep(w, model) }
    }

    /// Taken here and not in the window: SwiftUI puts a window away whose delegate isn't its own (`WindowKeeper`) when it brings it a link.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let model else { return handed += urls }
        for u in urls { model.open(link: u) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows visible: Bool) -> Bool {
        guard !visible, let model, model.playback != nil else { return true }
        model.showWindow()
        return false
    }

    @MainActor @objc private func closed(_ note: Notification) {
        if (note.object as? NSWindow)?.identifier?.rawValue == "main" { model?.windowClosed() }
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? { model?.dock.menu() }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model else { return .terminateNow }
        Task {
            await model.settle()
            NewName.take()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

PackageCheck.runIfAsked()
AppPaths.dropOldAnswers()
TakeOver.run()
Handover.settle()
TroubleDesk.begin()
ScrollBars.float()
Timing.mark("main")
HarborApp.main()
