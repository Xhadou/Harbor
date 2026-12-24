import AVFAudio
import AuthenticationServices
import HarborKit
import HarborPlayer
import SwiftUI
import UIKit

typealias SystemPicture = UIImage

/// What the files shared with the Mac app ask of the system (HarborUI/System.swift on the Mac).
@MainActor
enum System {
    static var reducesMotion: Bool { UIAccessibility.isReduceMotionEnabled }
    /// Harbor is the app in front.
    static var isActive: Bool { UIApplication.shared.applicationState == .active }
    static var inView: Bool { isActive }
    /// A film's picture can be asked for: not while the app is left or away.
    static var showsFilm: Bool { isActive }
    static let becameActive = UIApplication.didBecomeActiveNotification
    static var window: UIWindow? { UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first }
    static var signInWindow: ASPresentationAnchor { window ?? ASPresentationAnchor() }

    /// A phone's app has no window to keep over others.
    static func keepOnTop(_ on: Bool) {}
    /// A phone that wakes makes the app active again, which is heard already.
    static func whenWoken(_ work: @escaping @MainActor () -> Void) {}

    /// What the account's list of devices calls this one.
    static func device(app version: String) -> DeviceDescription {
        DeviceDescription(name: UIDevice.current.model, app: "Harbor \(version)", os: "iOS \(UIDevice.current.systemVersion)")
    }

    static func open(_ page: URL) { UIApplication.shared.open(page) }

    /// To the app a link belongs to.
    static func handOver(_ page: URL) { UIApplication.shared.open(page) }

    @discardableResult
    static func copy(_ text: String) -> Bool { UIPasteboard.general.string = text; return true }

    /// Said by VoiceOver.
    static func announce(_ text: String) { AccessibilityNotification.Announcement(text).post() }

    /// Sheets and menus stand beside the app's view in its window, and take their direction from there.
    static func mirror(_ on: Bool) {
        for s in UIApplication.shared.connectedScenes { (s as? UIWindowScene)?.windows.forEach { $0.traitOverrides.layoutDirection = on ? .rightToLeft : .leftToRight } }
    }

    static func endTyping() { window?.endEditing(true) }

    private static var sound: AVAudioPlayer?
    static func play(_ wave: Data) {
        guard !Quiet.on else { return }
        sound = try? AVAudioPlayer(data: wave)
        sound?.play()
    }

    /// A phone in use has the app in front.
    static var idleSeconds: Double { isActive ? 0 : 3600 }

    static func picture(at file: URL) -> SystemPicture? { UIImage(contentsOfFile: file.path(percentEncoded: false)) }

    nonisolated static func picture(_ image: CGImage, _ size: CGSize) -> SystemPicture { UIImage(cgImage: image) }

    /// iOS reads no drawings (SVG) that aren't part of the app: such a mark is left out.
    nonisolated static func drawing(_ data: Data, pixels: Int) -> CGImage? { nil }

    nonisolated static func jpeg(_ image: CGImage, quality: Double) -> Data? { UIImage(cgImage: image).jpegData(compressionQuality: quality) }
    nonisolated static func png(_ image: CGImage) -> Data? { UIImage(cgImage: image).pngData() }
}

extension SystemPicture {
    var pixels: CGImage? { cgImage }
}
