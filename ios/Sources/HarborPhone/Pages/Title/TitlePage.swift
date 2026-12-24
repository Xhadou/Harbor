import HarborKit
import SwiftUI

struct TitlePage: View {
    let title: TitleRef
    @Environment(AppModel.self) private var app
    var body: some View {
        ScrollView {
            Banner(url: title.backdrop, height: 560) {
                VStack(spacing: 14) { TitleMark(title); HeroFacts(title: title); MainButton(app.playWord(title), symbol: "play.fill") { app.playTitle(title) } }.padding(.horizontal, Theme.inset)
            }
        }
        .ignoresSafeArea(edges: .top).background(Theme.canvas)
    }
}
