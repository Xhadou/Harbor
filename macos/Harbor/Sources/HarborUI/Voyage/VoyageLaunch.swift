import HarborKit
import SwiftUI

/// The posters fly together, board the boat, and it leaves (voyage-launch.tsx). Over the whole window;
/// a press or a key goes past it.
struct VoyageLaunchLayer: View {
    let desk: VoyageDesk

    var body: some View {
        ZStack {
            if let on = desk.launch { VoyageLaunch(passengers: on, end: desk.left).transition(.opacity) }
        }
        .ignoresSafeArea()
    }
}

private struct VoyageLaunch: View {
    let passengers: [VoyageDesk.Passenger]
    let end: () -> Void
    @State private var film: BoatFilm?
    @State private var pictures: [CGImage] = []
    @State private var gathered = false
    @State private var aboard = false
    @State private var left: Date?
    @State private var ended = false
    @State private var size = CGSize.zero
    @FocusState private var focused: Bool

    private static let boarding = 3

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                Theme.canvas
                if let film, let left {
                    TimelineView(.animation(minimumInterval: 1 / film.rate)) { t in
                        let f = t.date.timeIntervalSince(left) * film.rate
                        Canvas { context, size in
                            film.draw(min(max(f, 0), film.frames - 0.01), in: &context, size: size, posters: pictures.map { context.resolve(Image(decorative: $0, scale: 1)) })
                        }
                    }
                    // It begins as the posters stand, which fade over it.
                    .transition(.identity)
                }
                if left == nil { fleet(size).transition(.opacity) }
                Text(tr("Click anywhere to skip")).font(Typeface.small.weight(.medium)).foregroundStyle(Theme.inkSubtle)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 32)
            }
            // Places are the window's own, whichever way its words run.
            .environment(\.layoutDirection, .leftToRight)
            .onChange(of: size, initial: true) { _, s in self.size = s }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: finish)
        .focusable().focusEffectDisabled().focused($focused)
        .onKeyPress(phases: .down) { _ in finish(); return .handled }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Skip the launch")).accessibilityAddTraits(.isButton).accessibilityAction { finish() }
        .onAppear { focused = true }
        .task { await sail() }
    }

    private func finish() {
        guard !ended else { return }
        ended = true
        end()
    }

    private func sail() async {
        guard let boat = BoatFilm.load(), boat.posters(at: 0).count == Self.boarding else { return finish() }
        film = boat
        let first = passengers.prefix(Self.boarding)
        // Drawn from what is on the page already, so nothing is waited for.
        var got: [CGImage] = []
        for p in first { if let url = p.poster, let i = await ImageCache.shared.image(url, pixels: ImageCache.bucket(440)) { got.append(i) } }
        pictures = got
        func pause(_ s: Double) async -> Bool { (try? await Task.sleep(for: .seconds(s))) != nil && !ended }
        guard await pause(0.12) else { return }
        gathered = true
        guard await pause(0.52 + 0.018 * Double(passengers.count - 1) + 0.02) else { return }
        aboard = true
        guard await pause(0.82 + 0.07 * Double(first.count - 1) + 0.14) else { return }
        withAnimation(.easeInOut(duration: 0.24)) { left = Date() }
        guard await pause(boat.frames / boat.rate) else { return }
        finish()
    }

    /// All of them go to the middle; the first three on from there to their places in the boat.
    private func fleet(_ size: CGSize) -> some View {
        let w = min(128, size.width * 0.16), h = w * BoatFilm.poster.height / BoatFilm.poster.width, gap = min(18, size.width * 0.02), n = min(passengers.count, Self.boarding)
        let start = (size.width - CGFloat(n) * w - CGFloat(n - 1) * gap) / 2
        let seats = film.map { f in f.posters(at: 0).map { $0.applying(f.fit(size)) } } ?? []
        return ZStack(alignment: .topLeading) {
            ForEach(Array(passengers.enumerated()).reversed(), id: \.offset) { i, p in
                let middle = CGRect(x: start + CGFloat(i % n) * (w + gap), y: (size.height - h) / 2, width: w, height: h)
                CardPicture(p.poster, width: p.rect.width, height: p.rect.height, atOnce: true)
                    .modifier(Flight(from: p.rect, middle: middle, seat: i < n && seats.indices.contains(i) ? seats[i] : middle, stays: i < n, gather: gathered ? 1 : 0, board: aboard ? 1 : 0))
                    .animation(.easeInOut(duration: 0.52).delay(Double(i) * 0.018), value: gathered)
                    .animation(.easeInOut(duration: 0.82).delay(Double(i) * 0.07), value: aboard)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private struct Flight: ViewModifier, Animatable {
        let from: CGRect, middle: CGRect, seat: CGRect
        let stays: Bool
        var gather: Double
        var board: Double
        nonisolated var animatableData: AnimatablePair<Double, Double> { get { .init(gather, board) } set { (gather, board) = (newValue.first, newValue.second) } }

        func body(content: Content) -> some View {
            let r = rect
            content.frame(width: r.width, height: r.height).clipShape(.rect(cornerRadius: max(4, r.width * 0.06))).opacity(stays ? 1 : gather < 0.45 ? 1 - gather / 0.45 * 0.35 : 0.65 * (1 - (gather - 0.45) / 0.55))
                .offset(x: r.minX, y: r.minY)
        }

        private var rect: CGRect {
            func mix(_ a: CGRect, _ b: CGRect, _ t: Double) -> CGRect {
                CGRect(x: a.minX + (b.minX - a.minX) * t, y: a.minY + (b.minY - a.minY) * t, width: a.width + (b.width - a.width) * t, height: a.height + (b.height - a.height) * t)
            }
            guard board > 0 else { return mix(from, middle, gather) }
            let near = CGRect(x: seat.minX + (middle.minX - seat.minX) * 0.08, y: seat.minY - 10, width: seat.width * 1.025, height: seat.height * 1.015)
            return board < 0.72 ? mix(middle, near, board / 0.72) : mix(near, seat, (board - 0.72) / 0.28)
        }
    }
}
