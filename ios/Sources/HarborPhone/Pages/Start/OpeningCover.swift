import SwiftUI

/// The name coming about over the first page, once per start. It begins with the bun iOS shows until then
/// (`UILaunchScreen`), and goes when the word stands and there is a page under it. Whoever came for something, by a
/// link, a notice or with a finger on the glass, doesn't wait for it.
@MainActor
@Observable
final class StartOpening {
    static let shared = StartOpening()
    private(set) var isOver = false
    private(set) var hurries = false

    func hurry() { hurries = true }
    func end() { isOver = true }
}

extension EnvironmentValues {
    /// The opening still covers the page. What comes up by itself, a keyboard or the look at a face, would stand over it.
    @Entry var isCovered = false
}

struct OpeningCover: UIViewRepresentable {
    /// There is a page under it.
    let ready: Bool
    let hurries: Bool
    let gone: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeUIView(context: Context) -> Cover { Cover(still: reduceMotion, gone: gone) }
    func updateUIView(_ v: Cover, context: Context) { v.ready = ready; if hurries { v.hurry() } }

    /// iOS moves all of it by itself: the app is at its busiest while it starts.
    final class Cover: UIView {
        /// Every picture of it, sixty to the second.
        struct Film: @unchecked Sendable {
            let body: [CGPath], cuts: [CGPath]
            static let made = Task.detached(priority: .userInitiated) { Film() }

            init() {
                let poses = (0...Int(LoafWord.stands * 60)).map { LoafWord.pose(at: Double($0) / 60) }
                body = poses.map { $0.body(Cover.place) }
                cuts = poses.map { $0.cuts(Cover.place) }
            }
        }

        /// As in the picture iOS starts with (phone-launch/export.mjs).
        nonisolated static let box = CGSize(width: 220, height: 70)
        nonisolated static let place: CGAffineTransform = {
            let by = box.width / LoafWord.wide
            return CGAffineTransform(translationX: 0, y: box.height / 2 + 53 * by).scaledBy(x: by, y: by)
        }()

        /// iOS fades its own picture away over the first one of these, and two buns would be seen.
        private static let handover = 0.25

        var ready = false { didSet { leave() } }
        let word = CALayer(), body = CAShapeLayer(), cuts = CAShapeLayer()
        private let still: Bool, gone: () -> Void
        private var began = false, stands = false, leaves = false

        init(still: Bool, gone: @escaping () -> Void) {
            self.still = still; self.gone = gone
            super.init(frame: .zero)
            _ = Film.made
            backgroundColor = .black
            word.bounds.size = Self.box
            body.fillColor = CGColor(srgbRed: 245 / 255, green: 245 / 255, blue: 247 / 255, alpha: 1)
            cuts.fillColor = CGColor(gray: 0, alpha: 1)
            body.path = LoafWord.pose(at: 0).body(Self.place)
            word.addSublayer(body); word.addSublayer(cuts)
            layer.addSublayer(word)
            addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(hurry)))
            NotificationCenter.default.addObserver(self, selector: #selector(begin), name: UIApplication.didBecomeActiveNotification, object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(left), name: UIApplication.didEnterBackgroundNotification, object: nil)
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            word.position = CGPoint(x: bounds.midX, y: bounds.midY)
            CATransaction.commit()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil, UIApplication.shared.applicationState == .active { begin() }
        }

        @objc private func begin() {
            guard !began else { return }
            began = true
            Task {
                let film = await Film.made.value
                show(film)
                try? await Task.sleep(for: .seconds(Self.handover + (still ? 1 : LoafWord.stands)))
                stands = true
                leave()
            }
        }

        private func show(_ film: Film) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            body.path = film.body.last
            cuts.path = film.cuts.last
            CATransaction.commit()
            guard !still else {
                let fade = CATransition()
                fade.type = .fade; fade.duration = 0.25
                return word.add(fade, forKey: kCATransition)
            }
            for (part, paths) in [(body, film.body), (cuts, film.cuts)] {
                let a = CAKeyframeAnimation(keyPath: "path")
                a.values = paths
                a.duration = LoafWord.stands
                a.beginTime = part.convertTime(CACurrentMediaTime(), from: nil) + Self.handover
                a.fillMode = .backwards
                part.add(a, forKey: "word")
            }
        }

        @objc func hurry() { stands = true; leave() }

        /// Overlap the two fades so the page emerges as the word recedes.
        private func leave() {
            guard ready, stands, !leaves else { return }
            leaves = true
            isUserInteractionEnabled = false
            let soft = CAMediaTimingFunction(name: .easeInEaseOut)
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.32)
            CATransaction.setAnimationTimingFunction(soft)
            word.opacity = 0
            if !still { word.transform = CATransform3DMakeScale(0.975, 0.975, 1) }
            CATransaction.commit()
            UIView.animate(withDuration: 0.54, delay: 0.08, options: .curveEaseInOut) { self.alpha = 0 } completion: { _ in self.gone() }
        }

        /// Nobody sees the rest of it.
        @objc private func left() { if began { gone() } }
    }
}
