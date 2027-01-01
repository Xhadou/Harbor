import SwiftUI

/// Sinks a little under the finger.
struct Sinks: ButtonStyle {
    var to: CGFloat = 0.96
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? to : 1).animation(Motion.press, value: configuration.isPressed)
    }
}
extension ButtonStyle where Self == Sinks { static var sinks: Sinks { Sinks() } }

extension ToggleStyle where Self == SwitchToggleStyle { static var ink: SwitchToggleStyle { SwitchToggleStyle(tint: Theme.on) } }

/// The page's one main button: white, black words.
struct MainButton: View {
    let words: String
    var symbol: String?
    var wide = true
    var busy = false
    let go: () -> Void
    @Environment(\.dynamicTypeSize) private var type

    init(_ words: String, symbol: String? = nil, wide: Bool = true, busy: Bool = false, go: @escaping () -> Void) {
        self.words = words; self.symbol = symbol; self.wide = wide; self.busy = busy; self.go = go
    }

    var body: some View {
        Button(action: go) {
            HStack(spacing: 8) {
                if let symbol { NavigationMark(symbol: symbol, size: 20) }
                Text(words).lineLimit(type.isAccessibilitySize ? 2 : 1).minimumScaleFactor(0.7).contentTransition(.opacity)
            }
            .opacity(busy ? 0 : 1).overlay { if busy { ProgressView().tint(.black) } }
            .font(.headline).foregroundStyle(.black).padding(.horizontal, 30).padding(.vertical, 4)
            .frame(maxWidth: wide ? .infinity : nil).frame(minHeight: 50).background(.white, in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.sinks).disabled(busy)
    }
}

/// A round one of the system's glass, on artwork.
struct RoundButton: View {
    let symbol: String
    let label: String
    let go: () -> Void

    init(_ symbol: String, _ label: String, go: @escaping () -> Void) { self.symbol = symbol; self.label = label; self.go = go }

    var body: some View {
        Button(action: go) {
            NavigationMark(symbol: symbol, size: 20).font(.headline).foregroundStyle(Theme.ink).contentTransition(.symbolEffect(.replace)).frame(width: 50, height: 50).contentShape(.circle)
        }
        .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel(label)
    }
}
