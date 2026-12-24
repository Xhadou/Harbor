import HarborKit
import SwiftUI

/// A prize: the films that won it and the people who won most, or everyone year by year.
struct AwardPage: View {
    let award: Award
    private enum Tab: Hashable { case gallery, list }
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var page
    @State private var tab = Tab.gallery
    @State private var films: [TitleRef] = []
    @State private var people: [AwardWinner] = []
    @State private var known: [String: PersonHit] = [:]
    @State private var history: [AwardHistory] = []
    @State private var ready = false
    @State private var whole = false
    @State private var decade: String?
    @State private var asks = false

    private static let roles: [AwardWinner.Role] = [.actor, .director, .writer]
    private var decades: [Int] { Set(history.flatMap(\.winners).map { $0.year / 10 * 10 }).sorted(by: >) }

    var body: some View {
        // An anime ceremony's winners are names alone, without posters to show.
        let tab = award.isAnime ? .list : tab
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.rows) {
                PageHead(art: films.first?.backdrop, kicker: award.isAnime ? tr("Anime award") : award.shorthand, title: Words.current.text(award.title), text: Words.current.text(award.sub),
                         facts: tr("Founded {year}", ["year": String(award.founded)]))
                if !award.isAnime {
                    Picker(tr("Gallery"), selection: $tab) { Text(tr("Gallery")).tag(Tab.gallery); Text(tr("Full list")).tag(Tab.list) }
                        .pickerStyle(.segmented).padding(.horizontal, Theme.inset).padding(.top, -8)
                }
                switch tab {
                case .gallery: gallery
                case .list: list
                }
            }
            .padding(.bottom, 40)
        }
        .ignoresSafeArea(edges: .top).background(Theme.canvas).scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle(Words.current.text(award.title)).navigationBarTitleDisplayMode(.inline).toolbar(removing: .title)
        .toolbar { if tab == .list, decades.count > 1 { ToolbarItem(placement: .topBarTrailing) { FilterButton(on: decade != nil) { asks = true } } } }
        .sheet(isPresented: $asks) {
            FilterSheet(parts: [FilterPart(title: tr("Decade"), none: tr("All years"), choices: decades.map { .init(value: String($0), words: "\($0)s") }, chosen: $decade)], clear: decade == nil ? nil : { decade = nil })
        }
        .animation(Motion.quick, value: tab).animation(Motion.quick, value: decade)
        .task { await load() }
    }

    private func load() async {
        guard !ready, let b = app.browse else { return }
        let awards = b.extras.history, found = await awards.summary(award)
        withAnimation(Motion.quick) { films = found.films.map(TitleRef.init); people = found.people; ready = true }
        history = await awards.history(award)
        guard b.hasKey else { return }
        // A few at a time, in the order they are shown.
        let browsing = b.browsing
        for start in stride(from: 0, to: people.count, by: 8) {
            let some = people[start..<min(start + 8, people.count)]
            let hits = await withTaskGroup(of: (String, PersonHit?).self) { group in
                for w in some { group.addTask { ("\(w.role.rawValue)\(w.name)", try? await browsing.person(named: w.name, role: w.role)) } }
                var out: [String: PersonHit] = [:]
                for await (k, h) in group { if let h { out[k] = h } }
                return out
            }
            guard !Task.isCancelled else { return }
            withAnimation(Motion.quick) { known.merge(hits) { $1 } }
        }
    }

    @ViewBuilder private var gallery: some View {
        if ready, films.isEmpty { Nothing(symbol: "laurel.leading", title: tr("No winners are catalogued for this award yet.")) } else {
            let few = CardSize.across(page) * 4
            VStack(alignment: .leading, spacing: 12) {
                ShelfHead(title: tr("Winning films & shows"), more: whole || films.count <= few ? nil : { withAnimation(Motion.open) { whole = true } })
                TitleWall(id: "films", items: whole ? films : Array(films.prefix(few)), going: !ready)
                if !whole, films.count > few {
                    Button(tr("View all {n} winners", ["n": films.count])) { withAnimation(Motion.open) { whole = true } }.buttonStyle(.glass).controlSize(.large).frame(maxWidth: .infinity).padding(.top, 8)
                }
            }
            ForEach(Self.roles, id: \.self) { role in
                let faces = faces(role)
                if !faces.isEmpty { Shelf(Self.name(role), items: faces) { FaceTile(person: $0, row: role.rawValue) } }
            }
        }
    }

    private static func name(_ r: AwardWinner.Role) -> String { switch r { case .actor: tr("Celebrated actors"); case .director: tr("Acclaimed directors"); case .writer: tr("Honored writers") } }

    private func faces(_ role: AwardWinner.Role) -> [PersonRef] {
        var seen = Set<Int>()
        return people.filter { $0.role == role }.compactMap { w in
            guard let hit = known["\(role.rawValue)\(w.name)"], seen.insert(hit.id).inserted else { return nil }
            return PersonRef(number: hit.id, name: hit.name, photo: hit.photo, note: w.wins > 1 ? tr("{n} wins", ["n": w.wins]) : w.work)
        }
    }

    // MARK: Year by year

    @ViewBuilder private var list: some View {
        let groups = AwardHistory.filtered(history, decade: decade.flatMap(Int.init), text: "")
        if groups.isEmpty, ready { Nothing(symbol: "laurel.leading", title: tr("No winners are catalogued for this award yet.")) }
        ForEach(groups) { g in
            VStack(alignment: .leading, spacing: 0) {
                ShelfHead(title: Words.current.text(g.category.name)).padding(.bottom, 6)
                LazyVStack(alignment: .leading, spacing: 0) { ForEach(g.winners) { winner($0, in: g) } }
            }
        }
    }

    private func winner(_ w: AwardHistory.Winner, in g: AwardHistory) -> some View {
        let page = w.imdb.flatMap { i in ["tt", "kitsu:", "anilist:"].contains(where: i.hasPrefix) ? i : nil }, others = w.recipients.filter { $0 != w.work }
        let line = HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(verbatim: String(w.year)).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.inkSubtle)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: w.work).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                if !others.isEmpty { Text(verbatim: others.joined(separator: ", ")).font(.footnote).foregroundStyle(Theme.inkMuted) }
            }
            Spacer(minLength: 0)
            if page != nil { Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(Theme.inkSubtle) }
        }
        .multilineTextAlignment(.leading).padding(.horizontal, Theme.inset).padding(.vertical, 8).frame(minHeight: 44).contentShape(.rect)
        return Group {
            if let page {
                Button { app.open(TitleRef(id: page, type: (award.isAnime ? !g.isFilm : g.isSeries) ? "series" : "movie", name: w.work, releaseInfo: String(w.year))) } label: { line }.buttonStyle(.plain)
            } else { line }
        }
    }
}
