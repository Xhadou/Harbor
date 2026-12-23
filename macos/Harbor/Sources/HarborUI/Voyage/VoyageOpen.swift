import HarborKit
import SwiftUI

/// The open card (voyage-inline.tsx): on one side how the voyage stands, on the other what is to be
/// done next. Under each other in a narrow window.
struct VoyageOpen: View {
    let model: AppModel
    let desk: VoyageDesk
    let nav: CardNav
    let peek: VoyagePeek
    let wide: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still

    static let main = "voyage-main", side = "voyage-side", foot = "voyage-foot"
    static let lengths = [3, 5, 7]

    /// How the card's width is shared out.
    struct Fit {
        let pad: CGFloat, gap: CGFloat, side: CGFloat, main: CGFloat, stacked: Bool, columns: Int
        /// Where the main part begins, from the card's leading edge.
        var lead: CGFloat { stacked ? pad : pad + side + gap }
        var picks: CGFloat { min(main, 570) }
        var pickGap: CGFloat { columns == 3 ? 16 : 10 }
        var pick: CGFloat { ((picks - pickGap * 2) / 3).rounded(.down) }

        init(_ wide: CGFloat) {
            stacked = wide < 650; columns = wide < 830 ? 2 : 3
            pad = stacked ? 18 : 28; gap = columns == 3 ? 32 : 24
            let room = wide - pad * 2
            if stacked { (side, main) = (room, room) } else {
                let share = columns == 3 ? 0.75 / 2.75 : 0.8 / 2.4
                side = max(((room - gap) * share).rounded(), columns == 3 ? 180 : 170)
                main = room - gap - side
            }
        }
    }

    @MainActor static func lines(_ desk: VoyageDesk, _ wide: CGFloat) -> [CardNav.Line] {
        guard let v = desk.book.active else {
            return [.init(row: side, items: lengths.map(String.init)), .init(row: main, items: VoyageTheme.all.map(\.id), columns: Fit(wide).columns)]
        }
        if v.phase == .sailing {
            let rail = CardNav.Line(row: side, items: v.picked.map(\.id))
            return desk.next == nil ? [rail, .init(row: main, items: ["again"])] : [rail, .init(row: main, items: ["play"]), .init(row: foot, items: ["over"])]
        }
        if v.isReady { return [.init(row: main, items: ["start", "over"])] }
        if v.isStuck { return [.init(row: main, items: (v.route.isEmpty ? [] : ["start"]) + ["over"])] }
        return [.init(row: main, items: v.headings), .init(row: foot, items: ["over"] + (v.route.isEmpty ? [] : ["undo"]) + ["others"])]
    }

    var body: some View {
        let fit = Fit(wide), v = desk.book.active
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VoyageKicker(tr("Harbor Voyages"))
                Spacer()
                Button { desk.close() } label: { Image(systemName: "chevron.up").font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32).contentShape(.circle) }
                    .buttonStyle(.plain).foregroundStyle(Theme.inkMuted)
                    .background(nav.lit(CardID(row: VoyageCard.row, item: "close")).on ? Theme.fillHover : Theme.fill, in: .circle)
                    .animation(Motion.quick, value: nav.lit(CardID(row: VoyageCard.row, item: "close")).on)
                    .onHover { nav.hover(CardID(row: VoyageCard.row, item: "close"), $0) }
                    .reached(nav, CardID(row: VoyageCard.row, item: "close")) { desk.close() }
                    .help(tr("Close")).accessibilityLabel(tr("Close"))
            }
            let columns = fit.stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 24)) : AnyLayout(HStackLayout(alignment: .top, spacing: fit.gap))
            columns {
                Group { if let v { standing(v, fit).id(v.id) } else { VoyageAsk(desk: desk, nav: nav, stacked: fit.stacked) } }
                    .transition(.opacity)
                    .frame(width: fit.side, alignment: .topLeading)
                    .frame(minHeight: fit.stacked ? nil : 322, alignment: .topLeading)
                    .background(alignment: .bottomLeading) { if !fit.stacked { CourseArt() } }
                ZStack(alignment: fit.stacked ? .topLeading : .leading) {
                    part(v, fit).id(stage(v)).transition(still ? .opacity : .opacity.combined(with: .offset(y: 8)))
                }
                .frame(width: fit.main, alignment: .leading)
                .frame(minHeight: fit.stacked ? nil : 322)
            }
        }
        .padding(.horizontal, fit.pad).padding(.top, fit.stacked ? 16 : 20).padding(.bottom, fit.stacked ? 22 : 28)
        .frame(width: wide, alignment: .topLeading)
        .task(id: desk.next?.id) { desk.lookAhead() }
    }

    private func stage(_ v: Voyage?) -> String {
        guard let v else { return "themes" }
        return v.phase == .sailing ? desk.next == nil ? "done" : "sailing" : v.isReady ? "ready" : v.isStuck ? "stuck" : "picks"
    }

    @ViewBuilder private func part(_ v: Voyage?, _ fit: Fit) -> some View {
        if let v {
            if v.phase == .sailing {
                if let next = desk.next { sailing(v, next) } else { done(v) }
            } else if v.isReady { ready(v, fit) } else if v.isStuck { stuck(v) } else { VoyagePicker(desk: desk, nav: nav, peek: peek, voyage: v, fit: fit) }
        } else {
            VoyageThemes(desk: desk, nav: nav, fit: fit)
        }
    }

    // MARK: How it stands

    private func standing(_ v: Voyage, _ fit: Fit) -> some View {
        let colour = v.theme?.colour ?? Theme.accent
        return VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                VoyageKicker(v.phase == .sailing ? tr("On a voyage") : v.isReady ? tr("Your voyage is ready") : tr("Building your voyage"), colour).contentTransition(.opacity)
                Text(v.theme.map { tr($0.label) } ?? "").font(.system(size: 28, weight: .semibold)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            }
            VoyageRail(desk: desk, nav: nav, voyage: v, colour: colour, width: fit.stacked ? min(fit.side, 350) : fit.side)
        }
        .padding(.top, fit.stacked ? 0 : 6).padding(.bottom, fit.stacked ? 0 : 124)
    }

    private func quiet(_ row: String, _ item: String, _ title: String, _ symbol: String?, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { if let symbol { Label(title, systemImage: symbol) } else { Text(title) } }
            .buttonStyle(PillButton()).reached(nav, CardID(row: row, item: item), action)
    }

    private func loud(_ item: String, _ title: String, _ symbol: String?, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { if let symbol { Label(title, systemImage: symbol) } else { Text(title) } }
            .buttonStyle(PillButton(on: true, large: true)).fontWeight(.semibold).reached(nav, CardID(row: Self.main, item: item), action)
    }

    // MARK: Ready, and the ends

    private func ready(_ v: Voyage, _ fit: Fit) -> some View {
        let films = v.picked, gap: CGFloat = min(max(wide * 0.012, 6), 14), w = min(180, ((fit.main - gap * CGFloat(films.count - 1)) / CGFloat(max(films.count, 1))).rounded(.down))
        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: gap) {
                ForEach(Array(films.enumerated()), id: \.element.id) { i, m in
                    VStack(alignment: .leading, spacing: 8) {
                        PosterPicture(title: TitleRef(m), width: w, height: w * 1.5).frame(width: w, height: w * 1.5).background(Theme.elevated).clipShape(.rect(cornerRadius: Theme.controlRadius))
                            .opacity(desk.launch == nil ? 1 : 0)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { desk.quay.set(m.id, $0) }
                        Text(verbatim: m.name).font(.system(size: 12.5)).foregroundStyle(Theme.inkMuted).lineLimit(2).frame(width: w, alignment: .topLeading)
                    }
                    .modifier(VoyageArrives(after: Double(i) * 0.06))
                }
            }
            .onDisappear { for m in films { desk.quay.set(m.id, .zero) } }
            HStack(spacing: 8) {
                loud("start", tr("Start voyage"), "play.fill") { desk.leave() }
                quiet(Self.main, "over", tr("Start over"), "flag") { desk.end() }
            }
        }
    }

    private func stuck(_ v: Voyage) -> some View {
        VStack(spacing: 14) {
            Text(v.route.isEmpty ? tr("You've sailed these waters dry.") : tr("No more films to add. Start with what you picked.")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
            HStack(spacing: 8) {
                if !v.route.isEmpty { loud("start", tr("Start with these {count}", ["count": v.route.count]), "play.fill") { desk.leave() } }
                quiet(Self.main, "over", tr("Wrap up here"), nil) { desk.end() }
            }
        }
        .multilineTextAlignment(.center)
        .padding(24).frame(maxWidth: .infinity)
    }

    private func sailing(_ v: Voyage, _ m: Meta) -> some View {
        let at = (v.route.firstIndex(of: m.id) ?? 0) + 1, facts = [m.releaseInfo, m.runtime].compactMap { $0 }.filter { !$0.isEmpty }
        return VStack(alignment: .leading, spacing: 14) {
            VoyageKicker(tr("Up next"))
            HStack(spacing: 18) {
                PosterPicture(title: TitleRef(m), width: 92, height: 138).frame(width: 92, height: 138).background(Theme.elevated).clipShape(.rect(cornerRadius: Theme.controlRadius))
                VStack(alignment: .leading, spacing: 6) {
                    VoyageKicker(tr("Film {n} of {total}", ["n": at, "total": v.route.count]), v.theme?.colour ?? Theme.accent)
                    Text(verbatim: m.name).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                    if !facts.isEmpty { Text(verbatim: facts.joined(separator: " · ")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).lineLimit(1) }
                    loud("play", tr("Play"), "play.fill") { desk.play(m) }.padding(.top, 8)
                }
            }
            .id(m.id)
            .transition(.opacity)
            HStack(spacing: 12) {
                quiet(Self.foot, "over", tr("End voyage"), "flag") { desk.end() }
                Text(tr("Your queue is saved until you clear it.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: 570, alignment: .leading)
    }

    private func done(_ v: Voyage) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "film").font(.system(size: 24, weight: .medium)).foregroundStyle(v.theme?.colour ?? Theme.accent).padding(.bottom, 4)
            Text(tr("Voyage complete")).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
            Text("\(tr("You saw the whole run through.")) \(counted(v.route.count)) \(tr("films, start to finish. Start another whenever you like."))").font(Typeface.body).lineSpacing(3).foregroundStyle(Theme.inkMuted).frame(maxWidth: 380)
            loud("again", tr("Start another"), nil) { desk.end() }.padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .padding(24).frame(maxWidth: .infinity)
    }
}

/// Comes up into its place, one a little after the other.
struct VoyageArrives: ViewModifier {
    let after: Double
    @State private var there = false
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        content.opacity(there ? 1 : 0).offset(y: there || still ? 0 : 12)
            .onAppear { withAnimation(still ? Motion.reduced : Motion.open.delay(after)) { there = true } }
    }
}

/// The course drawn in the card's corner.
private struct CourseArt: View {
    @State private var there = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        if let i = BundledArt.image("voyage/course.svg") {
            Image(nsImage: i).resizable().aspectRatio(contentMode: .fit).frame(width: 180, height: 110)
                .opacity(there ? 0.8 : 0).offset(x: there || still ? 0 : -6)
                .onAppear { withAnimation(.easeInOut(duration: 0.6)) { there = true } }
                .accessibilityHidden(true)
        }
    }
}

// MARK: Where to

/// What a voyage begins with (voyage-chooser.tsx).
private struct VoyageAsk: View {
    @Bindable var desk: VoyageDesk
    let nav: CardNav
    let stacked: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                VoyageKicker(tr("New voyage"), Theme.accent)
                Text(tr("Where to today?")).font(.system(size: 28, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(tr("Pick a direction. You steer from there, one film at a time.")).font(.system(size: 13.5)).lineSpacing(4).foregroundStyle(Theme.inkMuted).frame(maxWidth: 240, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("How many films?")).font(Typeface.caption).foregroundStyle(Theme.inkSubtle)
                PillPicker(VoyageOpen.lengths.map { ($0, counted($0)) }, value: $desk.length)
                    .overlay {
                        // The keys reach each of them.
                        HStack(spacing: 2) {
                            ForEach(VoyageOpen.lengths, id: \.self) { n in
                                Capsule().fill(.white.opacity(nav.lit(CardID(row: VoyageOpen.side, item: "\(n)")).on ? 0.14 : 0))
                                    .reached(nav, CardID(row: VoyageOpen.side, item: "\(n)")) { withAnimation(Motion.quick) { desk.length = n } }
                            }
                        }
                        .padding(3).allowsHitTesting(false)
                    }
                    .disabled(desk.charting != nil)
            }
            if desk.refused {
                Text(tr("That route wouldn't chart. Try a different direction.")).font(.system(size: 12.5)).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true).transition(.opacity)
            }
        }
        .padding(.top, stacked ? 0 : 6).padding(.bottom, stacked ? 0 : 124)
    }
}

/// The six directions.
private struct VoyageThemes: View {
    let desk: VoyageDesk
    let nav: CardNav
    let fit: VoyageOpen.Fit

    var body: some View {
        let gap: CGFloat = 12, w = ((fit.main - gap * CGFloat(fit.columns - 1)) / CGFloat(fit.columns)).rounded(.down), h: CGFloat = fit.columns == 3 ? 155 : 128
        VStack(spacing: gap) {
            ForEach(Array(stride(from: 0, to: VoyageTheme.all.count, by: fit.columns)), id: \.self) { at in
                HStack(spacing: gap) { ForEach(VoyageTheme.all[at..<min(at + fit.columns, VoyageTheme.all.count)]) { tile($0, w, h) } }
            }
        }
    }

    private func tile(_ t: VoyageTheme, _ w: CGFloat, _ h: CGFloat) -> some View {
        let busy = desk.charting == t.id
        return CardButton(id: CardID(row: VoyageOpen.main, item: t.id), nav: nav, press: { _ in desk.begin(t) }) { lit in
            ZStack(alignment: .bottomLeading) {
                t.ground
                CardPicture(t.backdrop, width: w, height: h).frame(width: w, height: h)
                Theme.canvas.opacity(lit ? 0.28 : 0.42)
                LinearGradient(colors: [Theme.canvas.opacity(0.85), Theme.canvas.opacity(0.1)], startPoint: .bottomLeading, endPoint: .topTrailing).flipsForRightToLeftLayoutDirection(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(t.genre.map { tr($0) } ?? tr("Wildcard")).font(.system(size: 10, weight: .semibold)).kerning(1.4).textCase(.uppercase).foregroundStyle(t.colour)
                    Text(tr(t.label)).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(tr(t.tagline)).font(Typeface.small).foregroundStyle(Theme.ink.opacity(0.72)).lineLimit(2)
                }
                .lineLimit(1).minimumScaleFactor(0.85).multilineTextAlignment(.leading)
                .padding(.horizontal, 14).padding(.bottom, 12)
                .opacity(busy ? 0.35 : 1)
                if busy { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity) }
            }
            .frame(width: w, height: h)
            .clipShape(.rect(cornerRadius: Theme.cardRadius))
            .opacity(desk.charting == nil || busy ? 1 : 0.55)
            .lift(lit && desk.charting == nil, width: w)
            .animation(lit ? Motion.liftIn : Motion.liftOut, value: lit)
        }
        .disabled(desk.charting != nil)
        .accessibilityLabel("\(tr(t.label)). \(tr(t.tagline))")
    }
}

// MARK: The queue

/// The voyage's films in order, and how far it has come (route-rail.tsx).
private struct VoyageRail: View {
    let desk: VoyageDesk
    let nav: CardNav
    let voyage: Voyage
    let colour: Color
    let width: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let films = voyage.picked, sails = voyage.phase == .sailing, slots = max(voyage.length, films.count), gap: CGFloat = 5
        let w = min(52, ((width - gap * CGFloat(slots - 1)) / CGFloat(max(slots, 1))).rounded(.down))
        let done = Set(films.filter(desk.isDone).map(\.id)), now = sails ? films.firstIndex { !done.contains($0.id) } : films.count
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack { words; Spacer(minLength: 8); count(sails, done.count, films.count) }
                VStack(alignment: .leading, spacing: 4) { words; count(sails, done.count, films.count) }
            }
            HStack(spacing: gap) {
                ForEach(0..<slots, id: \.self) { i in
                    let m = films.indices.contains(i) ? films[i] : nil
                    ZStack {
                        Text(verbatim: counted(i + 1)).font(Typeface.caption.weight(.semibold)).foregroundStyle(Theme.inkSubtle).frame(width: w, height: w * 1.5).background(Theme.elevated)
                        if let m { film(m, w, done.contains(m.id), sails).id(m.id).transition(still ? .opacity : .scale(scale: 0.7).combined(with: .opacity)) }
                    }
                    .frame(width: w, height: w * 1.5)
                    .clipShape(.rect(cornerRadius: 7))
                    .overlay { RoundedRectangle(cornerRadius: 8.5).strokeBorder(colour, lineWidth: 1.5).padding(-2.5).opacity(i == now ? 1 : 0) }
                    .lift(m.map { sails && nav.lit(CardID(row: VoyageOpen.side, item: $0.id)).on } ?? false, width: 150)
                }
            }
            .padding(.horizontal, 2.5)
        }
    }

    private var words: some View { VoyageKicker(tr("Your queue")).fixedSize() }

    private func count(_ sails: Bool, _ done: Int, _ picked: Int) -> some View {
        Text(sails ? tr("{done} of {total} watched", ["done": done, "total": picked]) : tr("{done} of {total} picked", ["done": picked, "total": voyage.length]))
            .font(Typeface.small.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.inkMuted).contentTransition(.numericText()).fixedSize()
    }

    @ViewBuilder private func film(_ m: Meta, _ w: CGFloat, _ done: Bool, _ sails: Bool) -> some View {
        let share = done ? 0 : desk.progress(m)
        let picture = PosterPicture(title: TitleRef(m), width: w, height: w * 1.5).frame(width: w, height: w * 1.5)
            .overlay { if done { Color.black.opacity(0.45) } }
            .overlay(alignment: .topTrailing) { if done { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white).shadow(color: .black.opacity(0.7), radius: 2).padding(5) } }
            .overlay(alignment: .bottomLeading) {
                if share > 0 { ZStack(alignment: .leading) { Color.black.opacity(0.6); colour.frame(width: w * share) }.frame(height: 3) }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { desk.quay.set("slot \(m.id)", $0) }
        if sails {
            CardButton(id: CardID(row: VoyageOpen.side, item: m.id), nav: nav, press: { _ in desk.play(m) }) { _ in picture }.help(m.name).accessibilityLabel("\(tr("Play")) \(m.name)")
        } else {
            picture.help(m.name).accessibilityElement().accessibilityLabel(m.name)
        }
    }
}
