import Foundation

/// What was left behind by a run that crashed (startup-crash.ts, crash_report.rs): written by the
/// watcher in CHarborCrash as the app went down, read once by the next start.
public struct CrashReport: Equatable, Sendable {
    public var version: String
    public var platform: String
    public var message: String?
    public var location: String?
    public var backtrace: String?

    public init(version: String, platform: String, message: String? = nil, location: String? = nil, backtrace: String? = nil) {
        self.version = version; self.platform = platform; self.message = message; self.location = location; self.backtrace = backtrace
    }

    static let most = 64 * 1024

    /// The file a crash is written to, in the folder it has to itself.
    public static func file(in support: URL) -> URL { support.appending(path: "crash-recovery/crash.txt") }

    /// The last run's, and never again: the file goes with the first reading.
    public static func take(from file: URL) -> CrashReport? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        let data = (try? handle.read(upToCount: most)) ?? nil
        try? handle.close()
        try? FileManager.default.removeItem(at: file)
        return data.flatMap { CrashReport(written: String(decoding: $0, as: UTF8.self)) }
    }

    /// `name: value` lines, then the calls the crash came out of.
    init?(written text: String) {
        var head: [String: String] = [:], calls: [Call] = []
        for line in text.split(whereSeparator: \.isNewline) {
            if let c = Call(line) { calls.append(c); continue }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if !value.isEmpty { head[String(line[..<colon])] = value }
        }
        guard let version = head["version"], let platform = head["platform"] else { return nil }
        self.version = LogPrivacy.scrub(version)
        self.platform = LogPrivacy.scrub(platform)
        message = [head["signal"].flatMap { Int32($0) }.map(Self.named), head["exception"].map(Self.exception)].compactMap(\.self).joined(separator: ": ").nilIfBlank
        // The first call of the app's own is where it went wrong; what is above it only ended the run.
        location = (calls.first { $0.image == head["image"] && !$0.isWatcher } ?? calls.first).map(\.what)
        backtrace = calls.isEmpty ? nil : calls.map(\.text).joined(separator: "\n")
    }

    /// `NSInvalidArgumentException: why`; the name alone is long enough to be taken for a key.
    private static func exception(_ text: String) -> String {
        guard let m = text.wholeMatch(of: /([A-Za-z]{1,60}): (.*)/) else { return LogPrivacy.scrub(text) }
        return "\(m.1): \(LogPrivacy.scrub(String(m.2)))"
    }

    static func named(_ signal: Int32) -> String {
        switch signal {
        case SIGILL: "Illegal instruction (SIGILL)"
        case SIGTRAP: "Fatal error (SIGTRAP)"
        case SIGABRT: "Aborted (SIGABRT)"
        case SIGFPE: "Arithmetic error (SIGFPE)"
        case SIGBUS: "Bad memory access (SIGBUS)"
        case SIGSEGV: "Bad memory access (SIGSEGV)"
        default: "Signal \(signal)"
        }
    }

    /// One line of `backtrace_symbols_fd`. Only what a program is made of is kept of it, so nothing
    /// a person typed or is signed in with can be in a report.
    private struct Call {
        let number: String, image: String, address: String, symbol: String, offset: String

        init?(_ line: Substring) {
            guard let m = line.wholeMatch(of: /(\d+)\s+(\S.*?)\s+(0x[0-9a-fA-F]+)\s+(.*?)\s\+\s(\d+)\s*/) else { return nil }
            number = String(m.1); address = String(m.3); offset = String(m.5)
            image = String(m.2).substringAfterLast("/")
            let name = String(m.4)
            symbol = name.wholeMatch(of: /0x[0-9a-fA-F]+|[\w$.:~<>()*&,\[\]\- ]+/) == nil ? "?" : name
        }

        var isWatcher: Bool { symbol.contains("harbor_crash") }
        var what: String { "\(image) \(symbol) + \(offset)" }
        var text: String { "\(number) \(image) \(address) \(symbol) + \(offset)" }
    }

    /// What the page shows of it under "Technical detail", and what a report carries (startupCrashToHarborError).
    public var detail: String {
        ["Version: \(version)", "Platform: \(platform)", message.map { "Message: \($0)" }, location.map { "Location: \($0)" }, backtrace.map { "Backtrace:\n\($0)" }]
            .compactMap(\.self).joined(separator: "\n")
    }
}
