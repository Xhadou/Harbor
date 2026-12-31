import HarborKit
import SwiftUI

/// The seek bar as the viewer has it (seek-bar-visual.tsx): what is played, what is read ahead,
/// marks cut into both, and the dot.
struct SeekTrack<Marks: View>: View {
    let look: SeekLook
    /// Shares of the whole.
    let played: CGFloat
    let ahead: CGFloat
    var hovered = false
    var dragged = false
    @ViewBuilder var marks: (_ width: CGFloat, _ height: CGFloat) -> Marks

    var body: some View {
        let h = look.height(hovered: hovered, dragged: dragged), color = look.color.isEmpty ? Color.white : Color(css: look.color)
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.15))
                if look.fill { Capsule().fill(.white.opacity(look.fillOpacity)).frame(width: w * ahead) }
                fill(color).frame(width: w * played).clipShape(Capsule())
                marks(w, h)
            }
            .frame(height: h)
            .clipShape(Capsule())
            .overlay(alignment: .leading) {
                let size = look.dotSize(hovered: hovered, dragged: dragged)
                dot(look.bar == .rainbow || look.bar == .image ? .white : color).frame(width: size, height: size)
                    .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
                    .offset(x: w * played - size / 2)
                    .opacity(look.showsDot(hovered: hovered, dragged: dragged) ? 1 : 0)
            }
            .frame(maxHeight: .infinity)
        }
        .animation(Motion.quick, value: h)
        .animation(Motion.quick, value: hovered)
    }

    @ViewBuilder private func fill(_ color: Color) -> some View {
        switch look.bar {
        case .flat: color
        case .glass:
            color.overlay(LinearGradient(stops: [.init(color: .white.opacity(0.28), location: 0), .init(color: .white.opacity(0.04), location: 0.5), .init(color: .black.opacity(0.18), location: 1)],
                                         startPoint: .top, endPoint: .bottom))
        case .pinstripe: color.overlay(Pinstripes())
        case .rainbow:
            VStack(spacing: 0) { ForEach([0xFF595E, 0xFF924C, 0xFFCA3A, 0x8AC926, 0x1982C4, 0x6A4C93] as [UInt32], id: \.self) { Rectangle().fill(Color(hex: $0)) } }
        case .image: TiledPicture(address: look.barImage)
        }
    }

    @ViewBuilder private func dot(_ color: Color) -> some View {
        if look.dot == .image, !look.dotImage.isEmpty { DataPicture(address: look.dotImage) } else {
            GeometryReader { g in RoundedRectangle(cornerRadius: g.size.width * (look.dot == .square ? 0.2 : 0.5)).fill(color) }
        }
    }
}

/// Slanted stripes that wander along.
private struct Pinstripes: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.barsShown) private var barsShown
    private static let period = 22.627

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || !barsShown)) { t in
            Canvas { c, size in
                let moved = reduceMotion ? 0 : (t.date.timeIntervalSinceReferenceDate / 1.4).truncatingRemainder(dividingBy: 1) * Self.period
                for x in stride(from: moved - Self.period, to: size.width + size.height, by: Self.period) {
                    for (from, shade) in [(0.0, 0.28), (Self.period / 2, 0.14)] {
                        let a = x + from, b = a + Self.period / 4
                        c.fill(Path { p in p.addLines([CGPoint(x: a, y: 0), CGPoint(x: b, y: 0), CGPoint(x: b - size.height, y: size.height), CGPoint(x: a - size.height, y: size.height)]) },
                               with: .color(.black.opacity(shade)))
                    }
                }
            }
        }
    }
}
