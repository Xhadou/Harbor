import HarborKit
import SwiftUI

/// One shade per part, the same wherever the part is shown and in every Harbor app; told apart also by eyes that see fewer colours.
enum UsageShade {
    static let downloads = Color(hex: 0xC66F43), films = Color(hex: 0x5488CA), pictures = Color(hex: 0x4CB091), lists = Color(hex: 0xA85EA2)
    static let trailers = Color(hex: 0xB9A3DB), live = Color(hex: 0xA8465F), settings = Color(hex: 0x6A6A6E)
}

struct RingPart: Identifiable, Equatable {
    let id: String
    let name: String
    let bytes: Int64
    let shade: Color
    /// Not chosen: still there, paler.
    var pale = false
}

/// Where each part of a ring lies, as shares of the way round.
struct RingArc: Equatable {
    var start = 0.0, length = 0.0

    /// Between two parts; and the least one is drawn as, or it couldn't be seen.
    static let gap = 0.01, least = 0.008

    static func of(_ amounts: [Int64]) -> [RingArc] {
        let all = amounts.map { Double(max(0, $0)) }, count = all.count { $0 > 0 }, total = all.reduce(0, +)
        guard count > 1 else { return all.map { RingArc(length: $0 > 0 ? 1 : 0) } }
        let room = 1 - Double(count) * gap
        let small = all.map { $0 > 0 && $0 / total * room < least }
        let taken = Double(small.count { $0 }) * least, rest = zip(all, small).reduce(0) { $0 + ($1.1 ? 0 : $1.0) }
        var at = 0.0
        return zip(all, small).map { n, small in
            guard n > 0 else { return RingArc(start: at) }
            let arc = RingArc(start: at, length: small ? least : n / rest * (room - taken))
            at += arc.length + gap
            return arc
        }
    }
}

/// How much everything takes together, and what it is made of. Read out as one sentence.
struct UsageRing: View {
    let name: String
    let parts: [RingPart]
    /// Nil until it is known.
    let total: Int64?
    var under: String?
    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    nonisolated static let size: CGFloat = 232, width: CGFloat = 18

    var body: some View {
        let arcs = RingArc.of(parts.map(\.bytes))
        ZStack {
            Circle().inset(by: Self.width / 2).stroke(Theme.ink.opacity(0.07), lineWidth: Self.width)
            ZStack {
                ForEach(Array(parts.enumerated()), id: \.element.id) { i, p in
                    ArcShape(start: drawn ? arcs[i].start : 0, length: drawn ? arcs[i].length : 0)
                        .stroke(p.shade, lineWidth: Self.width)
                        .opacity(arcs[i].length == 0 ? 0 : p.pale ? 0.28 : 1)
                }
            }
            // Without movement the old ring fades into the new one.
            .id(reduceMotion ? parts.map(\.bytes) : [])
            .transition(.opacity)
            VStack(spacing: 4) {
                Text(total.map(sizeWords) ?? " ").font(.system(size: 30, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ink)
                    .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(total ?? 0)))
                    .lineLimit(1).minimumScaleFactor(0.6)
                if let under {
                    Text(under).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center)
                        .contentTransition(.opacity).lineLimit(2).minimumScaleFactor(0.8).transition(.opacity)
                }
            }
            .padding(.horizontal, 34)
        }
        .frame(width: Self.size, height: Self.size)
        // Where it moves, its numbers move with it.
        .geometryGroup()
        .animation(Motion.pick(Motion.screen, reduce: reduceMotion), value: parts)
        .animation(Motion.pick(Motion.screen, reduce: reduceMotion), value: total)
        .animation(Motion.pick(Motion.screen, reduce: reduceMotion), value: under)
        .onAppear { withAnimation(Motion.pick(Motion.screen, reduce: reduceMotion)) { drawn = true } }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(sentence)
    }

    private var sentence: String {
        guard let total else { return name }
        return (["\(name): \(sizeWords(total))"] + parts.filter { $0.bytes > 0 }.map { "\($0.name) \(sizeWords($0.bytes))" } + [under].compactMap(\.self)).joined(separator: ", ")
    }
}

/// From the top, clockwise, in Arabic too.
private struct ArcShape: Shape {
    var layoutDirectionBehavior: LayoutDirectionBehavior { .fixed }
    var start: Double
    var length: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { .init(start, length) }
        set { (start, length) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        Path { p in
            guard length > 0 else { return }
            p.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: (min(rect.width, rect.height) - UsageRing.width) / 2,
                     startAngle: .degrees(start * 360 - 90), endAngle: .degrees((start + length) * 360 - 90), clockwise: false)
        }
    }
}

/// A size in the app's language: decimal, as disks and mobile plans count, and no finer than it is worth reading
/// ("8.4 GB", "630 MB").
func sizeWords(_ bytes: Int64) -> String {
    let language = Locale(identifier: Words.current.language)
    // The system's own word for none is "Zero kB".
    guard bytes > 0 else { return Int64(0).formatted(.byteCount(style: .file, allowedUnits: .mb, spellsOutZero: false).locale(language)) }
    let step: Int64 = bytes < 10_000_000 ? bytes < 1_000_000 ? 1 : 100_000 : bytes < 1_000_000_000 ? 1_000_000 : bytes < 100_000_000_000 ? 100_000_000 : bytes < 1_000_000_000_000 ? 1_000_000_000 : 100_000_000_000
    return ((bytes + step / 2) / step * step).formatted(.byteCount(style: .file).locale(language))
}

/// Several facts on one line, each kept to itself: beside "4K", Arabic would take the "8.4" of "8.4 GB" away.
/// And kept apart they no longer say which way the line runs, so it is said for them.
func facts(_ all: [String?], in language: String = Words.current.language) -> String {
    let line = all.compactMap { $0.flatMap { $0.isEmpty ? nil : "\u{2068}\($0)\u{2069}" } }.joined(separator: " · ")
    return language == "ar" && !line.isEmpty ? "\u{200F}" + line : line
}

/// The ring with its list beside it, or over it where the window leaves the list no room.
struct RingLayout: Layout {
    var gap: CGFloat = 40, below: CGFloat = 26
    /// The least a list needs.
    var least: CGFloat = 270

    private func beside(_ width: CGFloat) -> Bool { width - UsageRing.size - gap >= least }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? UsageRing.size + gap + least
        let ring = subviews[0].sizeThatFits(.unspecified)
        if beside(width) { return CGSize(width: width, height: max(ring.height, subviews[1].sizeThatFits(.init(width: width - ring.width - gap, height: nil)).height)) }
        return CGSize(width: width, height: ring.height + below + subviews[1].sizeThatFits(.init(width: width, height: nil)).height)
    }

    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ring = subviews[0].sizeThatFits(.unspecified)
        if beside(b.width) {
            subviews[0].place(at: CGPoint(x: b.minX, y: b.midY), anchor: .leading, proposal: .init(ring))
            subviews[1].place(at: CGPoint(x: b.maxX, y: b.midY), anchor: .trailing, proposal: .init(width: b.width - ring.width - gap, height: nil))
        } else {
            subviews[0].place(at: CGPoint(x: b.midX, y: b.minY), anchor: .top, proposal: .init(ring))
            subviews[1].place(at: CGPoint(x: b.minX, y: b.minY + ring.height + below), proposal: .init(width: b.width, height: nil))
        }
    }
}

/// Unrolls from under the line above it, and rolls up again while what is below comes back.
struct Unroll: ViewModifier, Animatable {
    var share: Double
    nonisolated var animatableData: Double { get { share } set { share = newValue } }

    func body(content: Content) -> some View { content.opacity(share).clipShape(Top(share: share)) }

    private struct Top: Shape {
        let share: Double
        // Drawn, not laid out: what leaves keeps the size it had.
        func path(in r: CGRect) -> Path { Path(CGRect(x: r.minX - 20, y: r.minY, width: r.width + 40, height: r.height * share)) }
    }
}

extension AnyTransition {
    @MainActor static func unroll(reduce: Bool) -> AnyTransition { reduce ? .opacity : .modifier(active: Unroll(share: 0), identity: Unroll(share: 1)) }
}
