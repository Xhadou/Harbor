import SwiftUI

/// Where somebody's hand is on Home, and where they have got to: what comes in by itself moves nothing under it.
@MainActor
final class Hand {
    static let shared = Hand()
    enum Hold {
        /// A card is being pressed: it opens what it showed.
        case pressed
        /// A page or a row is under way.
        case moves
        /// A row was gone along, or a list down: its cards stay where they are.
        case along
        /// A page was gone down: no row comes or goes over what is seen.
        case down
    }

    private var holds: [UUID: Set<Hold>] = [:]
    private var resting: Task<Void, Never>?
    private let pause: Duration
    /// The hand is off.
    var rests: () -> Void = {}

    init(pause: Duration = .milliseconds(300)) { self.pause = pause }

    func follow(_ app: AppModel) {
        app.keepsStill = { [weak self] in self?.stillness(row: $0) ?? .free }
        rests = { [weak app] in app?.settleHome() }
    }

    func stillness(row: Bool) -> Stillness {
        let all = holds.values.reduce(into: Set<Hold>()) { $0.formUnion($1) }
        if all.contains(.pressed) || all.contains(.moves) { return .all }
        return all.contains(.along) || row && all.contains(.down) ? .inPlace : .free
    }

    func set(_ hold: Hold, _ on: Bool, by id: UUID) {
        if on { holds[id, default: []].insert(hold); return }
        guard holds[id]?.remove(hold) != nil else { return }
        if holds[id]?.isEmpty == true { holds[id] = nil }
        rest()
    }

    func gone(_ id: UUID) { if holds.removeValue(forKey: id) != nil { rest() } }

    /// A press is through before anything changes, and a finger that comes back right away finds it as it was.
    private func rest() {
        resting?.cancel()
        resting = Task { [pause, weak self] in
            guard (try? await Task.sleep(for: pause)) != nil else { return }
            self?.rests()
        }
    }
}

extension View {
    /// A page; `all`: a list whose own cards are what comes and goes.
    func holdsStill(all: Bool = false) -> some View { modifier(StillPage(hold: all ? .along : .down)) }
    /// A row, by its first card.
    func holdsStill(row first: String?) -> some View { modifier(StillRow(first: first)) }
    func holdsStill(pressed: Bool) -> some View { modifier(StillCard(pressed: pressed)) }
}

private struct StillPage: ViewModifier {
    let hold: Hand.Hold
    @State private var id = UUID()
    @State private var down = false

    func body(content: Content) -> some View {
        content
            .onScrollPhaseChange { _, p in Hand.shared.set(.moves, p != .idle, by: id) }
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 40 } action: { _, now in down = now; Hand.shared.set(hold, now, by: id) }
            .onAppear { Hand.shared.set(hold, down, by: id) }.onDisappear { Hand.shared.gone(id) }
    }
}

private struct StillRow: ViewModifier {
    let first: String?
    @State private var id = UUID()
    @State private var seen: [String] = []

    /// Gone along where its first card isn't seen: said of cards and not of points, which run the other way in Arabic.
    private var along: Bool { first.map { !seen.isEmpty && !seen.contains($0) } ?? false }

    func body(content: Content) -> some View {
        content
            .onScrollPhaseChange { _, p in Hand.shared.set(.moves, p != .idle, by: id) }
            .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.6) { seen = $0 }
            .onChange(of: along) { _, now in Hand.shared.set(.along, now, by: id) }
            .onAppear { Hand.shared.set(.along, along, by: id) }.onDisappear { Hand.shared.gone(id) }
    }
}

private struct StillCard: ViewModifier {
    let pressed: Bool
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content.onChange(of: pressed) { _, now in Hand.shared.set(.pressed, now, by: id) }.onDisappear { Hand.shared.gone(id) }
    }
}
