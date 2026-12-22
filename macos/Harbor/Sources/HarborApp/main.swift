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
                .modifier(Reopens(model: model))
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1440, height: 900)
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
                if main?.isVisible != true { openWindow(id: "main") }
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

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? { model?.dock.menu() }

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
