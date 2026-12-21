import SwiftUI

struct CastPanel: View { let model: PlayerModel; var body: some View { EmptyView() } }
struct PartyPanel: View { let model: PlayerModel; var body: some View { EmptyView() } }
struct DownloadControl: View { let model: PlayerModel; var body: some View { EmptyView() } }
struct DownloadRow: View { let model: PlayerModel; var body: some View { EmptyView() } }
extension PlayerModel {
    var canDownload: Bool { false }
    var canCast: Bool { false }
    var casting: Bool { false }
    func togglePictureInPicture() {}
}
