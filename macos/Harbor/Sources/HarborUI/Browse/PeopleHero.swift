import HarborKit
import SwiftUI

/// The first of the list, large over pictures from their work (people-hero.tsx, people-hero-backdrop.tsx).
struct PeopleHero: View {
    let model: AppModel
    let nav: CardNav
    let person: RankedPerson
    let source: PeopleSource
    let stills: [String]
    let prizes: [String: Award]
    let peek: KnownPeek
    let active: Bool
    @State private var shown = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.windowWidth) private var windowWidth

    static let row = "first", worksRow = "firstWorks"
    private static let height: CGFloat = 540

    var body: some View {
        let narrow = windowWidth < 860
        ZStack(alignment: .bottomLeading) {
            backdrop
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .bottom, spacing: 24) {
                    CardButton(id: CardID(row: Self.row, item: "photo"), nav: nav, press: open) { lit in
                        PersonPicture(name: person.name, photo: person.photo, width: 128, height: 188)
                            .clipShape(.rect(cornerRadius: Theme.cardRadius)).lift(lit, width: 128)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text(eyebrow).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkMuted)
                        Text(person.name).font(.system(size: narrow ? 38 : 56, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.6)
                        HStack(spacing: 6) {
                            Text(Words.current.text(person.department.one))
                            PersonMovement(movement: person.movement, worded: true)
                        }
                        .font(Typeface.lead).foregroundStyle(Theme.inkMuted)
                    }
                    .padding(.bottom, 4)
                }
                if !person.knownFor.isEmpty {
                    KnownStrip(model: model, nav: nav, row: Self.worksRow, titles: Self.works(person), prizes: prizes, width: 72, peek: peek).id(Self.worksRow)
                }
                ArtAction(id: CardID(row: Self.row, item: "view"), nav: nav, primary: true, title: tr("View {name}", ["name": person.name]), symbol: "person.fill") { open(nil) }
                    .padding(.top, 4)
            }
            .padding(.horizontal, Theme.pageInset)
            .padding(.bottom, 30)
            .id(Self.row)
        }
        .frame(height: Self.height)
        .overlay(alignment: .bottom) { Theme.canvas.frame(height: 3).offset(y: 1).allowsHitTesting(false) }
        .task(id: "\(active)|\(stills.joined())") { await turn() }
        .accessibilityElement(children: .contain)
    }

    static func works(_ p: RankedPerson) -> [TitleRef] { p.knownFor.prefix(6).map(TitleRef.init) }

    private var backdrop: some View {
        ZStack {
            Theme.canvas
            if stills.isEmpty {
                RemoteImage(person.knownFor.lazy.compactMap(\.poster).first ?? person.photo, width: 320, height: 200)
                    .frame(minWidth: 0, maxWidth: .infinity).frame(height: Self.height).scaleEffect(1.2).blur(radius: 60).opacity(0.42).transition(.opacity)
            } else {
                let still = stills[shown % stills.count]
                RemoteImage(still, width: 1280, height: Self.height)
                    .frame(minWidth: 0, maxWidth: .infinity).frame(height: Self.height).clipped().opacity(0.6)
                    .id(still).zIndex(Double(shown + 1))
                    // The last one waits under the next until it is wholly there, or the page would go dark between them.
                    .transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(.easeInOut(duration: 0.8).delay(1.6))))
            }
            HeroShade().zIndex(.greatestFiniteMagnitude)
        }
        .frame(height: Self.height)
        .clipped()
        .overlay { LinearGradient(colors: [Theme.canvas.opacity(0.8), .clear], startPoint: .leading, endPoint: .trailing) }
        .underSidebar()
        .accessibilityHidden(true)
    }

    /// Another picture every seven seconds, once it is there to be shown; one that can't be had is passed over.
    private func turn() async {
        guard active, stills.count > 1 else { return }
        if await picture(shown) == nil { await next() }
        guard !reduceMotion else { return }
        while (try? await Task.sleep(for: .seconds(7))) != nil { await next() }
    }

    private func next() async {
        for step in 1..<stills.count where await picture(shown + step) != nil {
            if Task.isCancelled { return }
            return withAnimation(.easeInOut(duration: 1.8)) { shown += step }
        }
    }

    private func picture(_ n: Int) async -> CGImage? { await ImageCache.shared.image(stills[n % stills.count], pixels: ImageCache.bucket(2560)) }

    private func open(_ rect: CGRect?) {
        model.open(.person(PersonRef(person)), from: rect.map { PageOrigin(rect: $0, art: person.photo, aspect: 188 / 128) })
    }

    private var eyebrow: String {
        switch source {
        case .trending: tr("Trending now")
        case .tmdb: tr("Most popular")
        case .consensus: tr("Consensus #1")
        }
    }
}

/// Against last week's list.
struct PersonMovement: View {
    let movement: RankedPerson.Movement?
    /// In a sentence, on the first of them, where a fall isn't told.
    var worded = false

    var body: some View {
        switch movement {
        case .new: Text("·"); Text(tr("New to the chart")).foregroundStyle(Theme.ink)
        case .moved(let n) where worded:
            if n > 0 { Text("·"); Text(tr("Up {n} spots this week", ["n": n])) }
        case .moved(let n) where n != 0:
            Text("·")
            HStack(spacing: 2) {
                Image(systemName: n > 0 ? "arrow.up" : "arrow.down").font(.system(size: 9, weight: .bold))
                Text(verbatim: "\(abs(n))").monospacedDigit()
            }
            .help(n > 0 ? tr("Up {n} spots this week", ["n": n]) : tr("Down {n} this week", ["n": -n]))
        default: EmptyView()
        }
    }
}
