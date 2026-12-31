import HarborPhone
import SwiftUI
import UIKit

@main struct HarborPhoneApp: App {
    @UIApplicationDelegateAdaptor(Turning.self) private var turning

    init() { AppPaths.dropOldAnswers() }

    var body: some Scene { WindowGroup { PhoneRoot() } }
}

/// iOS asks which ways up are allowed; a film lies down, a trailer may, the rest of the app stands.
final class Turning: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        NoticeDoor.shared.begin()
        NotificationCenter.default.addObserver(self, selector: #selector(connects), name: UIScene.willConnectNotification, object: nil)
        return true
    }

    @objc private func connects(_ note: Notification) { if let scene = note.object as? UIWindowScene { PageNames.lineUp(on: scene.screen.bounds.size) } }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask { TrailerPlayer.shared.ways ?? FilmKeeper.shared.ways }

    /// Downloads came through while the app was closed.
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession name: String, completionHandler: @escaping () -> Void) { DownloadsAway.heard(completionHandler) }
}
