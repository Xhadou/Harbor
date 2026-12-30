import Foundation

/// What Harbor fetched and sent, by day, network, kind and title. It stays on this device. The Android and Windows apps
/// keep the same book (UsageBook.kt, usage/book.ts) and answer the same examples (Fixtures/usage.json).
public struct UsageBook: Codable, Equatable, Sendable {
    public enum Network: String, Codable, Sendable { case wifi, mobile }
    public enum Kind: String, Codable, CaseIterable, Sendable { case film, download, trailer, live, other }
    public enum Period: String, CaseIterable, Sendable { case today, month, all }

    /// One sum. `day` is "2026-12-30", or "2026-12" once a year has gone by.
    public struct Line: Codable, Equatable, Sendable {
        public var day: String
        public var network: Network
        public var kind: Kind
        public var title: String?
        /// Whose watching it was: nobody else is shown the title.
        public var profile: String?
        public var quality: String?
        public var received: Int64
        public var sent: Int64
        /// How long of it was played.
        public var seconds: Double

        public init(day: String, network: Network, kind: Kind, title: String? = nil, profile: String? = nil, quality: String? = nil, received: Int64 = 0, sent: Int64 = 0, seconds: Double = 0) {
            self.day = day; self.network = network; self.kind = kind; self.title = title; self.profile = profile
            self.quality = quality; self.received = received; self.sent = sent; self.seconds = seconds
        }

        fileprivate func joins(_ o: Line) -> Bool {
            day == o.day && network == o.network && kind == o.kind && title == o.title && profile == o.profile && quality == o.quality
        }
    }

    public struct Title: Codable, Equatable, Sendable {
        public var name: String
        public var poster: String?
        public init(name: String, poster: String? = nil) { self.name = name; self.poster = poster }
    }

    public struct Sum: Equatable, Sendable {
        public var received: Int64 = 0, sent: Int64 = 0, wifi: Int64 = 0, mobile: Int64 = 0
        public var kinds: [Kind: Int64] = [:]
        public var total: Int64 { received + sent }
    }

    public struct TitleUse: Equatable, Sendable, Identifiable {
        public let id: String
        public let name: String
        public let poster: String?
        /// Of what cost the most.
        public let quality: String?
        public let total: Int64
        /// Nil until enough was played to say.
        public let perHour: Int64?
    }

    /// The day counting began.
    public private(set) var since: String
    public private(set) var lines: [Line] = []
    public private(set) var titles: [String: Title] = [:]
    /// The month in which the viewer was told that the limit is near, and that it is reached.
    public var toldNear: String?
    public var toldOver: String?

    public init(since: String) { self.since = since }

    // MARK: Writing

    public mutating func add(_ line: Line, named: Title? = nil) {
        guard line.received > 0 || line.sent > 0 || line.seconds > 0 else { return }
        if let i = lines.lastIndex(where: { $0.joins(line) }) {
            lines[i].received += line.received; lines[i].sent += line.sent; lines[i].seconds += line.seconds
        } else {
            lines.append(line)
        }
        if let t = line.title, let named { titles[t] = named }
    }

    /// Days of more than a year ago become months.
    public mutating func fold(today: String) {
        let edge = Self.yearBefore(today)
        guard lines.contains(where: { $0.day.count == 10 && $0.day < edge }) else { return }
        let all = lines
        lines = []
        for var l in all {
            if l.day.count == 10, l.day < edge { l.day = String(l.day.prefix(7)) }
            add(l)
        }
    }

    public mutating func reset(today: String) { self = UsageBook(since: today) }

    /// A profile that is gone leaves its sums, without whose they were or of what.
    public mutating func forget(profile: String) {
        let all = lines
        lines = []
        for var l in all {
            if l.profile == profile { l.profile = nil; l.title = nil; l.quality = nil }
            add(l)
        }
        let left = Set(lines.compactMap(\.title))
        titles = titles.filter { left.contains($0.key) }
    }

    // MARK: Reading

    public func sum(_ period: Period, today: String) -> Sum {
        lines.reduce(into: Sum()) { s, l in
            guard Self.falls(l.day, in: period, today: today) else { return }
            let n = l.received + l.sent
            s.received += l.received; s.sent += l.sent
            if l.network == .mobile { s.mobile += n } else { s.wifi += n }
            if n > 0 { s.kinds[l.kind, default: 0] += n }
        }
    }

    /// What cost the most first, of this profile only.
    public func titles(_ period: Period, today: String, profile: String) -> [TitleUse] {
        var of: [String: [Line]] = [:]
        for l in lines where l.profile == profile && Self.falls(l.day, in: period, today: today) { if let t = l.title { of[t, default: []].append(l) } }
        return of.compactMap { id, all -> TitleUse? in
            let total = all.reduce(0) { $0 + $1.received + $1.sent }
            guard total > 0, let t = titles[id] else { return nil }
            var qualities: [String: Int64] = [:]
            for l in all { if let q = l.quality { qualities[q, default: 0] += l.received + l.sent } }
            let played = all.filter { $0.kind == .film }
            let seconds = played.reduce(0) { $0 + $1.seconds }
            let fetched = played.reduce(0) { $0 + $1.received }
            return TitleUse(id: id, name: t.name, poster: t.poster, quality: qualities.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key, total: total,
                            perHour: seconds >= 300 && fetched > 0 ? Int64((Double(fetched) * 3600 / seconds).rounded()) : nil)
        }
        .sorted { ($1.total, $0.id) < ($0.total, $1.id) }
    }

    // MARK: Days

    public static func day(_ date: Date, _ zone: TimeZone = .current) -> String {
        var c = Calendar(identifier: .gregorian); c.timeZone = zone
        let p = c.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }

    static func falls(_ day: String, in period: Period, today: String) -> Bool {
        switch period {
        case .today: day == today
        case .month: day.prefix(7) == today.prefix(7)
        case .all: true
        }
    }

    static func yearBefore(_ day: String) -> String { (Int(day.prefix(4)).map { String(format: "%04d", $0 - 1) } ?? "0000") + day.dropFirst(4) }
}

/// How much may come over the mobile network in a month.
public struct MobileLimit: Equatable, Sendable {
    public enum Then: String, CaseIterable, Sendable { case ask, smaller }
    public enum State: String, Sendable { case off, fine, near, over }

    /// As the phones write sizes: a gigabyte is a thousand million bytes.
    public var gigabytes: Int?
    public var then: Then

    public init(gigabytes: Int?, then: Then = .ask) { self.gigabytes = gigabytes; self.then = then }

    public func state(_ used: Int64) -> State {
        guard let gigabytes, gigabytes > 0 else { return .off }
        let limit = Int64(gigabytes) * 1_000_000_000
        return used >= limit ? .over : used * 5 >= limit * 4 ? .near : .fine
    }
}
