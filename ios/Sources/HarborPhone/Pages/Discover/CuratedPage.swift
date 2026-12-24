import HarborKit
import SwiftUI

/// A list someone keeps: its first picture behind its name, then every title.
struct CuratedPage: View {
    let name: String
    @Environment(AppModel.self) private var app
    @State private var items: [CuratedList.Item] = []
    @State private var notes: [String: RegistryNote] = [:]
    @State private var years: [String: Int] = [:]
    @State private var sort = CuratedList.Sort.order

    private var list: CuratedList? { app.browse?.extras.kept(name) }

    var body: some View {
        ScrollView {
            if let list {
                let shown = CuratedList.sorted(items, sort)
                LazyVStack(alignment: .leading, spacing: 22) {
                    head(list)
                    if list.isProse { ForEach(shown) { entry(list, $0) } } else {
                        TitleWall(id: "titles", items: shown.map { TitleRef(list.meta($0)) }, notes: list.badges(items))
                    }
                }
                .padding(.bottom, 40)
            } else if app.browse?.extras.awards.isEmpty == false { Nothing(symbol: "list.star", title: tr("Nothing here yet.")).frame(minHeight: 480) }
        }
        .ignoresSafeArea(edges: list == nil ? [] : .top).background(Theme.canvas).scrollEdgeEffectStyle(list == nil ? .automatic : .soft, for: .top)
        .navigationTitle(list?.shownTitle ?? "").navigationBarTitleDisplayMode(.inline).toolbar(removing: .title)
        .toolbar {
            if let list {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu(tr("Sort"), systemImage: "arrow.up.arrow.down") {
                        Picker(tr("Sort"), selection: $sort) {
                            Text(Self.order(list.ordering)).tag(CuratedList.Sort.order)
                            Text(tr("A-Z")).tag(CuratedList.Sort.title)
                            Text(tr("Newest")).tag(CuratedList.Sort.newest)
                            Text(tr("Oldest")).tag(CuratedList.Sort.oldest)
                        }
                    }
                }
            }
        }
        .animation(Motion.open, value: sort)
        .task(id: list?.id) {
            app.browse?.extras.load()
            guard items.isEmpty, let list, let lists = app.browse?.extras.lists else { return }
            // The first titles are known at once, so the page doesn't open empty.
            items = list.head
            if list.isProse { let r = await lists.registry(); (notes, years) = (r.notes, r.years) }
            items = await lists.items(list)
        }
    }

    static func order(_ o: CuratedList.Ordering) -> String {
        switch o { case .ranked: tr("Ranked"); case .spine: tr("Spine order"); case .awarded: tr("By year"); case .unordered: tr("As listed") }
    }

    private func head(_ list: CuratedList) -> some View {
        PageHead(of: list.head.first.map { TitleRef(list.meta($0)) }, kicker: Words.current.text(list.curator), title: list.shownTitle, text: Words.current.text(list.blurb),
                 facts: [list.published.map(String.init), tr("{n} titles", ["n": counted(list.count)])].compactMap { $0 }.joined(separator: " · ")) {
            if let s = list.source, let to = URL(string: s.url), to.scheme == "https" { Link(destination: to) { Label(s.name, systemImage: "arrow.up.forward").lineLimit(1) }.buttonStyle(.glass).font(.subheadline.weight(.medium)).frame(minHeight: 44).contentShape(.rect) }
        }
    }

    /// A film with what its keeper says of it.
    private func entry(_ list: CuratedList, _ i: CuratedList.Item) -> some View {
        let t = TitleRef(list.meta(i)), n = notes[i.imdb], year = n?.years ?? i.year.map(String.init), since = years[i.imdb] ?? i.awardYear
        return HStack(alignment: .top, spacing: 16) {
            PosterCard(title: t, row: "titles", width: 104)
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: i.title).font(.headline).foregroundStyle(Theme.ink)
                Text(verbatim: [year, since.map { tr("Inducted {year}", ["year": String($0)]) }].compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(Theme.inkMuted)
                if let text = n?.note ?? i.note { Unfolds(text: text) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.inset)
    }
}

/// The top of a list's or a prize's page: a picture that melts into it, and what it is.
struct PageHead<Extra: View>: View {
    /// Whose picture it is.
    let of: TitleRef?
    let kicker: String
    let title: String
    var text: String?
    var facts: String?
    @ViewBuilder let extra: () -> Extra
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let art = of.flatMap { Portraits.shared.wide($0, app.browse) }
        let words = VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: kicker).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.72))
            Text(verbatim: title).font(.largeTitle.bold()).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if let text { Text(verbatim: text).font(.subheadline).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true) }
            if let facts { Text(verbatim: facts).font(.footnote).foregroundStyle(Theme.inkMuted) }
            extra().padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Theme.inset)
        // Very large words need more room than a picture has.
        Group {
            if size.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 0) { Banner(url: art, or: of?.backdrop, height: 260) { EmptyView() }; words }
            } else { Banner(url: art, or: of?.backdrop, height: 430) { words } }
        }
        .seeksArt(of: of)
    }
}
extension PageHead where Extra == EmptyView {
    init(of title: TitleRef?, kicker: String, title name: String, text: String? = nil, facts: String? = nil) { self.init(of: title, kicker: kicker, title: name, text: text, facts: facts) { EmptyView() } }
}

/// A few lines of a text, all of it once it is pressed.
private struct Unfolds: View {
    let text: String
    @State private var whole = false

    var body: some View {
        Button { withAnimation(Motion.open) { whole.toggle() } } label: {
            Text(verbatim: text).font(.subheadline).foregroundStyle(.white.opacity(0.85)).lineLimit(whole ? nil : 6).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
