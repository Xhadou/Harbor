import AppKit
import HarborKit

extension AppModel {
    /// Opens Harbor afresh, the page gone dark first.
    func openAfresh() {
        Task {
            try? await Task.sleep(for: .milliseconds(420))
            do {
                try UpdateInstaller(app: Bundle.main.bundleURL, current: Self.version, bundleId: AppPaths.bundleId)
                    .relaunch(clearing: nil, environment: HarborEnvironment.current.filter { $0.key.hasPrefix("HARBOR_") })
                // From the run loop: quitting waits for work on the main actor, which this task would be holding.
                // In every mode: the system's offer of a password follows the pointer in one of its own.
                NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0, inModes: [.common])
            } catch {
                log.error("not opened again: \(error.localizedDescription, privacy: .public)")
                gate?.stay()
            }
        }
    }
}
