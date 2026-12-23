import HarborKit
import SwiftUI

/// "Can't decide?" (surprise-me.tsx): opens a title picked at random from what Discover shows, drawn
/// over a strip of what it may be.
struct SurpriseRow: View {
    let model: AppModel
    let session: BrowseSession
    let feed: FeedModel
    let nav: CardNav
    let width: CGFloat
    /// While the page is arranged: takes it off the page.
    var hide: (() -> Void)?
    @State private var hides: Bool
    @State private var pick = SurprisePick()
    @State private var tiles: [TitleRef] = []

    static let row = "surprise"
    static let line = CardNav.Line(row: row, items: ["hide", "open"])
    private static let height: CGFloat = 64, most = 18

    init(model: AppModel, session: BrowseSession, feed: FeedModel, nav: CardNav, width: CGFloat, hide: (() -> Void)?) {
        self.model = model; self.session = session; self.feed = feed; self.nav = nav; self.width = width; self.hide = hide
        _hides = State(initialValue: session.store.string(SurprisePick.hidesKey) == "true")
    }

    private var pool: [TitleRef] {
        SurprisePick.eligible(feed.hero + [session.extras.pick.flatMap { $0 }].compactMap { $0 } + feed.rows.flatMap(\.items), hidesWatched: hides) { session.isWatched($0) }
    }
    private var checking: Bool { hides && session.libraryState == .loading }

    private func turn() {
        hides.toggle()
        session.store.set(hides ? "true" : "false", for: SurprisePick.hidesKey)
    }

    var body: some View {
        let pool = pool, wide = width - Theme.pageInset * 2, off = pool.isEmpty || checking, keyed = nav.lit(CardID(row: Self.row, item: "hide")).on
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(tr("Can't decide?")).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                if let hide { SettingIcon(symbol: "eye.slash", label: tr("Hide row"), action: hide).transition(.opacity) }
                Spacer(minLength: 12)
                Toggle(isOn: Binding { hides } set: { _ in turn() }) { Text(tr("Hide watched movies")).font(Typeface.small).foregroundStyle(keyed ? Theme.ink : Theme.inkMuted) }
                    .toggleStyle(InkToggleStyle())
                    .fixedSize()
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(keyed ? Theme.fill : .clear, in: .capsule)
                    .padding(.horizontal, -8)
                    .reached(nav, CardID(row: Self.row, item: "hide")) { turn() }
            }
            .lineLimit(1)
            .frame(height: 24)
            CardButton(id: CardID(row: Self.row, item: "open"), nav: nav, press: { rect in open(pool, rect) }) { lit in
                ZStack(alignment: .leading) {
                    Theme.surface
                    HStack(spacing: 0) {
                        ForEach(tiles) { t in
                            CardPicture(t.poster, width: wide / CGFloat(Self.most), height: Self.height).frame(minWidth: 0, maxWidth: .infinity).frame(height: Self.height).clipped()
                        }
                    }
                    .id(tiles.first?.id)
                    .transition(.opacity)
                    LinearGradient(stops: [.init(color: Theme.canvas, location: 0), .init(color: Theme.canvas.opacity(0.85), location: 0.5), .init(color: Theme.canvas.opacity(0.3), location: 1)],
                                   startPoint: .leading, endPoint: .trailing).flipsForRightToLeftLayoutDirection(true)
                    HStack(spacing: 12) {
                        Image(systemName: "dice.fill").font(.system(size: 16, weight: .semibold)).foregroundStyle(.black)
                            .rotationEffect(.degrees(lit ? 18 : 0))
                            .frame(width: 36, height: 36).background(Theme.ink, in: .circle)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(tr("Surprise me")).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                            Text(words(empty: pool.isEmpty)).font(Typeface.small).foregroundStyle(Theme.inkMuted).contentTransition(.opacity)
                        }
                        .lineLimit(1)
                    }
                    .padding(.horizontal, 16)
                }
                .frame(width: wide, height: Self.height)
                .clipShape(.rect(cornerRadius: Theme.panelRadius))
                .opacity(off ? 0.6 : 1)
                .lift(lit && !off, width: wide)
                .animation(lit ? Motion.liftIn : Motion.liftOut, value: lit)
                .animation(Motion.quick, value: off)
            }
            .disabled(off)
        }
        .padding(.horizontal, Theme.pageInset)
        .id(Self.row)
        // Drawn anew only when one of them may no longer come up: titles that join the page don't stir it.
        .onChange(of: pool.map(\.id), initial: true) { _, ids in
            let may = Set(ids)
            if tiles.count < min(Self.most, pool.count) || !tiles.allSatisfy({ may.contains($0.id) }) { deal(pool) }
        }
    }

    private func words(empty: Bool) -> String {
        checking ? tr("Checking watched movies...") : !empty ? tr("Pick a random title") : hides ? tr("No unwatched titles available") : tr("No titles available")
    }

    private func deal(_ pool: [TitleRef]) {
        withAnimation(tiles.isEmpty ? nil : Motion.quick) { tiles = Array(pool.shuffled().prefix(Self.most)) }
    }

    private func open(_ pool: [TitleRef], _ rect: CGRect?) {
        var numbers = SystemRandomNumberGenerator()
        guard !checking, let t = pick.next(of: pool, using: &numbers) else { return }
        deal(pool)
        model.open(t, from: rect.map { PageOrigin(rect: $0, art: t.backdrop, aspect: $0.height / $0.width) })
    }
}
