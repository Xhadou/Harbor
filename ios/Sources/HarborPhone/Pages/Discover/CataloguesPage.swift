import HarborKit
import SwiftUI

/// Everything the installed addons can be browsed by, a row for each catalogue: the pinned ones, then each addon's.
struct CataloguesPage: View {
    @Environment(AppModel.self) private var app
    @State private var asks = false
    @State private var arranges = false

    var body: some View {
        @Bindable var desk = app.extras.catalogues
        let list = desk.list
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.rows) {
                if list.all.isEmpty { Nothing(symbol: "square.grid.2x2", title: tr("Nothing to show yet"), text: tr("Install an addon with catalogs, or add a TMDB key in Settings."), action: tr("nav.addons")) { Way.shared.settings = .init(page: "addons") }.frame(minHeight: 480) }
                else if list.pinned.isEmpty, list.shown.isEmpty { Nothing(symbol: "magnifyingglass", title: tr("Nothing here yet."), text: tr("Nothing matches. Try something else.")).frame(minHeight: 480) }
                else {
                    ForEach(list.pinned) { CatalogueShelf(catalogue: $0, desk: desk) }
                    ForEach(list.shown.flatMap(\.catalogues)) { CatalogueShelf(catalogue: $0, desk: desk) }
                }
            }
            .padding(.top, 8).padding(.bottom, 40)
        }
        .background(Theme.canvas).navigationTitle(app.sidebar.all.first { $0.place == .catalogs }?.title ?? tr("nav.catalogs")).navigationBarTitleDisplayMode(.large)
        .searchable(text: $desk.query, prompt: tr("Search catalogs"))
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !list.all.isEmpty {
                    Button(tr("Customize"), systemImage: "slider.horizontal.3") { arranges = true }
                    FilterButton(on: desk.type != nil || desk.addon != nil) { asks = true }
                }
            }
        }
        .sheet(isPresented: $asks) {
            FilterSheet(parts: [
                FilterPart(title: tr("Type"), none: tr("All"), choices: list.types.map { .init(value: $0, words: CatalogueDesk.label($0)) }, chosen: $desk.type),
                FilterPart(title: tr("Addon"), none: tr("All"), choices: list.addons.map { .init(value: $0.name, words: $0.name) }, chosen: $desk.addon),
            ], clear: desk.type == nil && desk.addon == nil ? nil : { (desk.type, desk.addon) = (nil, nil) })
        }
        .sheet(isPresented: $arranges) { CataloguesArranged() }
    }
}

/// One catalogue's first titles, asked for when its row comes near.
private struct CatalogueShelf: View {
    let catalogue: AddonCatalogue
    let desk: CatalogueDesk

    var body: some View {
        let grid = desk.grid(catalogue)
        Group {
            if let grid, !grid.items.isEmpty {
                TitleShelf(id: catalogue.key, title: catalogue.name, note: "\(catalogue.addon) · \(CatalogueDesk.label(catalogue.type))", items: grid.items, more: { desk.open(catalogue) }, goesOn: grid.more)
            } else if let grid, grid.done || grid.failure != nil {
                VStack(alignment: .leading, spacing: 10) {
                    ShelfHead(title: catalogue.name, note: catalogue.addon)
                    HStack {
                        Text(grid.failure == nil ? tr("Nothing here yet.") : tr("Could not load {name}. Try again.", ["name": catalogue.name])).font(.subheadline).foregroundStyle(Theme.inkMuted)
                        Spacer(minLength: 12)
                        if grid.failure != nil { Button(tr("common.retry"), action: grid.more).buttonStyle(.glass).controlSize(.large) }
                    }
                    .padding(.horizontal, Theme.inset)
                }
            } else { ShelfWaiting(title: catalogue.name) }
        }
        .task { if grid?.items.isEmpty == true { grid?.more() } }
    }
}

/// Which catalogues come first, which stay away, and on which pages one is a row.
private struct CataloguesArranged: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let desk = app.extras.catalogues, list = desk.list
        NavigationStack {
            List {
                if !list.pinned.isEmpty {
                    Section(tr("Pinned to top")) {
                        ForEach(list.pinned) { line($0, desk) }.onMove { from, to in
                            guard let i = from.first else { return }
                            desk.move(list.pinned[i], by: (to > i ? to - 1 : to) - i, among: list.pinned)
                        }
                    }
                }
                ForEach(list.rest) { s in Section(s.name) { ForEach(s.catalogues) { line($0, desk) } } }
            }
            .navigationTitle(tr("Customize")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Done"), systemImage: "checkmark") { dismiss() }.tint(.white).foregroundStyle(.black) } }
        }
        .says(app)
    }

    private func line(_ c: AddonCatalogue, _ desk: CatalogueDesk) -> some View {
        let hidden = desk.isHidden(c), pinned = desk.isPinned(c), on = desk.pins.sections(c.key)
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: c.name).foregroundStyle(Theme.ink)
                Text(verbatim: "\(c.addon) · \(CatalogueDesk.label(c.type))").font(.footnote).foregroundStyle(Theme.inkMuted)
            }
            .opacity(hidden ? 0.45 : 1)
            Spacer(minLength: 8)
            if hidden { Image(systemName: "eye.slash").foregroundStyle(Theme.inkSubtle).accessibilityLabel(tr("Hidden")) }
            Menu {
                Button(pinned ? tr("Unpin") : tr("Pin to top"), systemImage: pinned ? "pin.slash" : "pin") { desk.pin(c) }
                Button(hidden ? tr("Show this catalog") : tr("Hide this catalog"), systemImage: hidden ? "eye" : "eye.slash") { desk.hide(c) }
                Section(tr("Show in")) {
                    ForEach(PinnedCatalogues.Section.allCases, id: \.self) { s in
                        Toggle(Self.name(s), isOn: Binding { on.contains(s) } set: { _ in
                            desk.toggle(c, s)
                            if desk.full == c.key { app.say(tr("You can add up to {count} catalogs. Remove one first.", ["count": PinnedCatalogues.most]), "exclamationmark.triangle") }
                        })
                    }
                }
            } label: { Image(systemName: "ellipsis").foregroundStyle(Theme.ink).frame(width: 44, height: 44).contentShape(.rect) }
            .accessibilityLabel("\(tr("More")): \(c.name)")
        }
    }

    private static func name(_ s: PinnedCatalogues.Section) -> String {
        switch s { case .home: tr("Home"); case .movies: tr("Movies"); case .shows: tr("Shows"); case .anime: tr("Anime") }
    }
}
