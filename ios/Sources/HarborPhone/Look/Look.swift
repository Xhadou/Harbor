import SwiftUI

/// The Mac app's colours and movements (HarborUI/Theme.swift), at a phone's sizes.
enum Theme {
    static let canvas = Color(hex: 0x0B0B0D)
    static let surface = Color(hex: 0x141416)
    static let elevated = Color(hex: 0x1D1D20)
    static let ink = Color(hex: 0xF5F5F7)
    static let inkMuted = Color(hex: 0xA1A1A6)
    static let inkSubtle = Color(hex: 0x6E6E73)
    static let danger = Color(hex: 0xFF6961)
    static let cardRadius: CGFloat = 12
    static let inset: CGFloat = 20
    static let gap: CGFloat = 12
}

enum Motion {
    static let screen = Animation.timingCurve(0.3, 0, 0.1, 1, duration: 0.55)
    static let quick = Animation.timingCurve(0.3, 0, 0.1, 1, duration: 0.24)
    static let press = Animation.timingCurve(0.3, 0, 0.1, 1, duration: 0.3)
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    /// "#rrggbb" as the roster stores a profile's colour.
    init(css: String) { self.init(hex: UInt32(css.trimmingCharacters(in: CharacterSet(charactersIn: "# ")), radix: 16) ?? 0x888888) }
}

/// Sinks a little under the finger.
struct Pressed: ButtonStyle {
    var scale: CGFloat = 0.96
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? scale : 1).animation(Motion.press, value: configuration.isPressed)
    }
}

/// The page's one main button.
struct MainButton: View {
    let words: String
    var symbol: String?
    var busy = false
    let go: () -> Void

    var body: some View {
        Button(action: go) {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(.black) } else {
                    if let symbol { Image(systemName: symbol).font(.system(size: 17, weight: .bold)) }
                    Text(words).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .font(.system(size: 17, weight: .semibold)).foregroundStyle(.black)
            .frame(maxWidth: .infinity).frame(height: 50).background(.white, in: .capsule).contentShape(Capsule())
        }
        .buttonStyle(Pressed()).disabled(busy)
    }
}
