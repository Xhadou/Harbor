import Foundation

/// An address somebody wrote, before it is gone to (external-link-policy.ts, external-link-preference.ts).
public struct LinkOut: Hashable, Sendable {
    public enum Refusal: Error, Hashable, Sendable { case notAnAddress, unsupported, credentials }
    public enum Way: String, Sendable { case browser, harbor }

    public let url: URL
    public let host: String
    /// Harbor's own viewer shows secure pages only.
    public var staysInHarbor: Bool { url.scheme?.lowercased() == "https" }

    public static func read(_ raw: String) -> Result<LinkOut, Refusal> {
        let s = raw.trimmed
        guard !s.isEmpty, let c = URLComponents(string: s) ?? s.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed.union(.init(charactersIn: "#%"))).flatMap(URLComponents.init(string:)), let scheme = c.scheme?.lowercased() else { return .failure(.notAnAddress) }
        guard scheme == "http" || scheme == "https" else { return .failure(.unsupported) }
        guard let host = c.host?.lowercased(), !host.isEmpty, let url = c.url else { return .failure(.notAnAddress) }
        guard (c.user ?? "").isEmpty, (c.password ?? "").isEmpty else { return .failure(.credentials) }
        return .success(LinkOut(url: url, host: host))
    }

    public static let wayKey = "harbor.external-link-destination.v1"

    /// What the button does, and what its menu offers instead.
    public func ways(_ preferred: Way) -> (main: Way, other: Way?) {
        staysInHarbor ? (preferred, preferred == .harbor ? .browser : .harbor) : (.browser, nil)
    }

    /// A line of text with the addresses in it (linkify.tsx).
    public static func parts(_ text: String) -> [(text: String, link: String?)] {
        var out: [(String, String?)] = [], at = text.startIndex
        for m in text.matches(of: /(https?:\/\/[^\s]+|www\.[^\s]+)/.ignoresCase()) {
            if at < m.range.lowerBound { out.append((String(text[at..<m.range.lowerBound]), nil)) }
            let raw = String(m.output.0)
            var clean = raw
            while let c = clean.last, ".,!?)]}\"'".contains(c) { clean.removeLast() }
            out.append((raw, clean.lowercased().hasPrefix("http://") || clean.lowercased().hasPrefix("https://") ? clean : "https://\(clean)"))
            at = m.range.upperBound
        }
        if at < text.endIndex { out.append((String(text[at...]), nil)) }
        return out
    }
}
