import HarborKit
import SwiftUI

/// Ten years, in no language: "1990–1999".
func decadeShown(_ first: Int) -> String { "\(first)–\(first + 9)" }

/// What a list is narrowed to; nil is "any".
struct FilterState: Hashable {
    /// "movie" or "tv".
    var kind: String?
    /// By its English name.
    var genre: String?
    /// The first year of ten.
    var year: Int?
    /// A streaming service's key.
    var service: String?
    var sort = TitleSort.popular

    var isClear: Bool { self == FilterState() }

    func wish(_ kinds: [String], on fixed: StreamingService? = nil, anime: Bool = false) -> TitleWish {
        TitleWish(kinds: kind.map { [$0] } ?? kinds, genre: genre, decade: year, service: fixed ?? service.flatMap { k in StreamingService.all.first { $0.key == k } }, sort: sort, anime: anime)
    }

    /// "Comedy · 1990–1999 · Netflix": what a narrowed page says of itself.
    @MainActor var words: String {
        [kind.map(Self.kind), genre.map(GenreNames.shown), year.map(decadeShown), service.flatMap { k in StreamingService.all.first { $0.key == k }?.name }, sort == .popular ? nil : SortNames.shown(sort.label)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    @MainActor static func kind(_ k: String) -> String { k == "movie" ? tr("Movies") : tr("Shows") }
}

/// One line of a filter: what can be chosen, and what is.
struct FilterPart: Identifiable {
    struct Choice: Hashable { var value: String; var words: String }
    let title: String
    /// What it says while nothing is chosen; nil where something always is.
    var none: String?
    let choices: [Choice]
    let chosen: Binding<String?>
    var id: String { title }
}

/// What a page's list can be narrowed by.
struct FilterOffer: Equatable {
    /// Films and shows, where a list has both.
    var kinds: [String] = []
    var genres: [String] = []
    var years = false
    var services: [StreamingService] = []
    var sorts = true

    /// Films' genres; shows, which have fewer, are found by those too.
    static func genres(_ kinds: [String]) -> [String] { (kinds.contains("movie") ? Genres.movie : Genres.tv).map(\.name) }

    @MainActor func parts(_ state: Binding<FilterState>) -> [FilterPart] {
        var out: [FilterPart] = []
        if kinds.count > 1 { out.append(.init(title: tr("Type"), none: tr("All"), choices: kinds.map { .init(value: $0, words: FilterState.kind($0)) }, chosen: state.kind)) }
        if !genres.isEmpty { out.append(.init(title: tr("Genre"), none: tr("Any genre"), choices: genres.map { .init(value: $0, words: GenreNames.shown($0)) }, chosen: state.genre)) }
        if years {
            let this = Calendar.current.component(.year, from: .now) / 10 * 10
            out.append(.init(title: tr("Year"), none: tr("Any year"), choices: stride(from: this, through: 1920, by: -10).map { .init(value: String($0), words: decadeShown($0)) },
                             chosen: Binding { state.wrappedValue.year.map(String.init) } set: { state.wrappedValue.year = $0.flatMap(Int.init) }))
        }
        if !services.isEmpty { out.append(.init(title: tr("Service"), none: tr("Any service"), choices: services.map { .init(value: $0.key, words: $0.name) }, chosen: state.service)) }
        if sorts {
            out.append(.init(title: tr("Sort"), choices: TitleSort.allCases.map { .init(value: $0.rawValue, words: SortNames.shown($0.label)) },
                             chosen: Binding { state.wrappedValue.sort.rawValue } set: { state.wrappedValue.sort = $0.flatMap(TitleSort.init) ?? .popular }))
        }
        return out
    }
}

/// A page's filter: each choice on a line of its own, over the page, which follows at once.
struct FilterSheet: View {
    let parts: [FilterPart]
    /// Nil while there is nothing to clear.
    let clear: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    init(parts: [FilterPart], clear: (() -> Void)?) { self.parts = parts; self.clear = clear }

    init(_ state: Binding<FilterState>, offer: FilterOffer) {
        self.init(parts: offer.parts(state), clear: state.wrappedValue.isClear ? nil : { state.wrappedValue = FilterState() })
    }

    var body: some View {
        NavigationStack {
            Form {
                ForEach(parts) { p in
                    Picker(p.title, selection: p.chosen) {
                        if let none = p.none { Text(none).tag(String?.none); Divider() }
                        ForEach(p.choices, id: \.self) { Text(verbatim: $0.words).tag(Optional($0.value)) }
                    }
                    .tint(Theme.ink)
                }
            }
            .pickerStyle(.menu)
            .navigationTitle(tr("Filter")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let clear { ToolbarItem(placement: .cancellationAction) { Button(tr("Clear"), action: clear) } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("Done"), systemImage: "checkmark") { dismiss() }.tint(.white).foregroundStyle(.black) }
            }
        }
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        // Glass would let the page's white button shine through behind the words.
        .presentationBackground(Theme.surface)
    }
}

/// The button that opens a page's filter: filled while the page is narrowed.
struct FilterButton: View {
    let on: Bool
    let go: () -> Void

    var body: some View {
        let button = Button(tr("Filter"), systemImage: "line.3.horizontal.decrease", action: go).accessibilityAddTraits(on ? .isSelected : [])
        if on { button.buttonStyle(.glassProminent).tint(.white).foregroundStyle(.black) } else { button }
    }
}

/// A grid that follows what it is narrowed to. Changed twice in a hurry, it asks once, for the last.
@MainActor
@Observable
final class Narrowed {
    private(set) var grid: GridModel?
    /// Changed, and not asked for yet.
    private(set) var waits = false
    @ObservationIgnored private let make: (FilterState) -> GridModel?
    @ObservationIgnored private let pause: Duration
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var last: FilterState?

    init(pause: Duration = .milliseconds(350), _ make: @escaping (FilterState) -> GridModel?) { self.pause = pause; self.make = make }

    /// `always`: the page is a grid also while nothing is chosen.
    func follow(_ state: FilterState, always: Bool = false) {
        guard state != last else { return }
        let first = last == nil
        last = state
        task?.cancel()
        let asks = always || !state.isClear
        withAnimation(Motion.quick) {
            waits = asks
            if !asks { grid = nil }
        }
        guard asks else { return }
        task = Task {
            if !first || !always { try? await Task.sleep(for: pause) }
            guard !Task.isCancelled else { return }
            let next = make(state)
            next?.more()
            withAnimation(Motion.quick) { grid = next; waits = false }
        }
    }
}

extension View {
    /// A page that can be narrowed: the button in its bar, the sheet, and the choice under its name.
    func filters(_ state: Binding<FilterState>, _ offer: FilterOffer, _ open: Binding<Bool>) -> some View {
        toolbar { ToolbarItem(placement: .topBarTrailing) { FilterButton(on: !state.wrappedValue.isClear) { open.wrappedValue = true } } }
            .sheet(isPresented: open) { FilterSheet(state, offer: offer) }
            .navigationSubtitle(state.wrappedValue.words)
            .sensoryFeedback(.selection, trigger: state.wrappedValue)
    }
}
