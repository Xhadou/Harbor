import Foundation

extension AddonManager {
    /// The addon's logo; one written relative to its address is found from there (addon-logo.tsx).
    public static func logo(_ a: JSON.Object) -> String? {
        guard let logo = a.object("manifest")?.text("logo")?.trimmed, !logo.isEmpty else { return nil }
        if logo.lowercased().hasPrefix("http:") || logo.lowercased().hasPrefix("https:") { return logo }
        guard !logo.lowercased().hasPrefix("data:"), let base = urlOf(a).flatMap(URL.init) else { return nil }
        return URL(string: logo, relativeTo: base)?.absoluteString
    }

    /// Its page of options with the options it has now, which are in its address (`manifestToConfigureUrl`).
    /// They may hold a key: this goes to the addon's own site, from this Mac, and nowhere else.
    public static func optionsPage(_ url: String) -> String? {
        guard let r = url.range(of: "manifest.json", options: [.caseInsensitive, .backwards]), r.upperBound == url.endIndex || url[r.upperBound] == "?" else { return nil }
        return url[..<r.lowerBound] + "configure"
    }

    /// The address without what can be a key: "https://host/…/manifest.json".
    public static func maskedUrl(_ url: String) -> String {
        guard let u = URLComponents(string: url), let scheme = u.scheme, let host = u.host else { return "••••••••••••••••" }
        return "\(scheme)://\(host)/…/manifest.json"
    }

    /// As Stremio's own link to an addon.
    public static func stremioLink(_ url: String) -> String {
        url.range(of: "://").map { "stremio://" + url[$0.upperBound...] } ?? url
    }
}
