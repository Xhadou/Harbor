import AppKit
import ObjectiveC

/// The menu shown when the Dock icon is right-clicked (or held).
///
/// AppKit asks the app delegate's `applicationDockMenu(_:)` each time. Tao owns that
/// delegate and doesn't implement it, so the method is added to the delegate's class at
/// runtime. The web app pushes what the menu lists (`DockPayload`); a chosen item comes
/// back as a `dock` event, and Rust brings the window forward before passing it on.
@MainActor
final class DockMenu: NSObject {
    static weak var current: DockMenu?

    private let emit: (String, any Encodable) -> Void
    private var payload = DockPayload(recentTitle: "", recent: [], search: nil, settings: nil)

    init(emit: @escaping (String, any Encodable) -> Void) {
        self.emit = emit
        super.init()
        Self.current = self
        Self.installDelegateMethod()
    }

    func apply(_ payload: DockPayload) {
        self.payload = payload
    }

    private static var installed = false

    private static func installDelegateMethod() {
        guard !installed, let delegate = NSApp.delegate else { return }
        installed = true
        let selector = #selector(NSApplicationDelegate.applicationDockMenu(_:))
        let cls: AnyClass = type(of: delegate)
        // AppKit asks on the main thread.
        let block: @MainActor @convention(block) (AnyObject, NSApplication) -> NSMenu? = {
            _, _ in DockMenu.current?.menu()
        }
        guard class_addMethod(cls, selector, imp_implementationWithBlock(block), "@@:@") else {
            NSLog("[HarborNative] the app delegate already has a Dock menu; leaving it")
            return
        }
        // NSApplication remembers which optional methods its delegate answers when the
        // delegate is set, so set it again for the new one to be asked.
        NSApp.delegate = nil
        NSApp.delegate = delegate
    }

    private func menu() -> NSMenu {
        let menu = NSMenu()
        if !payload.recent.isEmpty {
            let heading = NSMenuItem(title: payload.recentTitle, action: nil, keyEquivalent: "")
            heading.isEnabled = false
            menu.addItem(heading)
            for entry in payload.recent {
                let title = entry.subtitle.map { "\(entry.title) · \($0)" } ?? entry.title
                menu.addItem(item(title, action: "resume", id: entry.id))
            }
        }
        let tail = [("search", payload.search), ("settings", payload.settings)]
            .compactMap { action, label in label.map { self.item($0, action: action, id: nil) } }
        if !tail.isEmpty, !menu.items.isEmpty { menu.addItem(.separator()) }
        tail.forEach(menu.addItem)
        return menu
    }

    private func item(_ title: String, action: String, id: String?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(choose(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = DockActionPayload(action: action, id: id)
        return item
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? DockActionPayload else { return }
        emit("dock", action)
    }
}
