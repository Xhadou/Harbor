import HarborKit
import SwiftUI

/// The most popular people of a trade, in their order.
struct PeoplePage: View {
    @Environment(AppModel.self) private var app

    var body: some View { if let b = app.browse { PeopleList(people: b.ranks) } }
}

private struct PeopleList: View {
    @Bindable var people: PeopleModel
    @State private var opened = false

    var body: some View {
        let bands = Self.bands(people.shown)
        List {
            VStack(alignment: .leading, spacing: 10) {
                trades
                Text(Words.current.text(people.source.about)).font(.footnote).foregroundStyle(Theme.inkMuted)
            }
            .modifier(Plain())
            if people.state == .loading { ForEach(0..<8, id: \.self) { _ in PersonLineWaiting() }.modifier(Plain()) }
            if people.state == .ready {
                ForEach(bands, id: \.band) { b in
                    Section {
                        ForEach(b.people) { p in
                            let from = "ranks|\(p.id)"
                            Button { Way.shared.open(.person(PersonRef(p)), from: from) } label: { PersonLine(person: p, from: from) }.buttonStyle(.plain)
                        }
                        .modifier(Plain())
                    } header: { Text(PeopleNames.band(b.band)).font(.title3.bold()).foregroundStyle(Theme.ink).textCase(nil) }
                }
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden).background(Theme.canvas)
        .overlay {
            if case .failed(let why) = people.state { ListFailure(why: why) { Task { await people.load(again: true) } }.transition(.opacity) }
            else if people.state == .ready, bands.isEmpty {
                Nothing(symbol: "person.2", title: tr("No people match these filters"), text: tr("Widen the department or country to see more."), action: tr("Clear filters")) { withAnimation(Motion.quick) { people.filter = PeopleFilter() } }.transition(.opacity)
            }
        }
        .navigationTitle(tr("Top People")).navigationBarTitleDisplayMode(.inline)
        .searchable(text: $people.filter.text, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("Search people")).autocorrectionDisabled()
        .toolbar { ToolbarItem(placement: .topBarTrailing) { choices } }
        .refreshable { await people.load(again: true) }
        .task(id: "\(people.source)|\(people.department)|\(ObjectIdentifier(people))") { await people.load() }
        // A search from another time is over; one typed here stays when a person was opened.
        .onAppear { if !opened { opened = true; people.filter.text = "" } }
    }

    private var trades: some View {
        Picker(tr("Top People"), selection: $people.department) { ForEach(PeopleDepartment.allCases, id: \.self) { Text(Words.current.text($0.label)).tag($0) } }
            .pickerStyle(.segmented).labelsHidden()
    }

    private var choices: some View {
        Menu {
            if people.sources.count > 1 { Picker(tr("List"), selection: $people.source) { ForEach(people.sources, id: \.self) { Text(Words.current.text($0.label)).tag($0) } } }
            Picker(tr("Genre"), selection: $people.filter.genre.animation(Motion.quick)) {
                Text(tr("Any genre")).tag(String?.none)
                ForEach(PeopleFilter.genres, id: \.self) { Text(GenreNames.shown($0)).tag(String?.some($0)) }
            }
            .pickerStyle(.menu)
            if !people.countries.isEmpty {
                Picker(tr("Country"), selection: $people.filter.country.animation(Motion.quick)) {
                    Text(tr("Any country")).tag(String?.none)
                    ForEach(people.countries) { Text(country($0)).tag(String?.some($0.id)) }
                }
                .pickerStyle(.menu)
            }
        } label: { Image(systemName: "line.3.horizontal.decrease") }
            .accessibilityLabel(tr("Filters"))
    }

    private func country(_ c: PeopleManifest.Country) -> String { Locale(identifier: Words.current.language).localizedString(forRegionCode: c.id) ?? c.name }

    static func bands(_ all: [RankedPerson]) -> [(band: PeopleBand, people: [RankedPerson])] {
        all.reduce(into: []) { out, p in
            let b = PeopleBand(rank: p.rank)
            if out.last?.band == b { out[out.count - 1].people.append(p) } else { out.append((b, [p])) }
        }
    }

    private struct Plain: ViewModifier {
        func body(content: Content) -> some View { content.listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 6, leading: Theme.inset, bottom: 6, trailing: Theme.inset)) }
    }
}

/// One place in the list: the number, the face, the name and what they are known for.
private struct PersonLine: View {
    let person: RankedPerson
    let from: String
    @Environment(\.zoom) private var zoom
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .title3) private var numeral: CGFloat = 34

    var body: some View {
        let shape = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 14))
        shape {
            Text(verbatim: "\(person.rank)").font(.title3.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(person.rank <= 3 ? Theme.ink : Theme.inkMuted).frame(minWidth: type.isAccessibilitySize ? 0 : numeral, alignment: .leading)
            PortraitArt(name: person.name, photo: person.photo, width: 60).growsPage(from, zoom)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(person.name).font(.body.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                    if case .moved(let n)? = person.movement, n != 0 {
                        HStack(spacing: 1) { Image(systemName: n > 0 ? "arrow.up" : "arrow.down").imageScale(.small); Text(verbatim: "\(abs(n))").monospacedDigit() }
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.inkMuted).accessibilityLabel(n > 0 ? tr("Up {n} spots this week", ["n": n]) : tr("Down {n} this week", ["n": -n]))
                    }
                }
                Text(person.knownFor.isEmpty ? Words.current.text(person.department.one) : person.knownFor.prefix(3).map(\.name).joined(separator: ", ")).font(.subheadline).foregroundStyle(Theme.inkMuted).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect).accessibilityElement(children: .combine)
    }
}

private struct PersonLineWaiting: View {
    var body: some View {
        HStack(spacing: 14) {
            Color.clear.frame(width: 34, height: 1)
            RoundedRectangle(cornerRadius: Theme.poster).fill(Theme.surface).frame(width: 60, height: 90)
            VStack(alignment: .leading, spacing: 8) { RoundedRectangle(cornerRadius: 4).fill(Theme.surface).frame(width: 150, height: 14); RoundedRectangle(cornerRadius: 4).fill(Theme.surface).frame(width: 210, height: 11) }
        }
        .accessibilityHidden(true)
    }
}
