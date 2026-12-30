import Foundation
import Network
import Synchronization

/// Takes every number of what came and went, from any thread, and hands them on when asked. Adding only adds to a
/// number behind a lock, so it never holds up a film.
public final class Meter: Sendable {
    /// The film or show something was for, whose watching it was, and in which quality.
    public struct Use: Hashable, Sendable {
        public var id: String
        public var name: String
        public var poster: String?
        public var profile: String?
        public var quality: String?

        public init(id: String, name: String, poster: String? = nil, profile: String? = nil, quality: String? = nil) {
            self.id = id; self.name = name; self.poster = poster; self.profile = profile; self.quality = quality
        }
    }

    /// What a player's files are counted as (`Player.count(as:)`).
    public struct Label: Hashable, Sendable {
        public enum Source: Hashable, Sendable {
            /// By its address: over the internet it counts, from this device or from home it doesn't.
            case address
            /// The address is this device's own and stands for one outside.
            case proxy
            /// The torrent engine says itself what it fetched; here only the time played counts.
            case engine
        }

        public var kind: UsageBook.Kind
        public var use: Use?
        public var source: Source

        public init(_ kind: UsageBook.Kind, _ use: Use? = nil, source: Source = .address) { self.kind = kind; self.use = use; self.source = source }
    }

    private struct Key: Hashable { var day: String, mobile: Bool, kind: UsageBook.Kind, use: Use? }
    private struct Sum {
        var received: Int64 = 0, sent: Int64 = 0, seconds = 0.0
        mutating func add(_ r: Int64, _ s: Int64, _ t: Double) { received += r; sent += s; seconds += t }
    }
    private struct State {
        var sums: [Key: Sum] = [:]
        var mobile = false
        /// What each torrent had moved when it was last asked.
        var torrents: [String: (received: Int64, sent: Int64)] = [:]
        var day = "", from = Date.distantPast, until = Date.distantPast
    }

    public static let shared = Meter()
    private let state = Mutex(State())
    private let monitor = Mutex<NWPathMonitor?>(nil)
    private let now: @Sendable () -> Date
    let home: Bool

    /// `home`: this device's own addresses count too, which tests need for a server of their own.
    public init(home: Bool = false, now: @escaping @Sendable () -> Date = { Date() }) { self.home = home; self.now = now }

    /// Whether what comes at this moment comes over the mobile network.
    public var mobile: Bool {
        get { state.withLock { $0.mobile } }
        set { state.withLock { $0.mobile = newValue } }
    }

    /// Without `mobile` it counts for the network of this moment. `sent` is what peers were given, and nothing else.
    public func add(_ kind: UsageBook.Kind, received: Int64, sent: Int64 = 0, seconds: Double = 0, mobile: Bool? = nil, for what: Use? = nil) {
        guard received > 0 || sent > 0 || seconds > 0 else { return }
        let date = now()
        state.withLock { s in
            // The day is asked for once a minute, and at midnight.
            if date < s.from || date >= s.until {
                var c = Calendar(identifier: .gregorian); c.timeZone = .current
                let midnight = c.nextDate(after: date, matching: DateComponents(hour: 0, minute: 0, second: 0), matchingPolicy: .nextTime)
                s.day = UsageBook.day(date); s.from = date
                s.until = min(date.addingTimeInterval(60), midnight ?? .distantFuture)
            }
            s.sums[Key(day: s.day, mobile: mobile ?? s.mobile, kind: kind, use: what), default: Sum()].add(max(0, received), max(0, sent), max(0, seconds))
        }
    }

    /// A torrent's sums since the program started, as its engine tells them: what is new of them is counted.
    public func torrent(_ infoHash: String, received: Int64, sent: Int64, as label: Label) {
        let had = state.withLock { s in defer { s.torrents[infoHash] = (received, sent) }; return s.torrents[infoHash] ?? (0, 0) }
        add(label.kind, received: received - had.received, sent: sent - had.sent, for: label.use)
    }

    /// Everything since the last time.
    public func take() -> [(use: UsageBook.Line, named: UsageBook.Title?)] {
        let sums = state.withLock { s in defer { s.sums = [:] }; return s.sums }
        return sums.map { k, n in
            (UsageBook.Line(day: k.day, network: k.mobile ? .mobile : .wifi, kind: k.kind, title: k.use?.id, profile: k.use?.profile, quality: k.use?.quality,
                            received: n.received, sent: n.sent, seconds: n.seconds),
             k.use.map { UsageBook.Title(name: $0.name, poster: $0.poster) })
        }
        .sorted { ($0.0.day, $0.0.kind.rawValue, $0.0.title ?? "") < ($1.0.day, $1.0.kind.rawValue, $1.0.title ?? "") }
    }

    /// From now on it knows which network is in use. A Mac has no mobile network.
    public func watchNetwork() {
        #if os(iOS)
        #if DEBUG
        // The simulator has only the Mac's network; the same switch as the downloads' (DownloadNet).
        if let said = ProcessInfo.processInfo.environment["HARBOR_DEV_NET"] { return mobile = said == "mobile" }
        #endif
        monitor.withLock { m in
            guard m == nil else { return }
            let new = NWPathMonitor()
            new.pathUpdateHandler = { [weak self] path in self?.mobile = path.usesInterfaceType(.cellular) }
            new.start(queue: DispatchQueue(label: "harbor.usage.network"))
            m = new
        }
        #endif
    }

    // MARK: What counts

    /// Whether bytes from there come over the internet: not from this device, and not from the home network.
    public static func counts(_ url: URL?) -> Bool {
        guard let url, !url.isFileURL, var host = url.host(percentEncoded: false)?.lowercased(), !host.isEmpty else { return false }
        host = host.trimmingCharacters(in: ["[", "]", "."])
        if host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".local") { return false }
        // Plex names a server's address in its host: 192-168-1-5.<hash>.plex.direct.
        if host.hasSuffix(".plex.direct"), let first = host.split(separator: ".").first { return !isHome(first.replacing("-", with: ".")) }
        return !isHome(host)
    }

    /// The same, as this meter has it.
    public func takes(_ url: URL?) -> Bool { home || Self.counts(url) }

    /// An address of this device or of a private network; a name is none.
    static func isHome(_ address: some StringProtocol) -> Bool {
        guard let a = NetAddress(String(address.prefix { $0 != "%" })) else { return false }
        var b = a.bytes
        if !a.isV4 {
            if b.dropLast().allSatisfy({ $0 == 0 }), b[15] <= 1 { return true }
            if b[0] & 0xfe == 0xfc || (b[0] == 0xfe && b[1] & 0xc0 == 0x80) { return true }
            guard b.prefix(10).allSatisfy({ $0 == 0 }), b[10] == 0xff, b[11] == 0xff else { return false }
            b = Array(b.suffix(4))
        }
        return switch (b[0], b[1]) {
        case (0, _), (10, _), (127, _), (169, 254), (172, 16...31), (192, 168): true
        default: false
        }
    }
}
