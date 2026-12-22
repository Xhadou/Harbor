import os

/// What HarborKit notes for whoever reads the system log. Never a token, key, password or email:
/// only what happened, a document's key, a status or the kind of an error.
enum Log {
    static let account = Logger(subsystem: "app.harbor.mac.native", category: "account")
    static let trackers = Logger(subsystem: "app.harbor.mac.native", category: "trackers")
    static let data = Logger(subsystem: "app.harbor.mac.native", category: "data")
    static let carry = Logger(subsystem: "app.harbor.mac.native", category: "carry")

    /// The kind of an error, as the TV logs `javaClass.simpleName`: never its message, which may hold a URL.
    static func kind(_ e: Error) -> String {
        if let h = e as? HarborError { return "HarborError \(h.status) \(h.code ?? "-")" }
        return String(describing: type(of: e))
    }
}
