import AppKit
import HarborKit
import SwiftUI

extension View {
    /// What the right button offers on something that opens a page on the web (content-actions.tsx).
    @ViewBuilder func linkMenu(_ model: AppModel, _ url: URL?) -> some View {
        if let url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            panelMenu {
                Button(tr("Open link"), systemImage: "arrow.up.forward.square") { NSWorkspace.shared.open(url) }
                Button(tr("Copy link"), systemImage: "link") { model.copy(link: url.absoluteString) }
            }
        } else { self }
    }
}
