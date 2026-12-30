import Foundation

/// Where this run of the app finds its services. The released apps always use the production
/// service; `HARBOR_SERVICE_URL` points a run at another one (a local `wrangler dev`), for testing.
public enum HarborEnvironment {
    /// The environment the app reads its `HARBOR_…` switches from. They stand in for services, keys
    /// and sign-ins, so only a debug or test build (build-app.sh) has them: a released app must not
    /// send a sign-in elsewhere because of a variable somebody set. Never read ProcessInfo's directly.
    public static let current: [String: String] = {
        let all = ProcessInfo.processInfo.environment
        #if DEBUG || HARBOR_DEV
        // Nothing listens there: a test that names no service must not reach the deployed one.
        let closed = NSClassFromString("XCTestCase") == nil ? [:] : [serviceVariable: "http://127.0.0.1:9", relayVariable: "ws://127.0.0.1:9"]
        // The name is how check-package.py recognises a build that still has the switches.
        return closed.merging(all) { $1 }.merging(["HARBOR_DEVELOPMENT_BUILD": "1"]) { $1 }
        #else
        return withoutSwitches(all)
        #endif
    }()

    static func withoutSwitches(_ environment: [String: String]) -> [String: String] {
        environment.filter { !$0.key.hasPrefix("HARBOR_") }
    }

    public static let serviceVariable = "HARBOR_SERVICE_URL"

    /// The Harbor service to use: the variable when it holds an http(s) address, else production.
    public static func serviceURL(_ environment: [String: String] = HarborEnvironment.current) -> String {
        guard let raw = environment[serviceVariable]?.trimmingCharacters(in: .whitespaces), !raw.isEmpty,
              let url = URL(string: raw), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.host != nil else { return harborService }
        var s = raw
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    public static let titlesVariable = "HARBOR_TITLES_URL"

    /// Where films and shows are asked for first; nil when a test's service stands in and has no such door.
    public static func titlesURL(_ environment: [String: String] = HarborEnvironment.current) -> String? {
        if let own = environment[titlesVariable], !own.isEmpty { return own }
        return serviceURL(environment) == harborService ? harborTitles : nil
    }

    public static let relayVariable = "HARBOR_RELAY_URL"

    /// A watch-party relay that stands in for the profile's own, for testing.
    public static func relayURL(_ environment: [String: String] = HarborEnvironment.current) -> String? {
        guard let raw = environment[relayVariable]?.trimmingCharacters(in: .whitespaces),
              let url = URL(string: raw), ["ws", "wss"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else { return nil }
        return raw
    }
}
