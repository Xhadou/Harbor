import HarborKit
import SwiftUI

/// The time over the film, and when it will end (fullscreen-clock.tsx).
struct FilmClock: View {
    let look: ClockLook
    /// When what plays ends, from now; nil where that isn't known.
    var end: (Date) -> Date?

    var body: some View {
        TimelineView(.periodic(from: Self.start(look.seconds), by: look.seconds ? 1 : 60)) { t in
            VStack(spacing: 5) {
                Text(look.text(t.date)).font(.system(size: look.size, weight: .semibold).monospacedDigit())
                    .foregroundStyle(look.style == .accent ? Theme.canvas : .white)
                    .padding(.horizontal, look.style == .minimal ? 4 : 14).frame(minWidth: 84, minHeight: look.size + 23)
                    .modifier(ClockBack(style: look.style))
                if look.end, let end = end(t.date) {
                    Text("\(Text(tr("Ends at")).foregroundStyle(.white.opacity(0.7))) \(Text(look.text(end, seconds: false)).foregroundStyle(.white.opacity(0.9)))")
                        .font(.system(size: max(10, (look.size * 0.8).rounded()), weight: .medium).monospacedDigit())
                        .shadow(color: .black.opacity(0.9), radius: 4, y: 1)
                }
            }
            .fixedSize()
        }
    }

    /// On the full minute, or second.
    private static func start(_ seconds: Bool) -> Date {
        let now = Date().timeIntervalSinceReferenceDate, step = seconds ? 1.0 : 60
        return Date(timeIntervalSinceReferenceDate: (now / step).rounded(.down) * step)
    }
}

private struct ClockBack: ViewModifier {
    let style: ClockLook.Style
    func body(content: Content) -> some View {
        switch style {
        case .glass: content.darkGlass(in: .capsule)
        case .minimal: content.shadow(color: .black.opacity(0.9), radius: 4, y: 1)
        case .solid: content.background(RoundedRectangle(cornerRadius: 10).fill(.black.opacity(0.85)))
        case .accent: content.background(Capsule().fill(Theme.accent))
        }
    }
}

struct ClockPreviewPart: View {
    let model: AppModel
    var body: some View {
        ZStack {
            Theme.surface
            FilmClock(look: ClockLook(settings: model.settings)) { $0.addingTimeInterval(47 * 60) }
        }
        .frame(maxWidth: .infinity).frame(height: 128)
        .clipShape(.rect(cornerRadius: 14))
        .accessibilityHidden(true)
    }
}
