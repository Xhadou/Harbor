import HarborKit
import SwiftUI

/// Which of the three has its card open, and which is next.
@MainActor
@Observable
final class VoyagePeek {
    private(set) var film: Meta?
    @ObservationIgnored private var turn: Task<Void, Never>?
    @ObservationIgnored private var wanted: String?
    /// Where the row of posters begins, in the card.
    var top: CGFloat = 0

    /// Open after a moment (port-hover-card.tsx), and at once for the next while one is.
    func point(_ m: Meta?) {
        turn?.cancel()
        wanted = m?.id
        guard m?.id != film?.id else { return }
        if m != nil, film != nil { withAnimation(Motion.quick) { film = m }; return }
        turn = Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(m == nil ? 120 : 160))) != nil else { return }
            withAnimation(Motion.quick) { self?.film = m }
        }
    }

    /// From one to the next, the next may be known of first: it isn't given up for the one left.
    func leave(_ m: Meta) { if wanted == m.id { point(nil) } }
    func close() { turn?.cancel(); if film != nil { withAnimation(Motion.quick) { film = nil } } }
}

/// One of three, again and again (voyage-picker.tsx).
struct VoyagePicker: View {
    let desk: VoyageDesk
    let nav: CardNav
    let peek: VoyagePeek
    let voyage: Voyage
    let fit: VoyageOpen.Fit

    var body: some View {
        let films = voyage.choices, n = voyage.route.count, w = fit.pick
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(n == 0 ? tr("Choose your starting film") : tr("Pick film {n} of {total}", ["n": n + 1, "total": voyage.length])).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(tr("Choose 1 of 3")).font(Typeface.caption).foregroundStyle(Theme.inkSubtle)
            }
            .contentTransition(.opacity)
            ZStack(alignment: .topLeading) {
                HStack(alignment: .top, spacing: fit.pickGap) {
                    ForEach(Array(films.enumerated()), id: \.element.id) { i, m in
                        CardButton(id: CardID(row: VoyageOpen.main, item: m.id), nav: nav, press: { _ in peek.close(); desk.choose(m) }) { lit in
                            VStack(alignment: .leading, spacing: 10) {
                                PosterPicture(title: TitleRef(m), width: w, height: w * 1.5).frame(width: w, height: w * 1.5).background(Theme.elevated).clipShape(.rect(cornerRadius: Theme.cardRadius))
                                    .lift(lit, width: w)
                                Text(verbatim: m.name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(2).frame(width: w, height: 34, alignment: .topLeading)
                                    .belowLift(lit, width: w, height: w * 1.5)
                            }
                            .onChange(of: lit) { _, on in if on { peek.point(m) } else { peek.leave(m) } }
                        }
                        .accessibilityLabel(m.name).accessibilityHint(tr("Click to choose"))
                        .modifier(VoyageArrives(after: Double(i) * 0.06))
                    }
                }
                .id(voyage.headings)
                .transition(.opacity)
            }
            .frame(width: fit.picks, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(VoyageCard.space)).minY } action: { peek.top = $0 }
            ViewThatFits(in: .horizontal) { foot(bare: false); foot(bare: true) }.frame(width: fit.picks)
        }
    }

    private func foot(bare: Bool) -> some View {
        HStack(spacing: 8) {
            tool("over", tr("Start over"), "flag", bare) { desk.end() }
            Spacer(minLength: 8)
            if !voyage.route.isEmpty { tool("undo", tr("Undo"), "arrow.uturn.backward", bare) { desk.undo() }.transition(.opacity) }
            tool("others", tr("Show me 3 others"), "dice", false) { desk.others() }
        }
    }

    private func tool(_ item: String, _ title: String, _ symbol: String, _ bare: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { if bare { Image(systemName: symbol) } else { Label(title, systemImage: symbol) } }
            .buttonStyle(PillButton()).fixedSize().help(bare ? title : "").accessibilityLabel(title).reached(nav, CardID(row: VoyageOpen.foot, item: item), action)
    }
}

/// Beside a poster what the film is about and who made it (port-hover-card.tsx). It lets the pointer
/// through: under it stands the next of the three.
struct VoyagePeekLayer: View {
    let desk: VoyageDesk
    let nav: CardNav
    let peek: VoyagePeek
    let wide: CGFloat
    @State private var height: CGFloat = 0
    private static let width: CGFloat = 320, gap: CGFloat = 14

    var body: some View {
        if desk.isOpen, let m = peek.film, let i = desk.book.active?.headings.firstIndex(of: m.id) {
            let spot = spot(i, m)
            PeekCard(desk: desk, film: m, width: min(Self.width, wide))
                .id(m.id)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                .padding(.leading, spot.x).padding(.top, spot.y)
                // Over the card's edges rather than making room in it.
                .frame(width: 0, height: 0, alignment: .topLeading)
                .allowsHitTesting(false)
                .transition(.opacity)
                .zIndex(2)
        }
    }

    private func spot(_ i: Int, _ m: Meta) -> CGPoint {
        let fit = VoyageOpen.Fit(wide), left = fit.lead + CGFloat(i) * (fit.pick + fit.pickGap), after = left + fit.pick + Self.gap, before = left - Self.gap - Self.width
        let below = after + Self.width > wide && before < 0
        let x = below ? min(left, max(wide - Self.width, 0)) : after + Self.width <= wide ? after : before
        // Kept inside the window, where the poster is near its foot.
        guard let poster = nav.frames[CardID(row: VoyageOpen.main, item: m.id).key], let window = NSApp.keyWindow?.contentView?.bounds.height ?? NSApp.windows.first(where: \.isVisible)?.contentView?.bounds.height else { return CGPoint(x: x, y: peek.top) }
        let top = 12 - poster.minY
        if !below { return CGPoint(x: x, y: peek.top + min(0, max(window - 12 - height - poster.minY, top))) }
        let under = fit.pick * 1.5 + 44 + Self.gap
        return CGPoint(x: x, y: peek.top + (poster.minY + under + height <= window - 12 ? under : max(-Self.gap - height, top)))
    }
}

private struct PeekCard: View {
    let desk: VoyageDesk
    let film: Meta
    let width: CGFloat
    @State private var facts: CriticFacts?
    @State private var waits = true

    var body: some View {
        let cast = facts.map { Array($0.cast.prefix(9)) } ?? [], faces = cast.prefix(4), more = cast.count - faces.count
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: film.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Text(verbatim: ([film.releaseInfo, film.runtime] + film.genres.prefix(2).map { tr($0) }).compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                if let r = film.imdbRating, !r.isEmpty { Text(verbatim: "IMDb \(r)").foregroundStyle(Theme.inkMuted).fixedSize() }
            }
            .font(.system(size: 11.5)).monospacedDigit().foregroundStyle(Theme.inkSubtle).lineLimit(2).padding(.top, 6)
            if let d = film.description, !d.isEmpty { Text(verbatim: d).font(.system(size: 12.5)).lineSpacing(3).foregroundStyle(Theme.inkMuted).lineLimit(5).fixedSize(horizontal: false, vertical: true).padding(.top, 12) }
            if let d = facts?.director { Text(tr("Directed by {name}", ["name": d.name])).font(.system(size: 11.5)).foregroundStyle(Theme.inkSubtle).padding(.top, 10).transition(.opacity) }
            if waits || !faces.isEmpty {
                HStack(spacing: 12) {
                    HStack(spacing: -8) {
                        if waits { ForEach(0..<4, id: \.self) { _ in round { Theme.raised } } } else {
                            ForEach(faces, id: \.id) { p in round { PersonPicture(name: p.name, photo: p.photo, width: 32, height: 32) } }
                            if more > 0 { round { Text(verbatim: "+\(counted(more))").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.inkMuted).frame(width: 32, height: 32).background(Theme.raised) } }
                        }
                    }
                    Text(verbatim: faces.prefix(3).map(\.name).joined(separator: ", ")).font(.system(size: 11.5)).lineSpacing(2).foregroundStyle(Theme.inkMuted).lineLimit(2)
                }
                .padding(.top, 12)
            }
            Text(tr("Click to choose")).font(Typeface.caption).foregroundStyle(Theme.inkSubtle).padding(.top, 14)
        }
        .padding(16)
        .frame(width: width, alignment: .leading)
        .background(Theme.elevated, in: .rect(cornerRadius: Theme.panelRadius))
        .compositingGroup()
        .shadow(color: .black.opacity(0.55), radius: 26, y: 14)
        .fixedSize()
        .task {
            guard desk.tellsCredits else { waits = false; return }
            let f = await desk.credits(film)
            withAnimation(Motion.quick) { (facts, waits) = (f, false) }
        }
    }

    private func round(@ViewBuilder _ what: () -> some View) -> some View {
        what().frame(width: 32, height: 32).clipShape(.circle).background(Circle().fill(Theme.elevated).padding(-2))
    }
}
