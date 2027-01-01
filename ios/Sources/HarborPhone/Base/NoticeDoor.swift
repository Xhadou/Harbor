import HarborKit
import UserNotifications

/// Hears what is pressed among iOS's notices. It has to stand before the launch is over, or iOS never tells of the
/// press that started Loaf: long before there is an app to open anything, which on a locked phone comes later still.
public final class NoticeDoor: NSObject, UNUserNotificationCenterDelegate, Sendable {
    public static let shared = NoticeDoor()

    @MainActor public func begin() { UNUserNotificationCenter.current().delegate = self }

    /// The show a notice is about, and whose it was.
    static func pressed(_ info: [AnyHashable: Any]) -> (link: URL, of: String?)? {
        (info["link"] as? String).flatMap(URL.init).map { ($0, info["profile"] as? String) }
    }

    /// Planned ahead, so nothing else says it.
    public func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    public func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let p = Self.pressed(response.notification.request.content.userInfo) else { return }
        await MainActor.run { StartOpening.shared.hurry(); Running.shared.open(p.link, of: p.of) }
    }
}
