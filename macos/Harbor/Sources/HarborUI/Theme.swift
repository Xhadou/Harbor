import SwiftUI

/// The Mac palette and type scale of the current app (src/lib/mac-chrome.ts, index.css), so the two
/// look alike side by side.
public enum Theme {
    public static let canvas = Color(hex: 0x0B0B0D)
    public static let surface = Color(hex: 0x141416)
    public static let elevated = Color(hex: 0x1D1D20)
    public static let raised = Color(hex: 0x28282C)
    public static let ink = Color(hex: 0xF5F5F7)
    public static let inkMuted = Color(hex: 0xA1A1A6)
    public static let inkSubtle = Color(hex: 0x6E6E73)
    public static let edge = Color(hex: 0x48484A)
    /// What stands out does so in white: colour belongs to the films (docs/identity/v2).
    public static let accent = ink
    public static let warning = Color(hex: 0xFF9F0A)
    public static let danger = Color(hex: 0xFF453A)
    public static let success = Color(hex: 0x30D158)

    /// Fills are ink at a low alpha.
    public static let fillWell = ink.opacity(0.07)
    public static let fill = ink.opacity(0.12)
    public static let fillHover = ink.opacity(0.17)

    public static let cardRadius: CGFloat = 12
    public static let controlRadius: CGFloat = 8
    public static let panelRadius: CGFloat = 16

    /// The gap between two cards of a row (MAC_ROW_GAP).
    public static let rowGap: CGFloat = 12
    /// Where page content starts beside the sidebar's floating glass; less in a narrow window.
    @MainActor public static var pageInset: CGFloat { (48 * PageFit.shared.scale).rounded() }
}

/// How large a page's artwork, its words and its buttons are drawn: full size in a window of the
/// usual width, smaller with a narrower one. Whatever reads it is drawn again when it changes.
@MainActor
@Observable
public final class PageFit {
    public static let shared = PageFit()
    public private(set) var scale: CGFloat = 1

    /// How large the profile wants its posters.
    public private(set) var poster: CGFloat = 1

    func set(poster: CGFloat) { if poster != self.poster { self.poster = poster } }

    /// The width a page has beside the sidebar.
    func set(width: CGFloat) {
        let s = Self.scale(width: width)
        if s != scale { scale = s }
    }

    /// In steps, so that dragging the window's edge doesn't write every page anew at each point.
    nonisolated static func scale(width: CGFloat) -> CGFloat { (min(1, max(0.74, width / 1040)) * 50).rounded() / 50 }
}

extension CGFloat {
    /// This size, as the window has room for it.
    @MainActor var fitted: CGFloat { self * PageFit.shared.scale }
}

public enum Typeface {
    public static let title = Font.system(size: 26, weight: .bold)
    public static let heading = Font.system(size: 17, weight: .semibold)
    public static let lead = Font.system(size: 15)
    public static let body = Font.system(size: 13)
    public static let small = Font.system(size: 12)
    public static let caption = Font.system(size: 11)
    public static let cardTitle = Font.system(size: 15, weight: .medium)
    public static let cardCaption = Font.system(size: 13)
}

extension Text {
    /// A page's own name, the same size on every page.
    func pageTitle() -> Text { font(Typeface.title).tracking(-0.4) }
}

/// The current app's motion: 520 ms in on cubic-bezier(.4,0,.15,1), 420 ms back on
/// cubic-bezier(.3,0,.1,1). Every change goes through these, or none when Reduce Motion is on.
public enum Motion {
    public static let liftIn = Animation.timingCurve(0.4, 0, 0.15, 1, duration: 0.52)
    public static let liftOut = Animation.timingCurve(0.3, 0, 0.1, 1, duration: 0.42)
    /// Opening a page and its mirror.
    public static let open = Animation.timingCurve(0.3, 0, 0.1, 1, duration: 0.5)
    public static let close = Animation.timingCurve(0.3, 0, 0.1, 1, duration: 0.44)
    /// The sources over a title, and away again (play-picker's own fade).
    public static let sources = Animation.timingCurve(0.3, 0, 0.1, 1, duration: 0.34)
    /// The page and the film, one into the other (the player's stage, index.css harbor-player-leave-page).
    public static let film = Animation.timingCurve(0.4, 0, 0.6, 1, duration: 0.34)
    /// Screen to screen (sign-in, picker, Home).
    public static let screen = Animation.timingCurve(0.3, 0, 0.1, 1, duration: 0.55)
    public static let quick = Animation.timingCurve(0.3, 0, 0.1, 1, duration: 0.24)
    /// How long a PIN's last dot is looked at before the page answers.
    public static let digit = Duration.milliseconds(400)
    /// How long a profile's lock is seen open before the profile comes.
    public static let unlock = Duration.milliseconds(480)
    /// What stands in for a movement under Reduce Motion: a short fade.
    public static let reduced = Animation.easeInOut(duration: 0.2)

    public static func pick(_ animation: Animation, reduce: Bool) -> Animation { reduce ? reduced : animation }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }

    /// "#rrggbb" as the roster stores a profile's colour.
    init(css: String) {
        let hex = css.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        self.init(hex: UInt32(hex, radix: 16) ?? 0x888888)
    }

    /// A web colour of 3, 6 or 8 digits, the last two its opacity.
    init?(web: String?) {
        guard var hex = web?.dropFirst().description else { return nil }
        if hex.count == 3 || hex.count == 4 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6 || hex.count == 8, let n = UInt32(hex, radix: 16) else { return nil }
        self = hex.count == 6 ? Color(hex: n) : Color(hex: n >> 8, alpha: Double(n & 0xFF) / 255)
    }
}

/// How a row of cards is sized (src/lib/mac-row-fit.ts): a card's width comes from the window, so
/// any window shows the same number of cards and part of the next, which says the row goes on.
public enum RowFit {
    public static let peek: CGFloat = 0.4
    static let posterShare: CGFloat = 0.1377
    public static let posterMin: CGFloat = 144
    static let scaleMin: CGFloat = 0.8
    static let scaleMax: CGFloat = 1.6

    /// The width a row's cards aim for in a window this wide.
    public static func target(min: CGFloat, windowWidth: CGFloat) -> CGFloat {
        min * Swift.min(scaleMax, Swift.max(scaleMin, windowWidth * posterShare / posterMin))
    }

    static func cell(_ available: CGFloat, _ count: Int) -> CGFloat {
        (available - CGFloat(count) * Theme.rowGap) / (CGFloat(count) + peek)
    }

    /// The card width for a row `available` points wide: the count of whole cards whose width comes
    /// nearest the target, with part of one more in view. Rounded up to 1/64 as the web app does.
    public static func fit(available: CGFloat, min: CGFloat, windowWidth: CGFloat) -> (cell: CGFloat, count: Int) {
        let target = target(min: min, windowWidth: windowWidth)
        let nearest = Swift.max(1, Int(((available - peek * target) / (target + Theme.rowGap)).rounded()))
        var best = (cell: cell(available, nearest), count: nearest)
        for count in [nearest - 1, nearest + 1] where count >= 1 {
            let c = cell(available, count)
            if abs(c - target) < abs(best.cell - target) { best = (c, count) }
        }
        return ((ceil(best.cell * 64) + 1) / 64, best.count)
    }
}
