import HarborPhone
import SwiftUI
import UIKit

@main struct HarborPhoneApp: App {
    @UIApplicationDelegateAdaptor(Turning.self) private var turning
    var body: some Scene { WindowGroup { PhoneRoot() } }
}

/// iOS asks which ways up are allowed; a film lies down, the rest of the app stands.
final class Turning: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask { FilmKeeper.shared.ways }

    /// Downloads came through while the app was closed.
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession name: String, completionHandler: @escaping () -> Void) { DownloadsAway.heard(completionHandler) }
}
