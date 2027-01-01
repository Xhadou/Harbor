import SwiftUI

/// Colours and measures. Text sizes are the system's text styles, never numbers.
enum Theme {
    static let canvas = Color.black
    static let surface = Color(white: 0.11)
    static let elevated = Color(white: 0.16)
    static let ink = Color.white
    static let inkMuted = ink(0.64, 0.85)
    static let inkSubtle = ink(0.42, 0.7)
    static let danger = Color(hex: 0xFF6961)
    /// A switch that is on: Loaf has no accent, and the knob is white.
    static let on = Color(white: 0.5)

    /// From the screen's edge to what is on a page.
    static let inset: CGFloat = 20
    static let gap: CGFloat = 12
    /// Between one row of a page and the next.
    static let rows: CGFloat = 32
    static let card: CGFloat = 14
    static let poster: CGFloat = 12

    /// White at this strength, and with Increase Contrast at the other.
    private static func ink(_ usual: CGFloat, _ strong: CGFloat) -> Color { Color(UIColor { UIColor(white: 1, alpha: $0.accessibilityContrast == .high ? strong : usual) }) }
}

/// A page's large name. iOS begins it at the bar's margin, which on a narrow phone is a little outside of everything that stands under it.
@MainActor
public enum PageNames {
    /// So far the bar's margin lies outside of the page's.
    private(set) static var beyond: CGFloat = 4

    public static func lineUp(on screen: CGSize) {
        let bar = UINavigationBar.appearance(), style = NSMutableParagraphStyle()
        beyond = Theme.inset - (min(screen.width, screen.height) < 414 ? 16 : 20)
        style.firstLineHeadIndent = beyond
        style.headIndent = beyond
        // A style of one's own breaks by words, and what doesn't fit would be gone without a sign.
        style.lineBreakMode = .byTruncatingTail
        bar.largeTitleTextAttributes = [.paragraphStyle: style]
    }
}

/// The system's own springs, under the names the shared files know.
public enum Motion {
    static let open = Animation.smooth(duration: 0.42)
    static let close = Animation.smooth(duration: 0.38)
    static let sources = Animation.smooth(duration: 0.34)
    static let film = Animation.smooth(duration: 0.36)
    static let screen = Animation.smooth(duration: 0.5)
    /// Home's circle, out of the pressed face and back into it: slow to leave and slow to land, and it ends, where a spring trails on.
    static let door = Animation.timingCurve(0.5, 0, 0.2, 1, duration: 0.62)
    static let quick = Animation.smooth(duration: 0.26)
    static let press = Animation.snappy(duration: 0.22)
    /// How long a PIN's last dot is looked at before the page answers.
    public static let digit = Duration.milliseconds(400)
    /// What stands in for a movement under Reduce Motion: a short fade.
    static let reduced = Animation.easeInOut(duration: 0.2)

    static func pick(_ animation: Animation, reduce: Bool) -> Animation { reduce ? reduced : animation }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }

    /// "#rrggbb" as the roster stores a profile's colour.
    init(css: String) { self.init(hex: UInt32(css.trimmingCharacters(in: CharacterSet(charactersIn: "# ")), radix: 16) ?? 0x888888) }
}
