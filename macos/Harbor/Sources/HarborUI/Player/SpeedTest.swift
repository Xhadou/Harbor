import AppKit
import HarborKit
import Observation
import SwiftUI

/// A short download test against Cloudflare (speed-test.tsx), so the cap beside it can match the line.
@MainActor
@Observable
final class SpeedTest {
    enum State: Equatable { case idle, running(Double?), over(SpeedMeter.Result) }
    private(set) var state = State.idle
    private(set) var restsUntil = Date.distantPast

    func run() {
        if case .running = state { return }
        guard Date() >= restsUntil else { return }
        state = .running(nil)
        Task {
            let result = await Self.measure { mbps in Task { @MainActor in if case .running = self.state { self.state = .running(mbps) } } }
            withAnimation(Motion.quick) { state = .over(result) }
            restsUntil = Date().addingTimeInterval(SpeedMeter.rest(after: result))
        }
    }

    private static func measure(_ live: @escaping @Sendable (Double) -> Void) async -> SpeedMeter.Result {
        let standIn = HarborEnvironment.current["HARBOR_DEV_OUTSIDE"].flatMap { $0.isEmpty ? nil : $0 }
        let address = standIn.map { $0 + "/" + SpeedMeter.address.replacing("https://", with: "") } ?? SpeedMeter.address
        let count = SpeedCount()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpMaximumConnectionsPerHost = SpeedMeter.streams
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: configuration, delegate: count, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        @Sendable func next() { if let url = URL(string: address + "&n=\(Double.random(in: 0..<1))") { session.dataTask(with: url).resume() } }
        await count.setNext(next)
        for _ in 0..<SpeedMeter.streams { next() }
        while true {
            try? await Task.sleep(for: .milliseconds(250))
            let (over, now) = count.look()
            if let now { live(now) }
            if over { return count.result }
        }
    }
}

/// Adds up what arrives, on whatever thread it does.
private final class SpeedCount: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let start = ContinuousClock.now
    private var meter = SpeedMeter()
    private var next: (@Sendable () -> Void)?

    private var at: Double { let d = ContinuousClock.now - start; return Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18 }

    func setNext(_ n: @escaping @Sendable () -> Void) async { lock.withLock { next = n } }
    func look() -> (over: Bool, now: Double?) { lock.withLock { (meter.isOver(at: at), meter.now(at: at)) } }
    var result: SpeedMeter.Result { lock.withLock { meter.result } }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            lock.withLock { meter.refused(status) }
            return completionHandler(.cancel)
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) { lock.withLock { meter.add(data.count, at: at) } }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) { Meter.shared.count(metrics, of: task, as: .other) }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let go = lock.withLock { () -> (@Sendable () -> Void)? in
            if error != nil { meter.refused(nil) }
            return meter.isOver(at: at) ? nil : next
        }
        go?()
    }
}

struct SpeedTestPart: View {
    @State private var test = SpeedTest()
    @State private var about = false

    var body: some View {
        SettingLines {
            SettingLine(id: "speedTest", title: tr("Measure this connection"),
                        desc: tr("Runs a short download test against Cloudflare and shows the result here, so you can pick a cap that matches your real line."), press: { test.run() }) {
                TimelineView(.periodic(from: .now, by: 0.5)) { t in
                    let wait = Int(test.restsUntil.timeIntervalSince(t.date).rounded(.up))
                    HStack(spacing: 10) {
                        switch test.state {
                        case .idle: EmptyView()
                        case .running(let mbps):
                            ProgressView().controlSize(.small).tint(Theme.ink)
                            Text(mbps.map(SpeedMeter.text) ?? tr("Warming up…")).font(.system(size: 13, weight: .semibold).monospacedDigit()).foregroundStyle(Theme.ink).contentTransition(.numericText())
                        case .over(.speed(let mbps)):
                            Text(SpeedMeter.text(mbps)).font(.system(size: 15, weight: .semibold).monospacedDigit()).foregroundStyle(Theme.ink)
                            SettingIcon(symbol: "info.circle", label: tr("Help")) { about = true }
                                .panelPopover(isPresented: $about) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(tr("Harbor opens 4 parallel requests to speed.cloudflare.com, discards the first 1.2 seconds so TCP slow-start does not tank the result, then measures until it has 150 MB or 8 seconds of steady transfer."))
                                        Text(tr("Cloudflare is a single origin, so on a very fast line this can read lower than a multi-server test. Uses up to 150 MB, with a 90 second cooldown.")).foregroundStyle(Theme.inkMuted)
                                    }
                                    .font(.system(size: 13)).frame(width: 320, alignment: .leading).fixedSize(horizontal: false, vertical: true).padding(16)
                                }
                        case .over(.failed(let why)):
                            Text(Self.words(why)).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.trailing).frame(maxWidth: 240, alignment: .trailing)
                        }
                        if !isRunning {
                            Button(wait > 0 ? "\(wait)s" : label) { test.run() }.buttonStyle(.setting).disabled(wait > 0)
                                .accessibilityLabel(wait > 0 ? tr("Wait {seconds}s", ["seconds": wait]) : label)
                        }
                    }
                    .animation(Motion.quick, value: test.state)
                }
            }
        }
    }

    private var isRunning: Bool { if case .running = test.state { true } else { false } }
    private var label: String {
        switch test.state {
        case .over(.speed): tr("Re-test")
        case .over(.failed): tr("Retry")
        default: tr("Run speed test")
        }
    }

    private static func words(_ f: SpeedMeter.Fault) -> String {
        switch f {
        case .limited: tr("Cloudflare rate limited this test. Try again in a few minutes.")
        case .network: tr("Could not reach speed.cloudflare.com.")
        case .tooLittle: tr("Not enough data transferred to measure reliably.")
        }
    }
}
