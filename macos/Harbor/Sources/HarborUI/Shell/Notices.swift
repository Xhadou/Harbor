import AppKit
import HarborKit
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
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        if let link { c.threadIdentifier = link.id; c.userInfo = ["link": link.address] }
        let request = UNNotificationRequest(identifier: "\(link?.id ?? "alert")-\(UUID().uuidString)", content: c, trigger: nil)
        Task {
            // The first one may come while macOS is still asking whether Harbor may.
            await ask()
            do { try await center?.add(request) } catch { log.warning("notification refused: \(error.localizedDescription, privacy: .public)") }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        // In front, Harbor has said it itself.
        await MainActor.run { app.inView ? [.list] : [.banner, .list] }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let link = (response.notification.request.content.userInfo["link"] as? String).flatMap(URL.init)
        await MainActor.run { app.showWindow(); if let link { app.open(link: link) } }
    }
}

extension AppModel {
    /// The window is in front with nothing over it, so what `say` shows is seen.
    var inView: Bool { NSApp.isActive && !covered && NSApp.windows.contains { $0.identifier?.rawValue == "main" && $0.isVisible && !$0.isMiniaturized } }
}
