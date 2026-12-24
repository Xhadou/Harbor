import Foundation

/// Stremio's own sign-in page, for accounts made with Facebook or Apple, and the request it sends
/// the browser back with (stremio-auth.ts, stremio_auth.rs).
public enum StremioReturn {
    public static let register = URL(string: "https://www.stremio.com/register")!

    public static func page(port: UInt16, path: String = "/cb") -> URL {
        var c = URLComponents(string: "https://www.stremio.com/login")!
        c.queryItems = [.init(name: "appName", value: "Harbor"), .init(name: "appCallback", value: "http://127.0.0.1:\(port)\(path)")]
        return c.url!
    }

    public enum Request: Equatable, Sendable {
        case key(String)
        /// It came back, but with nothing to sign in with.
        case empty
        /// Something else the browser asked for.
        case other
    }

    /// What the first line of an HTTP request brings.
    public static func read(_ head: String, path: String = "/cb") -> Request {
        let words = head.prefix { !$0.isNewline }.split(separator: " ")
        guard words.count >= 2, words[0] == "GET", let c = URLComponents(string: "http://127.0.0.1\(words[1])"), c.path == path else { return .other }
        for name in ["key", "authKey"] {
            if let v = c.queryItems?.first(where: { $0.name == name })?.value?.trimmingCharacters(in: .whitespaces), !v.isEmpty { return .key(v) }
        }
        return .empty
    }

    /// The page the browser is left on.
    public static func answer(_ r: Request) -> String {
        let words = switch r {
        case .key: "<h1>You're signed in</h1><p>You can close this tab and head back to Harbor.</p>"
        case .empty: "<p>No sign-in key came through. Return to Harbor and try again.</p>"
        case .other: ""
        }
        let style = "body{margin:0;height:100vh;display:flex;align-items:center;justify-content:center;font-family:system-ui,sans-serif;background:#0b0b0d;color:#f5f5f7}div{text-align:center;max-width:380px;padding:32px}h1{font-size:21px;margin:0 0 10px;font-weight:600}p{color:#a1a1a6;font-size:14px;line-height:1.55;margin:0}"
        let body = #"<!doctype html><html><head><meta charset="utf-8"><title>Harbor</title><style>\#(style)</style></head><body><div>\#(words)</div></body></html>"#
        return "HTTP/1.1 \(r == .other ? "404 Not Found" : "200 OK")\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n\(body)"
    }
}
