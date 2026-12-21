import AppKit
import QuartzCore

/// With HARBOR_TIMING set, says each second how many screen refreshes the main thread kept up with:
/// for measuring scrolling and transitions in the real app. Does nothing otherwise.
@MainActor
public final class FrameMeter: NSObject {
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var began: CFTimeInterval = 0
    private var frames = 0
    private var missed = 0
    private var worst = 0.0

    public func start(_ window: NSWindow?) {
        guard Timing.on, link == nil, let screen = window?.screen ?? NSScreen.main else { return }
        link = screen.displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        defer { last = now }
        guard last > 0 else { began = now; return }
        let gap = now - last
        frames += 1
        missed += max(0, Int((gap / link.duration).rounded()) - 1)
        worst = max(worst, gap)
        if gap > link.duration * 1.6 { Timing.mark(String(format: "late frame %.0f ms", gap * 1000)) }
        guard now - began >= 1 else { return }
        Timing.mark(String(format: "frames %d missed %d worst %.1f ms (of %.1f)", frames, missed, worst * 1000, link.duration * 1000))
        (began, frames, missed, worst) = (now, 0, 0, 0)
    }
}
