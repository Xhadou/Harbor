import AppKit
import AuthenticationServices

typealias SystemPicture = NSImage

/// What the files shared with the iPhone app ask of the system. The phone has a file of its own with
/// the same names (ios/Sources/HarborPhone/System.swift).
@MainActor
enum System {
    static var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// Harbor is the app in front.
    static var isActive: Bool { NSApp.isActive }
    /// The main window can be seen, in front.
    static var inView: Bool { NSApp.isActive && NSApp.windows.contains { $0.identifier?.rawValue == "main" && $0.isVisible && !$0.isMiniaturized } }
    static let becameActive = NSApplication.didBecomeActiveNotification
    static var signInWindow: ASPresentationAnchor { NSApp.windows.first { $0.identifier?.rawValue == "main" } ?? ASPresentationAnchor() }

    static func keepOnTop(_ on: Bool) { for w in NSApp.windows where w.identifier?.rawValue == "main" { w.level = on ? .floating : .normal } }

    static func whenWoken(_ work: @escaping @MainActor () -> Void) {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { work() } }
    }

    static func open(_ page: URL) { NSWorkspace.shared.open(page) }

    @discardableResult
    static func copy(_ text: String) -> Bool {
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.setString(text, forType: .string)
    }

    /// Said by VoiceOver.
    static func announce(_ text: String) {
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    /// Takes the keyboard from whatever field has it.
    static func endTyping() { for w in NSApp.windows { w.makeFirstResponder(nil) } }

    nonisolated static func jpeg(_ image: CGImage, quality: Double) -> Data? {
        NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: quality])
    }

    nonisolated static func png(_ image: CGImage) -> Data? { NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) }

    /// A drawing (SVG), which ImageIO doesn't read: some marks are only published as one.
    nonisolated static func drawing(_ data: Data, pixels: Int) -> CGImage? {
        guard data.count < 2_000_000, data.prefix(2048).range(of: Data("<svg".utf8)) != nil, let i = NSImage(data: data), i.size.width > 0, i.size.height > 0 else { return nil }
        let k = CGFloat(pixels) / max(i.size.width, i.size.height)
        var frame = CGRect(x: 0, y: 0, width: (i.size.width * k).rounded(.up), height: (i.size.height * k).rounded(.up))
        guard let c = CGContext(data: nil, width: Int(frame.width), height: Int(frame.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let image = i.cgImage(forProposedRect: &frame, context: NSGraphicsContext(cgContext: c, flipped: false), hints: nil) else { return nil }
        c.draw(image, in: frame)
        return c.makeImage()
    }
}

extension SystemPicture {
    var pixels: CGImage? { cgImage(forProposedRect: nil, context: nil, hints: nil) }
}
