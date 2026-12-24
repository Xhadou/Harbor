import AppKit
import HarborEngine
import HarborKit
import Observation
import SwiftUI

// MARK: Opening one

/// Copy the link, open it in a browser: the player's More.
struct LinkRows: View {
    let model: PlayerModel

    var body: some View {
        if let link = model.streamLink {
            PanelRow(icon: "link", title: tr("Copy stream link"), ticks: false) { copy(link.absoluteString) }
        }
        if let magnet = model.magnet {
            PanelRow(icon: "link.badge.plus", title: tr("Copy magnet link"), ticks: false) { copy(magnet) }
        }
        if let link = model.streamLink {
            PanelRow(icon: "safari", title: tr("Open stream in browser"), ticks: false) { model.tools.closePanel(); NSWorkspace.shared.open(link) }
        }
    }

    private func copy(_ text: String) {
        Clipboard.copy(text)
        model.tools.closePanel()
        model.tools.tell(tr("Copied to clipboard"), for: 2)
    }
}
