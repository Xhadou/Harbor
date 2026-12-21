import Foundation

/// Where this run of the app finds its services. The released apps always use the production
/// service; `HARBOR_SERVICE_URL` points a run at another one (a local `wrangler dev`), for testing.
public enum HarborEnvironment {
    public static let serviceVariable = "HARBOR_SERVICE_URL"

    /// The Harbor service to use: the variable when it holds an http(s) address, else production.
    public static func serviceURL(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> String {
        guard let raw = environment[serviceVariable]?.trimmingCharacters(in: .whitespaces), !raw.isEmpty,
              let url = URL(string: raw), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.host != nil else { return harborService }
        var s = raw
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }
}
