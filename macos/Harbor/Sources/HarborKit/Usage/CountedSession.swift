import Foundation

/// A session's delegate that counts every request once it is over, as it really was: with its headers, each redirect,
/// and what a failed or stopped one had fetched by then. What came out of the cache costs nothing.
public final class CountedSession: NSObject, URLSessionTaskDelegate {
    private let kind: UsageBook.Kind
    private let meter: Meter

    public init(_ kind: UsageBook.Kind = .other, meter: Meter = .shared) { self.kind = kind; self.meter = meter }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        meter.count(metrics, of: task, as: kind)
    }

    /// `URLSession.shared` as far as anybody notices, and counted.
    public static let shared = URLSession.counted()
}

extension URLSession {
    public static func counted(_ configuration: URLSessionConfiguration = .default, as kind: UsageBook.Kind = .other, meter: Meter = .shared) -> URLSession {
        URLSession(configuration: configuration, delegate: CountedSession(kind, meter: meter), delegateQueue: nil)
    }
}

extension Meter {
    /// For a session with a delegate of its own, from its `didFinishCollecting`.
    public func count(_ metrics: URLSessionTaskMetrics, of task: URLSessionTask, as kind: UsageBook.Kind, for what: Use? = nil) {
        for t in metrics.transactionMetrics where t.resourceFetchType != .localCache && t.resourceFetchType != .serverPush {
            guard takes(t.request.url) else { continue }
            // A name at home (a NAS, say) is only known by where it led to; behind a proxy that is the proxy.
            if !home, !t.isProxyConnection, let a = t.remoteAddress, Self.isHome(a) { continue }
            // What the request itself weighs belongs to what it fetched.
            add(kind, received: t.countOfResponseHeaderBytesReceived + t.countOfResponseBodyBytesReceived + t.countOfRequestHeaderBytesSent + t.countOfRequestBodyBytesSent,
                mobile: t.isCellular, for: what)
        }
    }
}
