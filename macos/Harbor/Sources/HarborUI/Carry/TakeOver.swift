import Foundation
import HarborKit

/// What the React edition left here, before anything reads this app's settings or session.
public enum TakeOver {
    /// All it kept, at the first start in its place; at every start, what it did with the sign-in since.
    public static func run(environment: [String: String] = HarborEnvironment.current) {
        // macOS keeps the windows an app had when it quit, by bundle id. The old app's can't be
        // brought back here, and SwiftUI, told that windows were restored, then opens none.
        UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true])
        let id = AppPaths.bundleId
        guard let source = FirstRun.source(bundleId: id, environment: environment) else { return }
        let folder = URL.applicationSupportDirectory.appending(path: id, directoryHint: .isDirectory)
        let store = DefaultsStore(), secrets = KeychainStore(service: id)
        FirstRun.carry(store: store, secrets: secrets, downloads: folder.appending(path: "downloads.json"),
                       library: folder.appending(path: "local-library.json")) {
            try OldApp.read(bundleId: source)
        }
        SharedSession(bundleId: id, environment: environment, store: store, secrets: secrets)?.take()
    }
}
