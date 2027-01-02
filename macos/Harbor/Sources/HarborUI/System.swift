import AppKit
import AuthenticationServices
import HarborKit

typealias SystemPicture = NSImage

/// What the files shared with the iPhone app ask of the system. The phone has a file of its own with
/// the same names (ios/Sources/HarborPhone/System.swift).
@MainActor
enum System {
    /// Not `NSApp`, which is nil until something has asked for the application: a test can be first to.
    private static var app: NSApplication { .shared }
    static var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// Loaf is the app in front.
    static var isActive: Bool { app.isActive }
    /// The main window can be seen, in front.
    static var inView: Bool { app.isActive && app.windows.contains { $0.identifier?.rawValue == "main" && $0.isVisible && !$0.isMiniaturized } }
    /// The app is out of sight, where it is stopped as soon as nothing sounds: never on the Mac.
    static let sleepsUnseen = false
    static func staysAwake(while on: @escaping @MainActor () -> Bool) {}
    /// A film's picture can be asked for.
    static let showsFilm = true
    static let becameActive = NSApplication.didBecomeActiveNotification
    static var signInWindow: ASPresentationAnchor { app.windows.first { $0.identifier?.rawValue == "main" } ?? ASPresentationAnchor() }

    static func keepOnTop(_ on: Bool) { for w in app.windows where w.identifier?.rawValue == "main" { w.level = on ? .floating : .normal } }

    static func whenWoken(_ work: @escaping @MainActor () -> Void) {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { work() } }
    }

    static func device(app version: String) -> DeviceDescription { .mac(appVersion: version) }

    /// Lists of Home's own that this app's Home leaves out: none.
    static let notOnHome: Set<String> = []
    /// Rows not kept for the next launch: none.
    nonisolated static let notKept: Set<String> = []

    static func open(_ page: URL) { NSWorkspace.shared.open(page) }

    /// To another app that opens such links, if there is one.
    static func handOver(_ url: URL) {
        let apps = NSWorkspace.shared.urlsForApplications(toOpen: url)
        guard let other = apps.first(where: { Bundle(url: $0)?.bundleIdentifier?.hasPrefix("app.harbor") == false }) else { return }
        NSWorkspace.shared.open([url], withApplicationAt: other, configuration: NSWorkspace.OpenConfiguration())
    }

    /// A save the account's lock keeps from being made.
    static let cannotWrite = trKey("Nothing was changed: this Mac can't write to your account right now. Sign in to Loaf again, then try once more.")
    /// Whether a sign-in page opened over the app begins with nobody signed in.
    static let signsInAnew = false
    /// How many bytes an addon may take to say what it is; nil for any.
    static let mostOfAnAddon: Int? = nil

    @discardableResult
    static func copy(_ text: String) -> Bool {
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.setString(text, forType: .string)
    }

    /// Said by VoiceOver.
    static func announce(_ text: String) {
        NSAccessibility.post(element: app as Any, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    /// Takes the keyboard from whatever field has it.
    static func endTyping() { for w in app.windows { w.makeFirstResponder(nil) } }

    private static var sound: NSSound?
    /// A short sound, in the place of one that still plays.
    static func play(_ wave: Data) {
        sound?.stop()
        sound = NSSound(data: wave)
        sound?.play()
    }

    /// Since the keys or the pointer were last used, in any app.
    static var idleSeconds: Double { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) }

    static func picture(at file: URL) -> SystemPicture? { NSImage(contentsOf: file) }

    nonisolated static func picture(_ image: CGImage, _ size: CGSize) -> SystemPicture { NSImage(cgImage: image, size: size) }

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
