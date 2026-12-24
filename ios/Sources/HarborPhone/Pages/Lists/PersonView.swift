import HarborKit
import SwiftUI

/// A person's page: their portrait and who they are, then what they are known for and everything they did.
struct PersonView: View {
    let person: PersonRef
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var width
    @State private var it: PersonModel?
    @State private var past = false
    @State private var honour: PersonAward?

    private var ref: PersonRef { it?.ref ?? person }
    private var photo: String? { it?.page?.photo ?? ref.photo }
    /// Tall enough for the whole face over the name.
    private var tall: CGFloat { photo == nil ? 300 : min(620, width * 1.4) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.rows) {
                head
                switch it?.state ?? .loading {
                case .loading: ForEach(0..<2, id: \.self) { _ in ShelfWaiting(title: nil, card: CGSize(width: card, height: card * 1.5)) }.transition(.opacity)
                case .missing: Nothing(symbol: "person", title: tr("No filmography on record.")).transition(.opacity)
                case .failed(let why): ListFailure(why: why) { load() }.transition(.opacity)
                case .ready: if let it { PersonWork(it: it, honour: $honour, card: card).transition(.opacity) }
                }
            }
            .padding(.bottom, 40)
        }
        .ignoresSafeArea(edges: .top).background(Theme.canvas).scrollIndicators(.hidden)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > tall - 190 } action: { _, now in withAnimation(Motion.quick) { past = now } }
        .navigationTitle(ref.name).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { Text(ref.name).font(.headline).lineLimit(1).opacity(past ? 1 : 0).accessibilityHidden(!past) } }
        .sheet(item: $honour) { HonourSheet(award: $0, person: ref.name).environment(app) }
        .onAppear { if it == nil { it = PersonModel(person); load() } }
    }

    private var card: CGFloat { CardSize.poster(width) }
    private func load() { if let it, let b = app.browse { Task { await it.load(b) } } }

    private var head: some View {
        Banner(url: photo ?? it?.page?.backdrop, height: tall) {
            VStack(spacing: 8) {
                if photo == nil { Image(systemName: "person.fill").font(.system(size: 64)).foregroundStyle(Theme.inkSubtle).padding(.bottom, 8).accessibilityHidden(true) }
                Text(ref.name).font(.largeTitle.bold()).foregroundStyle(Theme.ink).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                VStack(spacing: 3) {
                    HStack(spacing: 5) {
                        Text(it?.page?.department.map(Departments.shown) ?? ref.note ?? " ")
                        if let r = it?.rank {
                            Text(verbatim: "·")
                            Button(action: ranks) { Text(tr("Top {n}", ["n": r])).foregroundStyle(Theme.ink).frame(minHeight: 30).contentShape(.rect) }.buttonStyle(.sinks).transition(.opacity)
                        }
                    }
                    ForEach(it?.facts ?? []) { Text($0.text).transition(.opacity) }
                }
                .font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.72)).multilineTextAlignment(.center)
            }
            .padding(.horizontal, Theme.inset).frame(maxWidth: 520)
        }
    }

    /// The hundred most popular of their trade.
    private func ranks() {
        guard let ranks = app.browse?.ranks else { return }
        ranks.source = .tmdb; ranks.filter = PeopleFilter()
        ranks.department = it?.page?.department.flatMap(PeopleDepartment.init) ?? .acting
        app.open(.people)
    }
}

private struct PersonWork: View {
    @Bindable var it: PersonModel
    @Binding var honour: PersonAward?
    let card: CGFloat

    var body: some View {
        if !it.bio.isEmpty { StoryPart(words: it.bio.map(\.text).joined()) }
        if !it.awards.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ShelfHead(title: tr("Awards & Recognition"))
                ForEach(it.awards) { a in
                    Button { honour = a } label: { MoreRow(words: Words.current.text(a.award.title), note: Self.count(a)) }.buttonStyle(.plain).padding(.horizontal, Theme.inset)
                }
            }
        }
        row("known", tr("Known For"), it.knownFor, it.knownFor.roles)
        row("best", tr("Top Performances"), it.best, it.bestWords)
        if !it.others.isEmpty { PeopleShelf(title: tr("Often works with"), people: it.others).transition(.opacity) }
        if it.counts.total > 0 {
            head
            if it.work.allSatisfy(\.credits.items.isEmpty) {
                Nothing(symbol: "star", title: tr("No titles clear that rating."), text: tr("Pick a lower one to see more."), action: tr("Any rating")) { withAnimation(Motion.quick) { it.minRating = 0 } }
            }
            ForEach(it.work, id: \.group) { g in row(g.group.rawValue, Words.current.text(g.group.title), g.credits, g.credits.roles, count: true) }
        } else if it.knownFor.items.isEmpty {
            Nothing(symbol: "film.stack", title: tr("No filmography on record."), text: tr("TMDB lists nothing for them yet."))
        }
    }

    static func count(_ a: PersonAward) -> String {
        TitleLine.joined([a.wins > 0 ? tr("{n} wins", ["n": a.wins]) : nil, a.nominations > 0 ? (a.nominations == 1 ? tr("{n} nom", ["n": 1]) : tr("{n} noms", ["n": a.nominations])) : nil])
    }

    private var head: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Filmography")).font(.title2.bold()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                if let s = it.seen { Text(tr("Seen {n} of {total} films", ["n": s.seen, "total": s.of])).font(.footnote).foregroundStyle(Theme.inkMuted) }
            }
            Spacer(minLength: 0)
            Menu {
                Picker(tr("Sort"), selection: $it.sort.animation(Motion.quick)) { ForEach(FilmographySort.allCases, id: \.self) { Text(SortNames.shown($0.label)).tag($0) } }
                Picker(tr("Rating"), selection: $it.minRating.animation(Motion.quick)) {
                    Text(tr("Any rating")).tag(0.0)
                    ForEach([6.0, 7, 7.5, 8], id: \.self) { Text(tr("Rated {r}+", ["r": $0.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: Words.current.language)))])).tag($0) }
                }
            } label: { Image(systemName: "line.3.horizontal.decrease").font(.headline).foregroundStyle(Theme.ink).frame(width: 44, height: 44).glassEffect(.regular.interactive(), in: .circle).contentShape(.circle) }
                .accessibilityLabel(tr("Sort"))
        }
        .padding(.horizontal, Theme.inset).padding(.top, 8).padding(.bottom, -8)
    }

    @ViewBuilder private func row(_ id: String, _ title: String, _ c: PersonModel.Credits, _ words: [String: String], count: Bool = false) -> some View {
        if !c.items.isEmpty {
            Shelf(title, note: count ? "\(c.items.count)" : nil, items: c.items) { t in
                VStack(alignment: .leading, spacing: 6) {
                    PosterCard(title: t, row: "\(id) \(it.ref.id)", width: card)
                    Text(words[t.id]?.nilIfBlank ?? " ").font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(2, reservesSpace: true).frame(width: card, alignment: .leading)
                }
            }
        }
    }
}

/// What they won of one prize, year by year.
private struct HonourSheet: View {
    let award: PersonAward
    let person: String
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(award.entries.enumerated()), id: \.offset) { _, e in
                    let film = work(e)
                    Button { if let film { dismiss(); app.open(film) } } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 14) {
                            Text(verbatim: String(e.year)).monospacedDigit().foregroundStyle(Theme.inkMuted)
                            VStack(alignment: .leading, spacing: 2) {
                                if let w = e.work, w != person { Text(w).font(.body.weight(.semibold)).foregroundStyle(Theme.ink) }
                                Text(Words.current.text(e.category)).font(.subheadline).foregroundStyle(Theme.inkMuted)
                            }
                            Spacer(minLength: 0)
                            Text(e.won ? tr("Won") : tr("Nominated")).font(.subheadline).foregroundStyle(e.won ? Theme.ink : Theme.inkMuted)
                        }
                        .contentShape(.rect)
                    }
                    .disabled(film == nil)
                }
                Button(tr("View all")) { dismiss(); app.open(.award(award.award)) }.foregroundStyle(Theme.ink)
            }
            .buttonStyle(.plain).scrollContentBackground(.hidden)
            .navigationTitle(Words.current.text(award.award.title)).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } } }
        }
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }

    private func work(_ e: PersonAward.Entry) -> TitleRef? {
        guard let w = e.work, w != person, let id = e.imdb, id.hasPrefix("tt") else { return nil }
        return TitleRef(Meta(id: id, type: Awards.namesSeries(e.category) ? "series" : "movie", name: w, poster: "https://images.metahub.space/poster/small/\(id)/img", releaseInfo: String(e.year)))
    }
}
