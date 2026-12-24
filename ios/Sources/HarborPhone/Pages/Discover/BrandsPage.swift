import HarborKit
import SwiftUI

/// Every studio or network there is.
struct BrandsPage: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var size
    @State private var list: BrandList
    @State private var text = ""
    @State private var asks = false

    init(kind: Brand.Kind) { _list = State(initialValue: BrandList(kind)) }

    private static func name(_ s: Brand.Sort) -> String {
        switch s { case .popular: tr("Most popular"); case .titles: tr("Most titles"); case .rated: tr("Highest rated"); case .alpha: tr("A to Z") }
    }

    var body: some View {
        let kind = list.kind, all = list.all, sort = list.sort, country = list.country
        let shown = Brand.sorted(all, sort.flatMap(Brand.Sort.init) ?? .popular, country: country, text: text)
        ScrollView {
            LazyVStack(spacing: 20) {
                Picker(tr("Type"), selection: $list.kind) { Text(tr("Studios")).tag(Brand.Kind.studio); Text(tr("Networks")).tag(Brand.Kind.network) }.pickerStyle(.segmented)
                if shown.isEmpty, !all.isEmpty { Nothing(symbol: "building.2", title: tr("Nothing matches those filters yet."), text: text.isEmpty ? nil : text).frame(minHeight: 360) } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.gap), count: size.isAccessibilitySize ? 1 : 2), spacing: Theme.gap) { ForEach(shown) { BrandTile(brand: $0, row: "brands") } }
                }
            }
            .padding(.horizontal, Theme.inset).padding(.top, 8).padding(.bottom, 40)
        }
        .background(Theme.canvas).navigationTitle(kind == .studio ? tr("All studios") : tr("All networks")).navigationBarTitleDisplayMode(.large)
        .searchable(text: $text, prompt: kind == .studio ? tr("Search studios") : tr("Search networks"))
        .toolbar { ToolbarItem(placement: .topBarTrailing) { FilterButton(on: sort != nil || country != nil) { asks = true } } }
        .sheet(isPresented: $asks) {
            FilterSheet(parts: [
                FilterPart(title: tr("Country"), none: tr("Any country"), choices: Brand.countries(all).map { .init(value: $0, words: TileList.countryName($0, $0)) }, chosen: $list.country),
                FilterPart(title: tr("Sort"), choices: Brand.Sort.allCases.map { .init(value: $0.rawValue, words: Self.name($0)) }, chosen: Binding { sort ?? Brand.Sort.popular.rawValue } set: { list.sort = $0 == Brand.Sort.popular.rawValue ? nil : $0 }),
            ], clear: sort == nil && country == nil ? nil : { (list.sort, list.country) = (nil, nil) })
        }
        .task(id: kind) {
            guard let lists = app.browse?.extras.lists else { return }
            await list.load { await lists.brands($0, all: true) }
        }
    }
}

/// What the page has of one kind, and how it is narrowed. The other kind has other countries; coming back to the
/// page changes nothing.
@MainActor
@Observable
final class BrandList {
    var kind: Brand.Kind { didSet { if kind != oldValue { country = nil } } }
    private(set) var all: [Brand] = []
    var sort: String?
    var country: String?
    @ObservationIgnored private var loaded: Brand.Kind?

    init(_ kind: Brand.Kind) { self.kind = kind }

    func load(_ ask: (Brand.Kind) async -> [Brand]) async {
        let kind = kind
        guard loaded != kind else { return }
        let found = await ask(kind)
        guard !Task.isCancelled, kind == self.kind else { return }
        loaded = kind
        withAnimation(Motion.quick) { all = found }
    }
}
