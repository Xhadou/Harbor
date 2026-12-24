import Foundation

/// Takes out of a log or a report what names the viewer or opens something of theirs
/// (src-tauri/src/log_privacy.rs): addresses keep their host, everything that could be a key goes.
public enum LogPrivacy {
    static let hidden = "[REDACTED]"

    private struct Rule: @unchecked Sendable {
        let pattern: NSRegularExpression
        let put: (_ group: (Int) -> String?) -> String

        init(_ pattern: String, _ put: @escaping (_ group: (Int) -> String?) -> String) {
            self.pattern = try! NSRegularExpression(pattern: pattern)
            self.put = put
        }

        func apply(_ text: String) -> String {
            let all = text as NSString
            let found = pattern.matches(in: text, range: NSRange(location: 0, length: all.length))
            guard !found.isEmpty else { return text }
            let out = NSMutableString()
            var from = 0
            for m in found {
                out.append(all.substring(with: NSRange(location: from, length: m.range.location - from)))
                out.append(put { i in i < m.numberOfRanges && m.range(at: i).location != NSNotFound ? all.substring(with: m.range(at: i)) : nil })
                from = m.range.upperBound
            }
            out.append(all.substring(from: from))
            return out as String
        }
    }

    private static let rules: [Rule] = [
        // A playback address's path can be the credential itself, even without a named token.
        Rule(#"(?i)\b(?:https?|ftp|rtsp|rtmp|smb)://[^\s\"'<>]+"#) { g in
            guard let c = URLComponents(string: g(0) ?? ""), let scheme = c.scheme?.lowercased(), let host = c.host?.lowercased(), !host.isEmpty else { return hidden }
            let usual = ["http": 80, "https": 443, "ftp": 21][scheme]
            return "\(scheme)://\(host)\(c.port.flatMap { $0 == usual ? nil : ":\($0)" } ?? "")/\(hidden)"
        },
        Rule(#"(?i)\b(GET|POST|HEAD|PUT|PATCH|DELETE|OPTIONS)\s+\S+(\s+HTTP/\d(?:\.\d)?)"#) { "\($0(1) ?? "") \(hidden)\($0(2) ?? "")" },
        Rule(#"(?im)\b(authorization|proxy-authorization|cookie|set-cookie|x-api-key|x-auth-token|api-key)\s*:\s*[^\r\n]*"#) { g in
            "\(g(1) ?? ""): \(g(0)?.lowercased().contains(": bearer ") == true ? "Bearer " : "")\(hidden)"
        },
        Rule(#"(?i)bearer\s+[A-Za-z0-9._~+/=\-]{8,}"#) { _ in "Bearer \(hidden)" },
        Rule(#"(?i)(authorization"?\s*[:=]\s*"?)(bearer\s+|basic\s+)?([^"'\s,;&}\)]+)"#) { "\($0(1) ?? "")\($0(2) ?? "")\(hidden)" },
        Rule(#"(?i)(harbor\.(?:theme-session|session\.token|auth(?:\.[A-Za-z0-9_.-]+)?))("?\s*[:=]\s*"?)([^"'\s,;&}\)]+)"#) { "\($0(1) ?? "")\($0(2) ?? "")\(hidden)" },
        Rule(#"(?i)(auth[_-]?key|api[_-]?key|access[_-]?token|refresh[_-]?token|session[_-]?token|client[_-]?secret|secret|token|password|passwd|pwd)("?\s*[:=]\s*"?)([^"'\s,;&}\)]+)"#) {
            "\($0(1) ?? "")\($0(2) ?? "")\(hidden)"
        },
        Rule(#"(?i)[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#) { _ in "<email>" },
        Rule(#"(?i)([A-Za-z]:[\\/]+Users[\\/]+|/Users/|/home/)([^\\/\s"']+)"#) { "\($0(1) ?? "")<user>" },
        Rule(#"\b(?:\d{1,3}\.){3}\d{1,3}\b"#) { _ in "<ip>" },
        Rule(#"(/)([A-Za-z0-9_+=\-]{12,})"#) { "\($0(1) ?? "")\(hidden)" },
        Rule(#"[A-Za-z0-9+/]{32,}={0,2}"#) { _ in hidden },
        Rule(#"[A-Za-z0-9_\-]{20,}"#) { _ in hidden },
    ]

    public static func scrub(_ text: String) -> String { rules.reduce(text) { $1.apply($0) } }
}
