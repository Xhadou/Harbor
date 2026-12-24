import HarborKit
import SwiftUI

struct PlayerPage: View {
    let request: PlaybackRequest
    @Environment(AppModel.self) private var app
    var body: some View { VStack { SoonPage(name: request.title.name); Button(tr("Close")) { app.closePlayer() } } }
}
