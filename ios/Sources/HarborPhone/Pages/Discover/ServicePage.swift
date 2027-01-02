import HarborKit
import SwiftUI

/// What a streaming service has in the profile's country: the ten most watched films and shows and the rest of
/// them in rows, or narrowed to one grid.
struct ServicePage: View {
    let service: StreamingService
    @Environment(AppModel.self) private var app
    @State private var model: ServiceModel?
    @State private var narrowed: Narrowed?
    @State private var state = FilterState()
    @State private var asks = false
    /// The mark is scrolled away: the bar says whose page it is.
    @State private var past = false

    /// Fewer than ten films or shows are one row without places.
    static func rows(_ list: [TitleRef], ten: String, few: String, more: String) -> [(title: String, items: [TitleRef], ranked: Bool)] {
        if list.isEmpty { return [] }
        if list.count < 10 { return [(few, list, false)] }
        return [(ten, Array(list.prefix(10)), true)] + (list.count > 10 ? [(more, Array(list.dropFirst(10)), false)] : [])
    }

    var body: some View {
        let name = ["name": service.name], region = app.browse?.browsing.options.region ?? "", kinds = ["movie", "tv"]
        let grid = narrowed.flatMap { $0.grid != nil || $0.waits ? $0 : nil }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.rows) {
                ServiceMark(service: service, height: 44, width: 240, side: .leading).frame(minHeight: 60, alignment: .leading)
                    .accessibilityAddTraits(.isHeader).padding(.horizontal, Theme.inset).padding(.bottom, -14)
                if let grid { GridView(id: "grid", grid: grid.waits ? nil : grid.grid, featured: true) } else {
                    Text(tr("The most-watched movies and series on {name} right now in {region}.", ["name": service.name, "region": region.isEmpty ? "US" : TileList.countryName(region, region)]))
                        .font(.subheadline).foregroundStyle(Theme.inkMuted).padding(.horizontal, Theme.inset).padding(.bottom, -8)
                    if let m = model {
                        if let why = m.failure, m.together.isEmpty { Failed(why: why) { m.more() }.frame(minHeight: 420) }
                        else if m.done, m.together.isEmpty { Nothing(symbol: "film.stack", title: tr("Nothing here yet.")).frame(minHeight: 420) }
                        else if m.loading { ForEach(0..<3, id: \.self) { _ in ShelfWaiting(title: nil) } }
                        else {
                            shelves(Self.rows(m.films, ten: tr("Top 10 Movies on {name}", name), few: tr("Movies on {name}", name), more: tr("More Movies")), "films") { m.more(shows: false) }
                            shelves(Self.rows(m.shows, ten: tr("Top 10 Series on {name}", name), few: tr("Series on {name}", name), more: tr("More Series")), "shows") { m.more(films: false) }
                        }
                    }
                }
            }
            .padding(.top, 4).padding(.bottom, 40)
        }
        .modifier(FollowsCards())
        .background(alignment: .top) {
            // The service's own colour, faint, from above its name.
            LinearGradient(colors: [Color(css: service.tint).opacity(0.34), .clear], startPoint: .top, endPoint: .bottom).frame(height: 360).ignoresSafeArea(edges: .top)
        }
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 70 } action: { _, now in withAnimation(Motion.quick) { past = now } }
        .background(Theme.canvas).navigationTitle(service.name).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { Text(verbatim: service.name).font(.headline).lineLimit(1).opacity(past ? 1 : 0).accessibilityHidden(!past) } }
        .modifier(OffersFilter(state: $state, offer: FilterOffer(kinds: kinds, genres: FilterOffer.genres(kinds), years: true), open: $asks))
        .onChange(of: state) { narrowed?.follow(state) }
        .task {
            guard model == nil, let b = app.browse else { return }
            let m = ServiceModel(b.browsing.titles(on: service, ServiceCategory.all[0])), browsing = b.browsing, service = service
            m.more()
            model = m
            narrowed = Narrowed { GridModel(browsing.grid($0.wish(kinds, on: service))) }
        }
    }

    private func shelves(_ rows: [(title: String, items: [TitleRef], ranked: Bool)], _ id: String, more: @escaping () -> Void) -> some View {
        ForEach(rows, id: \.title) { r in TitleShelf(id: "\(id)\(r.ranked)", title: r.title, items: r.items, ranked: r.ranked, goesOn: r.ranked ? nil : more) }
    }
}
