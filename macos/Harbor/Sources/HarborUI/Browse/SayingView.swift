import HarborKit
import SwiftUI

struct SayingView: View {
    let saying: Saying
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Label(saying.text, systemImage: saying.symbol)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .fixedSize(horizontal: false, vertical: true)
            .glassEffect(.regular, in: .capsule)
            .shadow(color: .black.opacity(0.35), radius: 16, y: 8)
            .padding(.horizontal, Theme.pageInset)
            .padding(.bottom, 28)
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 24)))
    }
}
