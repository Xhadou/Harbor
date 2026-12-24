import AppKit
import HarborKit
import SwiftUI

extension PlayerModel {
    /// Nothing else is up that a right click would be about.
    var hasMenu: Bool { !tools.locked && !tools.drawing && !tools.editing && tools.about.isEmpty && !tools.askLeave && !end.on && !pip.on && prompt == nil && live?.covers != true && failure == nil }
}

/// A right click on the film (context-menu.tsx, player-actions.tsx): the title's own actions, then
/// what can be done with the picture, the file and its links.
struct PictureClickMenu: View {
    let app: AppModel
    let model: PlayerModel

    var body: some View {
        let title = model.request.title, episode = model.request.episode
        if let party = model.party, party.canGoToHost {
            Button(tr("Go to host"), systemImage: "location") { party.goToHost() }
            PanelRule()
        }
        if !model.kid, !model.request.isLive, !model.request.fromPlaylist, !LocalFile.isOwnId(title.id), let session = app.browse {
            QueueMenuItems(model: app, title: title, video: episode)
            SaveMenuItem(model: app, session: session, title: title)
            CollectionsMenu(model: app, session: session, title: title)
            Button(tr("Share as link"), systemImage: "square.and.arrow.up") { app.copyLink(title) }
            PanelRule()
        }
        Button(PlayerModel.isFullScreen ? tr("Exit full screen") : tr("Full screen"), systemImage: PlayerModel.isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") { model.perform(.fullScreen) }
        if model.canDownload {
            Button(model.download == nil ? tr("Download Video") : model.downloadLabel, systemImage: "arrow.down.to.line") { model.downloadPressed() }
        }
        if !model.kid {
            if let save = model.saving(model.state.subtitleTracks.first(where: \.selected)) {
                Button(tr("Download Subtitle"), systemImage: "captions.bubble", action: save)
            }
            if !model.request.isLive {
                Button(tr("Live sync"), systemImage: "text.line.first.and.arrowtriangle.forward") { model.tools.closePanel(); model.sync.byLines.open() }
                    .disabled(!model.sync.hasSubtitle)
                    .help(model.sync.hasSubtitle ? "" : tr("Select a subtitle track first."))
            }
            links
        }
    }

    @ViewBuilder private var links: some View {
        let link = model.streamLink.flatMap { ["http", "https"].contains($0.scheme?.lowercased()) ? $0 : nil }
        if link != nil || model.magnet != nil { PanelRule() }
        if let link {
            Button(tr("Copy stream link"), systemImage: "link") { copy(link.absoluteString) }
            Button(tr("Open in browser"), systemImage: "safari") { NSWorkspace.shared.open(link) }
        }
        if let magnet = model.magnet { Button(tr("Copy magnet link"), systemImage: "link.badge.plus") { copy(magnet) } }
    }

    private func copy(_ text: String) {
        Clipboard.copy(text)
        model.tools.tell(tr("Copied to clipboard"), for: 2)
    }
}
