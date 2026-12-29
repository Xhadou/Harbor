import Foundation

/// The playback console (console.ts): what a typed line asks of mpv. Only looking, setting and a few
/// harmless commands; the rest load or end things the player keeps track of itself.
public enum ConsoleLine: Hashable, Sendable {
    case clear, help
    case get(String)
    case set(String, String)
    case add(String, Double)
    case cycle(String)
    case command([String])

    static let commands: Set<String> = ["seek", "frame-step", "frame-back-step", "af", "vf", "ao-reload"]
    public static let examples = ["get video-codec", "set deband yes", "add contrast 5", "cycle deinterlace", "seek 30", "clear"]

    /// Splits on spaces, keeping quoted parts whole.
    static func words(_ line: String) -> [String] {
        line.matches(of: /"([^"]*)"|'([^']*)'|(\S+)/).map { m in String(m.1 ?? m.2 ?? m.3 ?? "") }
    }

    public init?(_ line: String) {
        let all = Self.words(line)
        guard let head = all.first else { return nil }
        let rest = Array(all.dropFirst())
        if rest.isEmpty {
            if head == "clear" { self = .clear; return }
            if head == "help" { self = .help; return }
            if let m = head.wholeMatch(of: /([\w\/-]+)=(.*)/) { self = .set(String(m.1), String(m.2)); return }
            if Self.commands.contains(head) { self = .command([head]); return }
            guard head.wholeMatch(of: /[\w\/-]+/) != nil else { return nil }
            self = .get(head)
            return
        }
        switch head {
        case "get" where rest.count == 1: self = .get(rest[0])
        case "set" where rest.count > 1: self = .set(rest[0], rest.dropFirst().joined(separator: " "))
        case "add":
            guard let by = rest.count > 1 ? Double(rest[1]) : 1, by.isFinite else { return nil }
            self = .add(rest[0], by)
        case "cycle": self = .cycle(rest[0])
        case _ where Self.commands.contains(head): self = .command(all)
        default: return nil
        }
    }
}

/// Text with every address, path of the viewer and key taken out, before it is shown or logged.
public func redacted(_ text: String) -> String {
    var t = text.replacing(/(?i)\b[a-z][a-z0-9+.\-]*:\/\/[^\s'"<>\])]+/.words, with: "[address]")
    t = t.replacing(/(?i)\bmagnet:\?[^\s'"]+/.words, with: "[address]")
    // Paths that name the viewer, and info hashes.
    t = t.replacing(/\/Users\/[^\/\s'"]+/, with: "~")
    t = t.replacing(/\b[0-9a-fA-F]{40}\b/.words, with: "[hash]")
    t = t.replacing(/(?i)\b(authorization|cookie|set-cookie|x-api-key|api-?key|token|password)\b\s*[:=]\s*[^\s,;]+(\s+[^\s,;]+)?/.words, with: { "\($0.1): [hidden]" })
    // Bare hosts and addresses, as in "Resolving host".
    t = t.replacing(/\b\d{1,3}(\.\d{1,3}){3}(:\d+)?\b/.words, with: "[address]")
    t = t.replacing(/(?i)\b(host|hostname|connect to|connecting to|resolving|resolve)\b(\s+(?:host|hostname))?[\s:'"]+[a-z0-9\-]+(\.[a-z0-9\-]+)+(:\d+)?/.words, with: { "\($0.1)\($0.2 ?? "") [address]" })
    return t
}
