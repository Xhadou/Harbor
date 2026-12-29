import Foundation

/// A report to Harbor's service (bug-report.ts): the form in Settings, or a crash. All of it goes
/// through `LogPrivacy` first but the contact details, which are sent as they were given to be.
public struct BugReport: Sendable {
    public enum Severity: String, CaseIterable, Sendable { case low, normal, high, critical }

    public var summary = ""
    public var severity = Severity.normal
    public var steps = ""
    public var expected = ""
    public var actual = ""
    public var name = ""
    public var github = ""
    public var contact = ""
    public var credit = true

    public init() {}

    /// The summary needs this many letters.
    public static let shortest = 6
    public var ready: Bool { summary.trimmingCharacters(in: .whitespacesAndNewlines).count >= Self.shortest }

    /// What the app says of itself beside a report.
    public struct Diagnostics: Equatable, Sendable {
        public struct Flags: Equatable, Sendable {
            public var region = ""
            public var hasTmdb = false, hasRpdb = false, hasTrakt = false, hasStremio = false
            public var debridCount = 0
            /// Nil when the list couldn't be read.
            public var addonCount: Int?
            public var iptvCount = 0
            public init() {}
        }

        public struct Problem: Equatable, Sendable {
            public var at: Int
            public var text: String
            public var from: String?
            public init(at: Int, text: String, from: String?) { self.at = at; self.text = String(LogPrivacy.scrub(text).prefix(600)); self.from = from }
        }

        public var version: String
        public var osVersion: String
        public var window: String
        public var locale: String
        public var flags = Flags()
        /// The player's own version; nil when there is none.
        public var player: String?
        public var problems: [Problem] = []

        public init(version: String, osVersion: String, window: String, locale: String) {
            self.version = version; self.osVersion = osVersion; self.window = window; self.locale = locale
        }

        public static let os = "macOS"
        public var agent: String { "Harbor/\(version) (Macintosh; macOS \(osVersion))" }

        var problemsJSON: JSON {
            .array(problems.suffix(20).map { p in
                var o = JSON.Object([("ts", JSON(p.at)), ("msg", .string(p.text))])
                if let f = p.from { o["src"] = .string(f) }
                return .object(o)
            })
        }
    }

    // MARK: What goes over

    func fields(_ d: Diagnostics) -> [(String, String)] {
        func plain(_ s: String) -> String { LogPrivacy.scrub(s.trimmingCharacters(in: .whitespacesAndNewlines)) }
        func given(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        let f = d.flags
        let about: JSON = .object(JSON.Object([
            ("flags", .object(JSON.Object([
                ("playerEngine", "mpv"), ("region", .string(f.region)), ("hasTmdb", .bool(f.hasTmdb)), ("hasRpdb", .bool(f.hasRpdb)), ("hasTrakt", .bool(f.hasTrakt)),
                ("hasStremio", .bool(f.hasStremio)), ("debridCount", JSON(f.debridCount)), ("addonCount", f.addonCount.map { JSON($0) } ?? .null), ("iptvCount", JSON(f.iptvCount)),
            ]))),
            ("mpvProbe", .object(JSON.Object([("available", .bool(d.player != nil)), ("version", d.player.map(JSON.string) ?? .null), ("error", .null)]))),
            ("recentErrors", d.problemsJSON),
        ]))
        return [
            ("summary", plain(summary)), ("severity", severity.rawValue), ("steps", plain(steps)), ("expected", plain(expected)), ("actual", plain(actual)),
            ("reporter_name", given(name)), ("reporter_github", String(given(github).trimmingPrefix("@"))), ("reporter_contact", given(contact)), ("consent_credit", credit ? "1" : "0"),
        ] + Self.about(d) + [("diagnostics", about.serialized)]
    }

    private static func about(_ d: Diagnostics) -> [(String, String)] {
        [("app_version", d.version), ("os", Diagnostics.os), ("os_version", d.osVersion), ("ua", d.agent), ("viewport", d.window), ("locale", d.locale)]
    }

    /// The crash the last run ended in (submitErrorReport). `title` and `message` are the page's words.
    static func fields(_ crash: CrashReport, title: String, message: String, _ d: Diagnostics) -> [(String, String)] {
        let about: JSON = .object(JSON.Object([
            ("source", "auto-error-report"), ("code", "NativePanic"), ("title", .string(title)), ("detail", .string(crash.detail)), ("path", ""), ("recentErrors", d.problemsJSON),
        ]))
        return [
            ("summary", String("[NativePanic] \(title): \(crash.message ?? message)".prefix(240))), ("severity", "high"), ("steps", ""), ("expected", ""), ("actual", message),
            ("reporter_name", ""), ("reporter_github", ""), ("reporter_contact", ""), ("consent_credit", "0"),
        ] + Self.about(d) + [("diagnostics", about.serialized)]
    }

    static func body(_ fields: [(String, String)], boundary: String) -> Data {
        Data((fields.map { "--\(boundary)\r\nContent-Disposition: form-data; name=\"\($0.0)\"\r\n\r\n\($0.1)\r\n" }.joined() + "--\(boundary)--\r\n").utf8)
    }

    // MARK: Sending

    public struct Refused: Error, Sendable { public let message: String }

    /// What the service calls it from now on.
    public func send(_ d: Diagnostics, to service: String, http: any HTTPClient = URLSessionHTTP()) async throws -> String {
        try await Self.post(fields(d), service, http)
    }

    public static func send(_ crash: CrashReport, title: String, message: String, _ d: Diagnostics, to service: String, http: any HTTPClient = URLSessionHTTP()) async throws -> String {
        try await post(fields(crash, title: title, message: message, d), service, http)
    }

    private static func post(_ fields: [(String, String)], _ service: String, _ http: any HTTPClient) async throws -> String {
        let boundary = "harbor-\(UUID().uuidString)"
        let answer: HTTPResponse
        do {
            answer = try await http.send(HTTPRequest("POST", "\(service)/v1/reports", headers: ["Content-Type": "multipart/form-data; boundary=\(boundary)"], body: body(fields, boundary: boundary)))
        } catch { throw Refused(message: trKey("Couldn't reach Harbor. Check your connection and try again.")) }
        guard answer.ok, let id = answer.json?["id"]?.text else { throw Refused(message: answer.json?["error"]?.string ?? "HTTP \(answer.status)") }
        return id
    }
}
