import HarborKit
import Observation
import SwiftUI

/// The day's queue, for Discover's banner and its own page.
@MainActor
@Observable
final class QueueModel {
    private(set) var items: [QueueItem] = []
    private(set) var loading = true
    private(set) var current: String?
    @ObservationIgnored private unowned let session: BrowseSession
    @ObservationIgnored private let choices: QueueChoices
    @ObservationIgnored private var next = 1
    @ObservationIgnored private var task: Task<Void, Never>?

    init(_ session: BrowseSession) {
        self.session = session
        choices = QueueChoices(session.store, profile: session.profile.syncId)
    }

    var index: Int { current.flatMap { c in items.firstIndex { $0.id == c } } ?? 0 }
    var item: QueueItem? { items.indices.contains(index) ? items[index] : nil }

    func load() { if next == 1 { more() } }

    private func more() {
        guard task == nil else { return }
        let page = next
        next += 1
        loading = true
        task = Task { [weak self, session] in
            let found = await session.browsing.queue(page: page)
            guard let self else { return }
            let had = Set(items.map(\.id))
            let new = choices.left(found).filter { !had.contains($0.id) && !session.isWatched(TitleRef($0.meta)) }
            withAnimation(Motion.quick) { items += new; loading = false }
            task = nil
        }
    }

    /// Its last few carry on into more.
    func show(_ id: String) {
        current = id
        if session.hasKey, items.count - index <= 7, next < 40 { more() }
    }

    func step(_ by: Int) { if items.indices.contains(index + by) { show(items[index + by].id) } }

    /// What was watched since leaves, but not from under someone who is looking at it.
    func drop(_ gone: (Meta) -> Bool, but looked: Bool) {
        let left = items.filter { (looked && $0.id == item?.id) || !gone($0.meta) }
        guard left.count < items.count else { return }
        if let c = current, !left.contains(where: { $0.id == c }) { current = nil }
        withAnimation(Motion.quick) { items = left }
    }

    enum Leave { case skip, refuse }
    func leave(_ how: Leave) {
        guard let item else { return }
        switch how { case .skip: choices.skip(item.id); case .refuse: choices.refuse(item.id) }
        let i = index
        items.remove(at: i)
        if let to = items.indices.contains(i) ? items[i] : items.last { show(to.id) } else { current = nil }
    }
}

/// Titles one at a time (queue.tsx): play it, save it, put it off for two weeks or never see it
/// again. Left and right go to the one before and after.
struct QueueScreen: View {
    let model: AppModel
    let session: BrowseSession
    let active: Bool
    @State private var nav = CardNav()
    @State private var forward = true
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var queue: QueueModel { session.extras.queue }
    private static let actions = ["play", "save", "skip", "refuse"]

    var body: some View {
        UnderPage(model: model, nav: nav, active: active, focused: $focused, lines: { [queue, nav] in
            // From the buttons or the strip, up and down lead to the title shown, not to another.
            let all = queue.items.map(\.id), one = queue.item.map { [$0.id] } ?? []
            return [.init(row: "stage", items: nav.focus.map { $0.row == "stage" } ?? true ? all : one), .init(row: "do", items: one.isEmpty ? [] : Self.actions), .init(row: "strip", items: all)]
        }) { sizes in
            PageHeading(title: tr("Discovery Queue"), under: true).padding(.bottom, 24)
            if let item = queue.item {
                stage(item, sizes)
                strip(sizes).padding(.top, 34)
            } else if queue.loading {
                RoundedRectangle(cornerRadius: Theme.panelRadius).fill(Theme.elevated.opacity(0.5)).frame(height: Self.height(sizes)).padding(.horizontal, Theme.pageInset)
            } else {
                PageNote(symbol: "sparkles.rectangle.stack", title: tr("Nothing here yet."),
                         text: session.hasKey ? tr("No picks loaded. TMDB might be unreachable.") : tr("Add a TMDB key in Settings to unlock the full discovery feed."))
            }
        }
        .task { queue.load() }
        .onChange(of: queue.item?.id, initial: true) { _, id in nav.home = id.map { CardID(row: "stage", item: $0) } }
        .onChange(of: nav.target) { _, to in if let to, to.id.row == "stage", to.id.item != queue.item?.id { go(to.id.item) } }
    }

    private static func height(_ sizes: CardSizes) -> CGFloat { min(max((sizes.available * 0.4).rounded(), 400), 620) }

    private func go(_ id: String) {
        let to = queue.items.firstIndex { $0.id == id } ?? 0
        forward = to >= queue.index
        nav.first["stage"] = to
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { queue.show(id) }
    }

    private func leave(_ how: QueueModel.Leave) {
        forward = true
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { queue.leave(how) }
    }

    private func stage(_ item: QueueItem, _ sizes: CardSizes) -> some View {
        let height = Self.height(sizes), width = sizes.available - Theme.pageInset
        return ZStack {
            card(item, width, height)
                .id(item.id)
                .transition(reduceMotion ? .opacity : .asymmetric(insertion: .offset(x: forward ? 70 : -70).combined(with: .opacity), removal: .offset(x: forward ? -70 : 70).combined(with: .opacity)))
            HStack {
                arrow("chevron.backward", tr("Previous"), queue.index > 0) { queue.items.indices.contains(queue.index - 1) ? go(queue.items[queue.index - 1].id) : () }
                Spacer()
                arrow("chevron.forward", tr("Next"), queue.index < queue.items.count - 1) { queue.items.indices.contains(queue.index + 1) ? go(queue.items[queue.index + 1].id) : () }
            }
            .padding(.horizontal, 14)
        }
        .frame(width: width, height: height)
        .clipShape(.rect(cornerRadius: Theme.panelRadius))
        .padding(.horizontal, Theme.pageInset)
        .id("stage")
    }

    private func arrow(_ symbol: String, _ name: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).frame(width: 36, height: 36).contentShape(Circle()) }
            .buttonStyle(.plain).foregroundStyle(Theme.ink)
            .glassEffect(.regular.interactive(), in: .circle)
            .opacity(on ? 1 : 0).disabled(!on)
            .animation(Motion.quick, value: on)
            .accessibilityLabel(name)
    }

    private func card(_ item: QueueItem, _ width: CGFloat, _ height: CGFloat) -> some View {
        let t = TitleRef(item.meta), saved = session.isSaved(t), n = queue.items.count
        let _ = nav.pressing(CardID(row: "stage", item: item.id)) { model.open(t) }
        let score = t.imdbRating.map { t.id.hasPrefix("tt") ? "IMDb \($0)" : "★ \($0)" }
        return ZStack(alignment: .bottomLeading) {
            RemoteImage((t.background ?? t.poster)?.replacingOccurrences(of: "/t/p/w780/", with: "/t/p/w1280/"), width: width, height: height).frame(width: width, height: height).clipped()
            LinearGradient(stops: [.init(color: .black.opacity(0.94), location: 0), .init(color: .black.opacity(0.6), location: 0.28), .init(color: .black.opacity(0.12), location: 0.56), .init(color: .clear, location: 0.72)],
                           startPoint: .bottom, endPoint: .top)
            LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .leading, endPoint: UnitPoint(x: 0.7, y: 0.5))
            VStack(alignment: .leading, spacing: 12) {
                Text(Self.tag(item.tag)).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink).padding(.horizontal, 10).frame(height: 24).background(.white.opacity(0.16), in: .capsule)
                Text(t.name).font(.system(size: 44, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.6)
                Text([t.releaseInfo, score, t.genres.prefix(3).map(GenreNames.shown).joined(separator: ", ")].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted)
                if let d = t.description, !d.isEmpty { Text(d).font(Typeface.lead).lineSpacing(2).foregroundStyle(Theme.ink.opacity(0.86)).lineLimit(3).frame(maxWidth: 620, alignment: .leading) }
                HStack(spacing: 10) {
                    act("play", tr("Play now"), "play.fill", primary: true) { model.playTitle(t) }
                    act("save", saved ? tr("Saved") : tr("Save"), saved ? "bookmark.fill" : "bookmark") { model.save(t, !saved) }
                    act("skip", tr("Skip"), "forward.end") { leave(.skip) }.help(tr("Back in two weeks"))
                    act("refuse", tr("Not interested"), "hand.thumbsdown") { leave(.refuse) }.help(tr("Never shown again"))
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, 64)
            .padding(.bottom, 36)
        }
        .overlay(alignment: .topLeading) {
            Text(verbatim: "\(pad(queue.index + 1)) / \(pad(n))").font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(Theme.ink.opacity(0.8)).shadow(color: .black.opacity(0.6), radius: 6).padding(24)
        }
        .overlay(alignment: .topTrailing) {
            Button { model.open(t) } label: { Label(tr("More info"), systemImage: "info.circle") }.buttonStyle(OnArtButton()).padding(18)
        }
        .frame(width: width, height: height)
        .background(Theme.elevated)
        .contentShape(Rectangle())
        .onTapGesture { model.open(t) }
        .panelMenu { TitleMenu(model: model, session: session, title: t) }
    }

    private func pad(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

    private func act(_ id: String, _ title: String, _ symbol: String, primary: Bool = false, _ run: @escaping () -> Void) -> some View {
        ArtAction(id: CardID(row: "do", item: id), nav: nav, primary: primary, title: title, symbol: symbol, action: run)
    }

    private func strip(_ sizes: CardSizes) -> some View {
        let w: CGFloat = 84
        return VStack(alignment: .leading, spacing: CardSizes.headGap) {
            RowHeading(title: tr("Queue"))
            ScrollViewReader { proxy in
                Strip(row: "strip", items: queue.items, nav: nav, cell: w, height: w * 1.5) { i, _ in go(i.id) } card: { i, _, lit in
                    let on = i.id == queue.item?.id
                    CardPicture(i.meta.poster, width: w, height: w * 1.5).frame(width: w, height: w * 1.5)
                        .background(Theme.elevated).clipShape(.rect(cornerRadius: 8))
                        .opacity(on || lit ? 1 : 0.45)
                        .animation(Motion.quick, value: on)
                        .lift(lit || on, width: w * 2)
                        .accessibilityLabel(i.meta.name)
                }
                .onChange(of: queue.item?.id) { _, id in if let id { withAnimation(Motion.quick) { proxy.scrollTo(CardID(row: "strip", item: id).key, anchor: .center) } } }
            }
        }
        .id("strip")
    }

    /// "Hidden Gem", "From the 90s", a genre.
    static func tag(_ t: String) -> String { Words.current.text(t) }
    static let tags = [trKey("Trending"), trKey("Top Rated"), trKey("Hidden Gem"), trKey("Acclaimed"), trKey("Cult Classic"), trKey("Series"), trKey("French Cinema"), trKey("Japanese Cinema"),
                       trKey("Korean Cinema"), trKey("Spanish-Language"), trKey("Italian Cinema"), trKey("German Cinema"), trKey("Swedish Cinema"), trKey("Danish Cinema"), trKey("Chinese Cinema"),
                       trKey("Indian Cinema"), trKey("Portuguese-Language"), trKey("Russian Cinema"), trKey("From the 70s"), trKey("From the 80s"), trKey("From the 90s"), trKey("From the 2000s"), trKey("From the 2010s")]
}
