import HarborKit
import ImageIO
import UniformTypeIdentifiers
import UserNotifications

/// What Harbor says through Notification Center. Pressing one opens the title it is about.
@MainActor
final class Notices: NSObject, UNUserNotificationCenterDelegate {
    private unowned let app: AppModel
    /// Only a real app has a place in Notification Center.
    private let center = Bundle.main.bundlePath.hasSuffix(".app") ? UNUserNotificationCenter.current() : nil
    /// Test runs go to Notification Center without a banner, and without asking.
    private var quiet: Bool { app.environment["HARBOR_DEV_ISOLATED"] != nil }

    init(app: AppModel) {
        self.app = app
        super.init()
        // Set before the launch is over, or the press that started Harbor is never told.
        center?.delegate = self
    }

    /// Whether macOS lets Harbor speak; asks the first time.
    @discardableResult func ask() async -> Bool {
        do { return try await center?.requestAuthorization(options: quiet ? [.alert, .provisional] : [.alert]) ?? true }
        catch { log.warning("notifications not allowed: \(error.localizedDescription, privacy: .public)"); return false }
    }

    /// The sound, if any, is the reminder's own.
    func tell(_ title: String, _ body: String, about link: SharedTitle?) {
        Task { await tell(title, body, about: link, picture: nil) }
    }

    /// With a picture beside it, where that can be had within a few seconds.
    func tell(_ title: String, _ body: String, about link: SharedTitle?, picture: String?) async {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        if let link { c.threadIdentifier = link.id; c.userInfo = ["link": link.address] }
        // The first one may come while macOS is still asking whether Harbor may.
        await ask()
        if let picture, center != nil, let file = await NoticePicture.file(picture), let held = try? UNNotificationAttachment(identifier: "", url: file) { c.attachments = [held] }
        let request = UNNotificationRequest(identifier: "\(link?.id ?? "alert")-\(UUID().uuidString)", content: c, trigger: nil)
        do { try await center?.add(request) } catch { log.warning("notification refused: \(error.localizedDescription, privacy: .public)") }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        #if os(iOS)
        // Planned ahead, so nothing else says it.
        return [.banner, .list, .sound]
        #else
        // In front, Harbor has said it itself.
        await MainActor.run { app.inView ? [.list] : [.banner, .list] }
        #endif
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let link = (info["link"] as? String).flatMap(URL.init), profile = info["profile"] as? String
        await MainActor.run { app.showWindow(); if let link { app.open(link: link, of: profile) } }
    }
}

extension AppModel {
    /// The window is in front with nothing over it, so what `say` shows is seen.
    var inView: Bool { !covered && System.inView }
}

/// A poster as Notification Center takes one: a file of its own, which it moves away.
private enum NoticePicture {
    static func file(_ url: String) async -> URL? {
        // Whichever is first: the picture, or the end of the wait for it.
        let (answers, answer) = AsyncStream.makeStream(of: CGImage?.self)
        Task { answer.yield(await ImageCache.shared.image(url, pixels: 512)) }
        Task { try? await Task.sleep(for: .seconds(8)); answer.yield(nil) }
        guard let image = await answers.first(where: { _ in true }) ?? nil else { return nil }
        let file = FileManager.default.temporaryDirectory.appending(path: "notice-\(UUID().uuidString).jpg")
        guard let out = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(out, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(out) ? file : nil
    }
}
