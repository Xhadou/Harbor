import Foundation
import HarborKit

/// The first start in the old app's place, before anything reads this app's settings or session.
public enum TakeOver {
    public static func ifFirst(environment: [String: String] = ProcessInfo.processInfo.environment) {
        // macOS keeps the windows an app had when it quit, by bundle id. The old app's can't be
        // brought back here, and SwiftUI, told that windows were restored, then opens none.
        UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true])
        let id = AppPaths.bundleId
        guard let source = FirstRun.source(bundleId: id, environment: environment) else { return }
        let folder = URL.applicationSupportDirectory.appending(path: id, directoryHint: .isDirectory)
        FirstRun.carry(store: DefaultsStore(), secrets: KeychainStore(service: id), downloads: folder.appending(path: "downloads.json"),
                       library: folder.appending(path: "local-library.json")) {
            try OldApp.read(bundleId: source)
        }
    }
}
