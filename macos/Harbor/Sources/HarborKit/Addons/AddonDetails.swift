import Foundation

extension AddonManager {
    /// The addon's logo; one written relative to its address is found from there (addon-logo.tsx).
    public static func logo(_ a: JSON.Object) -> String? {
        guard let logo = a.object("manifest")?.text("logo")?.trimmed, !logo.isEmpty else { return nil }
        if logo.lowercased().hasPrefix("http:") || logo.lowercased().hasPrefix("https:") { return logo }
        guard !logo.lowercased().hasPrefix("data:"), let base = urlOf(a).flatMap(URL.init) else { return nil }
        return URL(string: logo, relativeTo: base)?.absoluteString
    }
}
