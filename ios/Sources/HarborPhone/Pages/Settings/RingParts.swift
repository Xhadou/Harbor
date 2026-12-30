import HarborKit
import SwiftUI

/// The colours that tell a ring's parts apart, also for eyes that see fewer: one part has the same everywhere.
enum RingColours {
    static let films = Color(hex: 0x5488CA)
    static let downloads = Color(hex: 0xC66F43)
    static let trailers = Color(hex: 0xB9A3DB)
    static let pictures = Color(hex: 0x4CB091)
    static let lists = Color(hex: 0xA85EA2)
    static let live = Color(hex: 0xA8465F)
    static let settings = Color(hex: 0x6A6A6E)
}

/// One part of a ring. A ring is always given all of its parts, in one order, so that each can grow and shrink.
struct RingPart: Equatable {
    let colour: Color
    let amount: Int64
    /// It stands out.
    var on = true
}

/// What there is as a ring, with the whole of it in the middle; below it where the text is set large.
struct Ring: View {
    let parts: [RingPart]
    let total: String
    var under: String?
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var type
    @State private var grown = 0.0

    var body: some View {
        let all = Double(parts.reduce(0) { $0 + $1.amount }), large = type.isAccessibilitySize, still = app.reduceMotion
        VStack(spacing: 16) {
            RingShape(colours: parts.map(\.colour), shares: Many(parts.map { all > 0 ? Double($0.amount) / all : 0 }), lit: Many(parts.map { $0.on ? 1 : 0 }), grown: still ? 1 : grown)
                .opacity(still ? grown : 1).flipsForRightToLeftLayoutDirection(true)
                .frame(width: 208, height: 208)
                .overlay { if !large { words.padding(.horizontal, 34) } }
            if large { words }
        }
        .frame(maxWidth: .infinity)
        .animation(Motion.pick(Motion.screen, reduce: still), value: parts)
        .animation(Motion.pick(Motion.quick, reduce: still), value: total)
        .onAppear { withAnimation(Motion.pick(.smooth(duration: 0.8), reduce: still)) { grown = 1 } }
        .accessibilityElement(children: .ignore).accessibilityLabel([total, under].compactMap { $0?.nilIfBlank }.joined(separator: ", "))
    }

    private var words: some View {
        VStack(spacing: 2) {
            Text(total).font(.title.bold()).monospacedDigit().foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.6)
                .contentTransition(app.reduceMotion ? .opacity : .numericText())
            if let under { Text(under).font(.footnote).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center).contentTransition(.opacity).transition(.opacity) }
        }
    }
}

private struct RingShape: View, Animatable {
    let colours: [Color]
    var shares: Many
    var lit: Many
    var grown: Double

    nonisolated var animatableData: AnimatablePair<AnimatablePair<Many, Many>, Double> {
        get { .init(.init(shares, lit), grown) }
        set { (shares, lit, grown) = (newValue.first.first, newValue.first.second, newValue.second) }
    }

    private static let wide = 24.0, gap = 2.5
    /// The smallest part is still seen.
    private static let least = 0.012

    var body: some View {
        Canvas { context, size in
            let middle = CGPoint(x: size.width / 2, y: size.height / 2), radius = (min(size.width, size.height) - Self.wide) / 2
            func arc(_ colour: Color, from: Double, sweep: Double, wide: Double) {
                let line = Path { $0.addArc(center: middle, radius: radius, startAngle: .degrees(from), endAngle: .degrees(from + sweep), clockwise: false) }
                context.stroke(line, with: .color(colour), lineWidth: wide)
            }
            arc(.white.opacity(0.07), from: 0, sweep: 360, wide: Self.wide)
            let weights = shares.of.map { $0 > 0 ? max($0, min(Self.least, $0 * 1_000)) : 0 }, sum = weights.reduce(0, +)
            guard sum > 0 else { return }
            let gap = weights.count { $0 > 0 } > 1 ? Self.gap : 0
            var at = -90.0
            for (i, w) in weights.enumerated() where w > 0 && i < colours.count {
                let sweep = w / sum * 360 * min(max(grown, 0), 1), seen = i < lit.of.count ? min(max(lit.of[i], 0), 1) : 1
                if sweep > gap { arc(colours[i].opacity(0.5 + 0.5 * seen), from: at + gap / 2, sweep: sweep - gap, wide: Self.wide * (0.6 + 0.4 * seen)) }
                at += sweep
            }
        }
    }
}

/// Several numbers that move together.
struct Many: VectorArithmetic {
    var of: [Double]
    init(_ of: [Double]) { self.of = of }

    static var zero: Many { Many([]) }
    /// `zero` has none of them, and stands for as many noughts as the other has.
    private static func each(_ a: Many, _ b: Many, _ go: (Double, Double) -> Double) -> Many {
        Many((0..<max(a.of.count, b.of.count)).map { go($0 < a.of.count ? a.of[$0] : 0, $0 < b.of.count ? b.of[$0] : 0) })
    }
    static func + (a: Many, b: Many) -> Many { each(a, b, +) }
    static func - (a: Many, b: Many) -> Many { each(a, b, -) }
    mutating func scale(by n: Double) { for i in of.indices { of[i] *= n } }
    var magnitudeSquared: Double { of.reduce(0) { $0 + $1 * $1 } }
}

/// A line of what a ring shows: its colour, its name and how much of it there is.
struct RingLine: View {
    let colour: Color
    let title: String
    let size: String
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        HStack(spacing: 12) {
            Circle().fill(colour).frame(width: 12, height: 12).accessibilityHidden(true)
            Line(title, type.isAccessibilitySize ? size : nil)
            if !type.isAccessibilitySize { Amount(size) }
        }
    }
}

/// How much, at a line's end.
struct Amount: View {
    let size: String
    init(_ size: String) { self.size = size }
    @Environment(AppModel.self) private var app
    var body: some View { Text(size).monospacedDigit().foregroundStyle(Theme.inkMuted).lineLimit(1).fixedSize().contentTransition(app.reduceMotion ? .opacity : .numericText()) }
}

/// A round mark at a line's end, filled while it is chosen.
struct TickStyle: ToggleStyle {
    func makeBody(configuration c: Configuration) -> some View {
        Button { withAnimation(Motion.quick) { c.isOn.toggle() } } label: {
            HStack(spacing: 12) {
                c.label
                Image(systemName: c.isOn ? "checkmark.circle.fill" : "circle").font(.title3).symbolRenderingMode(.palette)
                    .foregroundStyle(c.isOn ? Color.black : Theme.inkSubtle, Color.white).contentTransition(.symbolEffect(.replace)).frame(width: 28).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
            .contentShape(.rect)
        }
        .accessibilityRepresentation { Toggle(isOn: c.$isOn) { c.label } }
    }
}

/// A film or show with what it takes or cost.
struct ArtLine: View {
    let poster: String?
    let title: String
    let under: String?
    let size: String
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let large = type.isAccessibilitySize
        HStack(spacing: 12) {
            Art(url: poster, side: 60).frame(width: 40, height: 60).clipShape(.rect(cornerRadius: 6)).accessibilityHidden(true)
            Line(title, large ? [under, size].compactMap { $0 }.joined(separator: "\n") : under)
            if !large { Amount(size) }
        }
        .padding(.vertical, 2).accessibilityElement(children: .combine)
    }
}

extension ArtLine {
    /// So many titles stand on the page itself, the rest behind "See all".
    static let few = 6
}

/// A page drawn by a view of its own goes to the row a search found on it, which `lights` lights.
struct FindsRows: ViewModifier {
    @State private var way = SettingsWay.shared
    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.onChange(of: way.found, initial: true) { _, id in if let id { withAnimation(Motion.open) { proxy.scrollTo(id, anchor: .center) } } }
        }
    }
}
extension View {
    func findsRows() -> some View { modifier(FindsRows()) }
    /// The row that search has under this name on this page.
    func found(_ page: String, as label: String) -> some View { lights(SettingsCatalog.place(page, label)) }
}
