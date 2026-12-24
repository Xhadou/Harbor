import Foundation

/// What mpv said during the last film, on disk without anything private (log_privacy.rs start_log):
/// each player starts it over. Lines wait a little and are written together, far from the player.
public final class PlayerLog: @unchecked Sendable {
    /// Its name in the app's own folder, and in Downloads once it is asked for.
    public static let name = "harbor-mpv.log", exported = "harbor-mpv-log.txt"

    private static let queue = DispatchQueue(label: "harbor.player.log", qos: .utility)
    static let mostWaiting = 4000, mostWritten = 8 << 20

    /// A line worth reading while the film plays: what it is made of, and what went wrong.
    public struct Said: Sendable {
        public let time: Date
        public let level: String, from: String, text: String
    }
    static let mostSaid = 400
    private let said = Locked([Said]())

    private struct Waiting { var lines: [String] = []; var lost = 0; var asked = false }
    private let waiting = Locked(Waiting())
    // Touched only on `queue`.
    private var handle: FileHandle?
    private var written = 0

    public init(_ file: URL) {
        Self.queue.async { [self] in
            // Taken away, not emptied: a player that is just closing still writes to the old one.
            try? FileManager.default.removeItem(at: file)
            guard FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { return }
            handle = try? FileHandle(forWritingTo: file)
        }
    }

    public func add(level: String, from: String, _ text: String) {
        if Self.says(level, at: "info") {
            let line = Said(time: Date(), level: level, from: from, text: text)
            said.withLock { if $0.count >= Self.mostSaid { $0.removeFirst(Self.mostSaid / 4) }; $0.append(line) }
        }
        let first = waiting.withLock { w in
            if w.lines.count < Self.mostWaiting { w.lines.append("[\(from)] \(level): \(text)") } else { w.lost += 1 }
            defer { w.asked = true }
            return !w.asked
        }
        if first { Self.queue.asyncAfter(deadline: .now() + 2) { self.write() } }
    }

    /// What was said since the film began, for the console that is opened later.
    public var heard: [Said] { said.withLock { $0 } }

    private func write() {
        let (lines, lost) = waiting.withLock { w in
            defer { w = Waiting() }
            return (w.lines, w.lost)
        }
        guard let handle, written < Self.mostWritten, !lines.isEmpty else { return }
        var text = LogPrivacy.scrub(lines.joined(separator: "\n")) + "\n"
        if lost > 0 { text += "(\(lost) lines left out)\n" }
        let data = Data(text.utf8)
        written += data.count
        try? handle.write(contentsOf: data)
    }

    /// What is on disk with what still waits, cleaned once more; nil when nothing was played yet.
    public static func text(of file: URL, latest: PlayerLog? = nil) async -> String? {
        await withCheckedContinuation { done in
            queue.async {
                latest?.write()
                done.resume(returning: (try? Data(contentsOf: file)).map { LogPrivacy.scrub(String(decoding: $0, as: UTF8.self)) }?.nilIfBlank)
            }
        }
    }

    // mpv's levels, the quietest first.
    private static let levels = ["no", "fatal", "error", "warn", "info", "status", "v", "debug", "trace"]
    public static func says(_ level: String, at wanted: String) -> Bool { (levels.firstIndex(of: level) ?? 9) <= (levels.firstIndex(of: wanted) ?? 0) }
}
