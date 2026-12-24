import HarborKit
import PhonePlayer
import SwiftUI

public struct PhoneRoot: View {
    @State private var model = PhoneModel()
    public init() {}

    public var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            switch model.phase {
            case .signIn: SignInPage(model: model).transition(.opacity.combined(with: .scale(0.97)))
            case .who: WhoPage(model: model).transition(.opacity.combined(with: .scale(0.97)))
            case .home: HomePage(model: model).transition(.opacity.combined(with: .scale(1.03)))
            }
        }
        .id(model.language)
        .foregroundStyle(Theme.ink).tint(Theme.ink).preferredColorScheme(.dark)
        .environment(\.layoutDirection, Words.languages.first { $0.code == model.language }?.isRightToLeft == true ? .rightToLeft : .leftToRight)
        .onChange(of: model.playing == nil) { _, over in if over { Task { await model.refreshContinue() } } }
        .fullScreenCover(item: $model.playing) { PlayerPage(model: model, play: $0) }
    }
}
