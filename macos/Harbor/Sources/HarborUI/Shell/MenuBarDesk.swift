import AppKit
import HarborKit

/// Harbor's icon among the menu bar's own (tray.rs): a click brings the window, the other button has a menu.
@MainActor
public final class MenuBarDesk: NSObject {
    private unowned let app: AppModel
    private var item: NSStatusItem?

    init(app: AppModel) { self.app = app }

    public func start() {
        guard item == nil else { return }
        let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        // The app's own, whatever icon the Dock was given.
        let icon = (Bundle.main.url(forResource: "AppIcon", withExtension: "icns").flatMap(NSImage.init(contentsOf:)) ?? NSApp.applicationIconImage).flatMap { $0.copy() as? NSImage }
        icon?.size = NSSize(width: 18, height: 18)
        i.button?.image = icon
        i.button?.setAccessibilityLabel("Harbor")
        i.button?.target = self
        i.button?.action = #selector(pressed)
        i.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item = i
    }

    @objc private func pressed() {
        guard let e = NSApp.currentEvent, e.type == .rightMouseUp || e.modifierFlags.contains(.control) else { return app.showWindow() }
        // Given for this one time only: a menu that stays would open on every click.
        item?.menu = menu()
        item?.button?.performClick(nil)
        item?.menu = nil
    }

    public func menu() -> NSMenu {
        let m = NSMenu()
        m.autoenablesItems = false
        line(m, tr("Show Harbor"), #selector(show))
        m.addItem(.separator())
        for (field, name) in [("trayAlwaysOnTop", trKey("Always on top")), ("pauseMinimized", trKey("Pause when minimized")), ("pauseUnfocused", trKey("Pause when unfocused"))] {
            let i = line(m, tr(name), #selector(turn(_:)))
            i.representedObject = field
            i.state = app.flag(field) ? .on : .off
            // They belong to the profile that is in.
            i.isEnabled = app.active?.kid == false && app.phase == .main
        }
        m.addItem(.separator())
        line(m, tr("Quit Harbor"), #selector(quit))
        return m
    }

    @discardableResult
    private func line(_ m: NSMenu, _ title: String, _ act: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: act, keyEquivalent: "")
        i.target = self
        m.addItem(i)
        return i
    }

    @objc private func show() { app.showWindow() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func turn(_ i: NSMenuItem) {
        guard let field = i.representedObject as? String else { return }
        app.change(field, .bool(!app.flag(field)))
    }
}
