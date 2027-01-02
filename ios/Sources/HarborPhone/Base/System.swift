import AVFAudio
import AuthenticationServices
import HarborKit
import HarborPlayer
import SwiftUI
import UIKit
import UniformTypeIdentifiers

typealias SystemPicture = UIImage

/// What the files shared with the Mac app ask of the system (HarborUI/System.swift on the Mac).
@MainActor
enum System {
    static var reducesMotion: Bool { UIAccessibility.isReduceMotionEnabled }
    /// Loaf is the app in front.
    static var isActive: Bool { UIApplication.shared.applicationState == .active }
    static var inView: Bool { isActive }
    /// A film's picture can be asked for: not while the app is left or away.
    static var showsFilm: Bool { isActive }
    /// Out of sight, the app is stopped as soon as nothing sounds.
    static var sleepsUnseen: Bool { !isActive }
    static let becameActive = UIApplication.didBecomeActiveNotification
    static var window: UIWindow? { UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first }
    /// The way the app's language is written, for what the system draws itself: pages coming in, sheets, menus. The
    /// phone's own language may be written the other way.
    static func face(right: Bool) {
        for case let s as UIWindowScene in UIApplication.shared.connectedScenes { s.traitOverrides.layoutDirection = right ? .rightToLeft : .leftToRight }
    }
    static var signInWindow: ASPresentationAnchor { window ?? ASPresentationAnchor() }

    /// Lists that stand in Discover alone: Home is short enough to be looked through.
    /// Rows that are about what was watched, and so are read anew at every launch.
    nonisolated static let notKept: Set<String> = [Because.key]
    static let notOnHome: Set<String> = ["anime-new", "anime-upcoming", "tmdb-now-playing"]

    /// A phone's app has no window to keep over others.
    static func keepOnTop(_ on: Bool) {}
    /// A phone that wakes makes the app active again, which is heard already.
    static func whenWoken(_ work: @escaping @MainActor () -> Void) {}

    /// What the account's list of devices calls this one.
    static func device(app version: String) -> DeviceDescription {
        DeviceDescription(name: UIDevice.current.model, app: "Loaf \(version)", os: "iOS \(UIDevice.current.systemVersion)")
    }

    static func open(_ page: URL) { UIApplication.shared.open(page) }

    /// To the app a link belongs to.
    static func handOver(_ page: URL) { UIApplication.shared.open(page) }

    /// A save the account's lock keeps from being made.
    static let cannotWrite = trKey("Nothing was changed: this device can't write to your account right now. Sign in to Loaf again, then try once more.")
    /// Whether a sign-in page opened over the app begins with nobody signed in.
    static let signsInAnew = true
    /// How many bytes an addon may take to say what it is.
    static let mostOfAnAddon: Int? = 4 << 20

    @discardableResult
    static func copy(_ text: String) -> Bool { UIPasteboard.general.string = text; return true }

    /// What opens an account: never on the clipboards of the owner's other devices, and gone from this one after `seconds`.
    static func copy(secret text: String, seconds: Double? = nil) {
        var options: [UIPasteboard.OptionsKey: Any] = [.localOnly: true]
        if let seconds { options[.expirationDate] = Date().addingTimeInterval(seconds) }
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: text]], options: options)
    }

    /// Said by VoiceOver.
    static func announce(_ text: String) { AccessibilityNotification.Announcement(text).post() }

    static func endTyping() { window?.endEditing(true) }

    private static var sound: AVAudioPlayer?
    static func play(_ wave: Data) {
        guard !Quiet.on else { return }
        sound = try? AVAudioPlayer(data: wave)
        sound?.play()
    }

    /// A phone in use has the app in front.
    static var idleSeconds: Double { isActive ? 0 : 3600 }

    /// iOS reads no drawings (SVG) from files: the build puts a picture of each in its place (scripts/marks.sh).
    static func picture(at file: URL) -> SystemPicture? {
        UIImage(contentsOfFile: (file.pathExtension == "svg" ? file.deletingPathExtension().appendingPathExtension("png") : file).path(percentEncoded: false))
    }

    nonisolated static func picture(_ image: CGImage, _ size: CGSize) -> SystemPicture { UIImage(cgImage: image) }

    /// iOS reads no drawings (SVG) that aren't part of the app: such a mark is left out.
    nonisolated static func drawing(_ data: Data, pixels: Int) -> CGImage? { nil }

    nonisolated static func jpeg(_ image: CGImage, quality: Double) -> Data? { UIImage(cgImage: image).jpegData(compressionQuality: quality) }
    nonisolated static func png(_ image: CGImage) -> Data? { UIImage(cgImage: image).pngData() }
}

extension SystemPicture {
    var pixels: CGImage? { cgImage }
}
