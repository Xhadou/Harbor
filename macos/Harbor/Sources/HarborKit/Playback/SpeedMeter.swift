import Foundation

/// Counts a download test (speed-test-run.ts): the first moments don't count, as a line takes time
/// to come up to speed.
public struct SpeedMeter: Sendable {
    public static let address = "https://speed.cloudflare.com/__down?bytes=25000000"
    public static let streams = 4
    static let lasts = 8.0, warmUp = 1.2, budget = 150_000_000, shortest = 0.8, least = 4_000_000, window = 1.5

    public enum Fault: Sendable { case limited, network, tooLittle }
    public enum Result: Equatable, Sendable { case speed(Double), failed(Fault) }

    private var parts: [(at: Double, bytes: Int)] = []
    private var counted = 0
    private var first: Double?
    private var last = 0.0
    public private(set) var fault: Fault?

    public init() {}

    /// Bytes that arrived `at` seconds after the start.
    public mutating func add(_ bytes: Int, at: Double) {
        parts.append((at, bytes))
        parts.removeAll { $0.at < at - Self.window }
        guard at >= Self.warmUp else { return }
        if first == nil { first = at }
        last = at
        counted += bytes
    }

    public mutating func refused(_ status: Int?) { if fault == nil { fault = status == 429 || status == 503 ? .limited : .network } }

    public func isOver(at: Double) -> Bool { fault != nil || at >= Self.lasts || (counted >= Self.budget && span >= Self.shortest) }
    private var span: Double { first.map { last - $0 } ?? 0 }

    /// Megabits a second just now.
    public func now(at: Double) -> Double? {
        guard at >= Self.warmUp else { return nil }
        let recent = parts.filter { $0.at >= at - Self.window }
        guard let start = recent.first?.at, at - start > 0.2 else { return nil }
        return Double(recent.reduce(0) { $0 + $1.bytes }) * 8 / 1_000_000 / (at - start)
    }

    public var result: Result {
        if counted >= Self.least, span >= Self.shortest { return .speed(Double(counted) * 8 / 1_000_000 / span) }
        return .failed(fault ?? .tooLittle)
    }

    public static func text(_ mbps: Double) -> String {
        mbps >= 1000 ? String(format: "%.2f Gbps", mbps / 1000) : mbps >= 100 ? String(format: "%.0f Mbps", mbps) : String(format: "%.1f Mbps", mbps)
    }

    /// Before the next test may start.
    public static func rest(after r: Result) -> TimeInterval {
        switch r {
        case .speed: 90
        case .failed(.limited): 300
        case .failed: 0
        }
    }
}
