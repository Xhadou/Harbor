import CoreGraphics

/// Where Harbor's window stands: the first time it opens, and after full screen (display_fit.rs, fullscreen-state.ts).
public enum WindowRules {
    public static let first = CGSize(width: 1280, height: 800)

    /// Of a first window: at most 94 % of what the screen has free.
    public static func firstSize(in free: CGSize) -> CGSize {
        CGSize(width: min(first.width, (free.width * 0.94).rounded(.down)), height: min(first.height, (free.height * 0.94).rounded(.down)))
    }

    /// In the middle of `screen`, as large as it is.
    public static func centred(_ size: CGSize, in screen: CGRect) -> CGRect {
        CGRect(x: screen.minX + max(0, ((screen.width - size.width) / 2).rounded()), y: screen.minY + max(0, ((screen.height - size.height) / 2).rounded()), width: size.width, height: size.height)
    }

    /// The window already fills what the screen has free.
    public static func fills(_ window: CGRect, _ free: CGRect) -> Bool {
        abs(window.minX - free.minX) < 2 && abs(window.minY - free.minY) < 2 && abs(window.width - free.width) < 2 && abs(window.height - free.height) < 2
    }
}

/// What the full-screen button and key do.
public enum FullScreenKind: String, Sendable {
    case real = "fullscreen", filled = "maximized"

    /// A window without a frame is no choice on a Mac.
    public init(setting: String?) { self = setting == "maximized" ? .filled : .real }
}

/// Which section a key with Control goes to (tab-hotkeys.tsx): Tab the next, with Shift the one before, 1 to 9 that one.
public enum SectionKeys {
    public enum Step: Hashable, Sendable { case by(Int), to(Int) }

    /// `key` by its web name, with only Control and Shift told apart.
    public static func step(_ key: String, control: Bool, shift: Bool, others: Bool) -> Step? {
        guard control, !others else { return nil }
        if key == "Tab" { return .by(shift ? -1 : 1) }
        guard !shift, key.count == 1, let n = Int(key), n > 0 else { return nil }
        return .to(n - 1)
    }
}
