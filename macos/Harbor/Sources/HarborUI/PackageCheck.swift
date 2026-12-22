import Foundation
import HarborEngine
import HarborPlayer

/// What macos/scripts/package-app.sh asks the finished app before calling it done: started with
/// `--package-check` it says what it was built with and ends, without a window or anything stored.
public enum PackageCheck {
    public static func runIfAsked() {
        guard CommandLine.arguments.contains("--package-check") else { return }
        let player = PlayerLibrary.version
        print("engine: \(Engine.isBuilt ? "built in" : "missing")")
        print("player: \(player ?? "missing")")
        exit(Engine.isBuilt && player != nil ? 0 : 1)
    }
}
