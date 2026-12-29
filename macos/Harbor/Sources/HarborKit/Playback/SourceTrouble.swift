import Foundation

/// What is known of a source that didn't play (source-error-card.tsx, cinematic-player-loader.tsx).
public enum SourceTrouble {
    private static let names = [
        400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found", 408: "Request Timeout", 410: "Gone", 429: "Too Many Requests",
        500: "Internal Server Error", 502: "Bad Gateway", 503: "Service Unavailable", 504: "Gateway Timeout",
    ]

    /// "HTTP 403 Forbidden", as the server puts it.
    public static func answer(_ status: Int) -> String { "HTTP \(status)" + (names[status].map { " \($0)" } ?? "") }

    /// Whose server it is, never the address itself.
    public static func host(_ url: String?) -> String? {
        guard let u = url.flatMap({ URL(string: $0) }), ["http", "https"].contains(u.scheme?.lowercased()), let host = u.host(), !host.isEmpty else { return nil }
        return u.port.map { "\(host):\($0)" } ?? host
    }

    /// Larger than peers bring in a short while.
    public static func isHeavy(bytes: Double?) -> Bool { (bytes ?? 0) > 20 * 1_073_741_824 }
}
