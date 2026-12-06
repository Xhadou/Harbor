import AppKit

/// The Dock icon's menu while Harbor is quit. A system process loads this from
/// Contents/PlugIns, so it shares nothing with the app but two files in its data
/// folder: the menu Harbor saved, and the choice left for the next launch
/// (src-tauri/src/mac_native/dock_file.rs). While Harbor runs, DockMenu.swift's
/// menu is used instead.
@objc(HarborDockTilePlugin)
final class DockTilePlugin: NSObject, NSDockTilePlugIn {
    private struct Saved: Decodable {
        struct Entry: Decodable {
            var id: String
            var title: String
            var subtitle: String?
        }
        var profileId: String
        var recentTitle: String
        var recent: [Entry]
        var search: String
        var settings: String
    }

    private struct Choice: Codable {
        var action: String
        var id: String?
        var profileId: String?
        /// Milliseconds since 1970.
        var at: UInt64 = 0
    }

    /// The app this plug-in sits in: Contents/PlugIns/<this>.
    private var appURL: URL {
        Bundle(for: DockTilePlugin.self).bundleURL
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private var dataFolder: URL? {
        guard let id = Bundle(url: appURL)?.bundleIdentifier else { return nil }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.appendingPathComponent(id)
    }

    /// The Dock's service sends the clicked item back a moment after dockMenu() returns,
    /// and does not keep the menu alive: an unretained menu crashed it in
    /// -[NSApplication _sendDockMenuCommand:withTag:...], so clicks did nothing.
    private var shown: NSMenu?
    private var tile: NSDockTile?

    func setDockTile(_ dockTile: NSDockTile?) { tile = dockTile }

    func dockMenu() -> NSMenu? {
        guard let file = dataFolder?.appendingPathComponent("dock-menu.json"),
              let data = try? Data(contentsOf: file),
              let saved = try? JSONDecoder().decode(Saved.self, from: data)
        else { return nil }
        let menu = NSMenu()
        if !saved.recent.isEmpty {
            let heading = NSMenuItem(title: saved.recentTitle, action: nil, keyEquivalent: "")
            heading.isEnabled = false
            menu.addItem(heading)
            for entry in saved.recent {
                let title = entry.subtitle.map { "\(entry.title) · \($0)" } ?? entry.title
                menu.addItem(item(title, Choice(action: "resume", id: entry.id, profileId: saved.profileId)))
            }
            menu.addItem(.separator())
        }
        menu.addItem(item(saved.search, Choice(action: "search")))
        menu.addItem(item(saved.settings, Choice(action: "settings")))
        shown = menu
        return menu
    }

    private func item(_ title: String, _ choice: Choice) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(choose(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = try? JSONEncoder().encode(choice)
        return item
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard let data = sender.representedObject as? Data,
              var choice = try? JSONDecoder().decode(Choice.self, from: data),
              let folder = dataFolder
        else { return }
        choice.at = UInt64(Date().timeIntervalSince1970 * 1000)
        do {
            try JSONEncoder().encode(choice)
                .write(to: folder.appendingPathComponent("dock-choice.json"), options: .atomic)
        } catch {
            NSLog("[HarborDockTile] could not save the choice: %@", error.localizedDescription)
        }
        NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
    }
}
