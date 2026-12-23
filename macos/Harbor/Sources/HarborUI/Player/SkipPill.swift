import HarborKit
import SwiftUI

/// "Skip Intro" and the X that puts it away, with a line that fills while its time runs out (skip-pill.tsx).
struct SkipPill: View {
    let model: PlayerModel
    let segment: SkipSegment
    @State private var filled = 0.0

    var body: some View {
        HStack(spacing: 0) {
            Button { model.skipNow() } label: {
                Label(label, systemImage: "forward.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.leading, 20).padding(.trailing, 10).frame(height: 42)
                    .contentShape(.rect)
            }
            Button { model.dismissSkip() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.6))
                    .padding(.leading, 8).padding(.trailing, 16).frame(height: 42)
                    .contentShape(.rect)
            }
            .help(tr("Hide this Skip button")).accessibilityLabel(tr("Hide this Skip button"))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) {
            if model.skipClock != nil {
                // Another segment's line begins anew.
                Capsule().fill(.white.opacity(0.2))
                    .overlay { Capsule().fill(.white).scaleEffect(x: filled, anchor: .leading) }
                    .frame(height: 2.5).clipShape(.capsule)
                    .padding(.horizontal, 18).padding(.bottom, 3)
                    .environment(\.layoutDirection, .leftToRight)
                    .id(segment.key)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .glassEffect(.regular.interactive(), in: .capsule)
        .onHover { on in
            model.holdSkip(on)
            run()
        }
        .onAppear(perform: run)
        .onChange(of: segment.key) { run() }
        // Gone from under the pointer, it is held no more.
        .onDisappear { model.holdSkip(false) }
    }

    /// One animation over all the time that is left, and none while it is held.
    private func run() {
        guard let clock = model.skipClock else { return }
        let now = Date()
        withTransaction(Transaction(animation: nil)) { filled = clock.filled(now) }
        guard !clock.held else { return }
        withAnimation(.linear(duration: clock.left(now))) { filled = 1 }
    }

    private var label: String {
        switch segment.kind {
        case .intro: tr("Skip Intro")
        case .recap: tr("Skip Recap")
        case .outro: tr("Skip Credits")
        }
    }
}
