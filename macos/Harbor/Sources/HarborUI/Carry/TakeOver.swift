import Foundation
import HarborKit

/// The first start in the old app's place, before anything reads this app's settings or session.
public enum TakeOver {
    public static func ifFirst(environment: [String: String] = ProcessInfo.processInfo.environment) {
        let id = AppPaths.bundleId
        guard let source = FirstRun.source(bundleId: id, environment: environment) else { return }
        let folder = URL.applicationSupportDirectory.appending(path: id, directoryHint: .isDirectory)
        FirstRun.carry(store: DefaultsStore(), secrets: KeychainStore(service: id), downloads: folder.appending(path: "downloads.json")) {
            try OldApp.read(bundleId: source)
        }
    }
}
