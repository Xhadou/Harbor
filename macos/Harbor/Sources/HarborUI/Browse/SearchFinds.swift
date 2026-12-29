import HarborKit
import SwiftUI

// What the search shows beside titles, and what it offers before anything is typed.

/// The person whose name was typed, large (person-top-match.tsx).
struct PersonTop: View {
    let person: PersonRef
    let nav: CardNav
    let open: () -> Void
    static let id = CardID(row: "top", item: "person")

    var body: some View {
        VStack(alignment: .leading, spacing: CardSizes.headGap) {
            Text(tr("Top match")).font(Typeface.heading).foregroundStyle(Theme.ink).frame(height: 22)
            CardButton(id: Self.id, nav: nav, press: { _ in open() }) { lit in
                HStack(spacing: 24) {
                    PersonPicture(name: person.name, photo: person.photo, width: 100, height: PersonCard.tall(100)).clipShape(.rect(cornerRadius: Theme.cardRadius)).lift(lit, width: 100)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: person.name).font(.system(size: 26, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2)
                        if let n = person.note, !n.isEmpty { Text(verbatim: n).font(Typeface.body).foregroundStyle(Theme.inkMuted).lineLimit(2) }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    HStack(spacing: 7) { Text(tr("Explore")); Image(systemName: "chevron.forward").font(.system(size: 11, weight: .bold)) }
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(.black).lineLimit(1).fixedSize()
                        .padding(.horizontal, 20).frame(height: 40).background(Theme.ink.opacity(lit ? 1 : 0.92), in: .capsule)
                }
                .padding(20)
                .background(Theme.fillWell, in: .rect(cornerRadius: Theme.panelRadius))
                .contentShape(Rectangle())
            }
            .accessibilityLabel(tr("Explore {name}", ["name": person.name]))
            .panelMenu { Button(tr("View details"), systemImage: "person.crop.circle", action: open) }
        }
        .padding(.horizontal, Theme.pageInset)
        .id("top")
    }
}

/// Film series by these words (collection-pane.tsx).
struct SeriesHits: View {
    let hits: [SeriesHit]
    let nav: CardNav
    let columns: Int
    let open: (SeriesHit) -> Void
    static let row = "collections"

    var body: some View {
        VStack(alignment: .leading, spacing: CardSizes.headGap) {
            RowHeading(title: tr("Collections"))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns), alignment: .leading, spacing: 12) {
                ForEach(hits) { h in
                    CardButton(id: CardID(row: Self.row, item: String(h.id)), nav: nav, press: { _ in open(h) }) { lit in
                        ZStack(alignment: .bottomLeading) {
                            h.art == nil ? Theme.raised : Theme.elevated
                            RemoteImage(h.art, width: 520, height: 104).frame(minWidth: 0, maxWidth: .infinity).frame(height: 104).clipped().opacity(lit ? 0.75 : 0.58)
                            LinearGradient(colors: [.black.opacity(0.1), .black.opacity(h.art == nil ? 0.3 : 0.8)], startPoint: .top, endPoint: .bottom)
                            HStack(spacing: 9) {
                                Image(systemName: "square.stack.fill").font(.system(size: 13)).foregroundStyle(.white.opacity(0.75))
                                Text(verbatim: h.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                            }
                            .padding(.horizontal, 16).padding(.bottom, 13)
                        }
                        .frame(height: 104)
                        .clipShape(.rect(cornerRadius: Theme.cardRadius))
                        .lift(lit, width: 420)
                        .animation(Motion.quick, value: lit)
                    }
                    .panelMenu { Button(tr("Open collection"), systemImage: "square.stack") { open(h) } }
                }
            }
            .padding(.horizontal, Theme.pageInset)
        }
        .id(Self.row)
    }
}

/// The profile's own addons by these words (addon-hits.tsx).
struct AddonFinds: View {
    let addons: [DirectoryAddon]
    let nav: CardNav
    let open: (DirectoryAddon) -> Void
    static let row = "addons"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RowHeading(title: tr("nav.addons"))
            VStack(spacing: 2) {
                ForEach(addons) { a in
                    CardButton(id: CardID(row: Self.row, item: a.id), nav: nav, press: { _ in open(a) }) { lit in
                        HStack(spacing: 14) {
                            AddonMark(addon: a.descriptor, size: 44)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 10) {
                                    Text(verbatim: a.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                                    Label(tr("Installed"), systemImage: "checkmark").font(Typeface.small).foregroundStyle(Theme.inkMuted)
                                }
                                if !a.description.isEmpty { Text(verbatim: a.description).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
                            }
                            .lineLimit(1)
                            Spacer(minLength: 12)
                            Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkSubtle)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.raised.opacity(lit ? 0.7 : 0)))
                        .contentShape(Rectangle())
                        .animation(Motion.quick, value: lit)
                    }
                }
            }
            .padding(.horizontal, Theme.pageInset - 12)
        }
        .id(Self.row)
    }
}

/// An anime character, and the anime they are in (character-group.tsx).
struct FranchiseFind: View {
    let model: AppModel
    let session: BrowseSession
    let character: CharacterHit
    let nav: CardNav
    let sizes: CardSizes
    static let row = "franchise"

    private var items: [TitleRef] { character.anime.map(TitleRef.init) }

    var body: some View {
        let w = sizes.poster
        VStack(alignment: .leading, spacing: CardSizes.headGap) {
            RowHeading(title: tr("Franchise"))
            HStack(spacing: 14) {
                PersonPicture(name: character.name, photo: character.picture, width: 48, height: 48).clipShape(.circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: character.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                    if let n = character.native { Text(verbatim: n).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
                }
                .lineLimit(1)
            }
            .padding(.horizontal, Theme.pageInset)
            Strip(row: Self.row, items: items, nav: nav, cell: w, height: w * 1.5 + 8 + CardSizes.words) { t, rect in
                model.open(t, from: rect.map { PageOrigin(rect: $0, art: t.poster) })
            } card: { t, _, lit in PosterCard(title: t, width: w, lit: lit, watched: session.isWatched(t)) }
        }
        .id(Self.row)
    }
}

// MARK: Before anything is typed

/// Buttons to the places of the app, and the TV guide (empty-state.tsx "Jump to").
struct JumpRow: View {
    let model: AppModel
    let nav: CardNav
    let guide: () -> Void
    static let row = "jump"

    static func places(_ model: AppModel) -> [Place] {
        [.home, .discover, .movies, .shows, .anime, .live, .calendar, .library, .addons].filter(model.places.contains)
    }

    static func line(_ model: AppModel) -> CardNav.Line { .init(row: row, items: places(model).map(\.rawValue) + (model.places.contains(.live) ? ["guide"] : [])) }

    var body: some View {
        VStack(alignment: .leading, spacing: CardSizes.headGap) {
            Text(tr("Jump to")).font(Typeface.heading).foregroundStyle(Theme.ink)
            FlowLine(spacing: 10) {
                ForEach(Self.places(model), id: \.self) { p in
                    chip(p.rawValue, p.title, { model.backToPlace(p) }) { PlaceIcon(place: p, size: 15) }
                }
                if model.places.contains(.live) { chip("guide", tr("TV Guide"), guide) { Image(systemName: "calendar.day.timeline.left") } }
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .id(Self.row)
    }

    private func chip(_ key: String, _ title: String, _ go: @escaping () -> Void, @ViewBuilder icon: () -> some View) -> some View {
        Button(action: go) { HStack(spacing: 8) { icon().font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted).frame(width: 18); Text(title) } }
            .buttonStyle(PillButton(large: true))
            .reached(nav, CardID(row: Self.row, item: key), go)
    }
}

/// Opens any well liked title (surprise-me.ts).
struct SurpriseMeButton: View {
    let model: AppModel
    let session: BrowseSession
    let nav: CardNav
    @State private var picking = false
    static let line = CardNav.Line(row: "surprise", items: ["me"])

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 9) {
                Image(systemName: "shuffle").font(.system(size: 12, weight: .semibold)).symbolEffect(.pulse, isActive: picking)
                Text(picking ? tr("Picking…") : tr("Surprise me")).contentTransition(.opacity)
            }
        }
        .buttonStyle(PillButton(large: true))
        .disabled(picking)
        .reached(nav, CardID(row: "surprise", item: "me"), pick)
        .animation(Motion.quick, value: picking)
        .frame(maxWidth: .infinity)
        .id("surprise")
    }

    private func pick() {
        guard !picking else { return }
        picking = true
        Task {
            let memory = SurpriseMemory(session.store), seen = session.seen
            let liked = model.extras.taste.taste.genres.filter { $0.value > 0 }.sorted { $0.value > $1.value }.prefix(3).map(\.key)
            let m = await session.browsing.surprise(leaves: memory.given.union(seen.ids).union(session.savedIds), liked: liked, hidesAnimation: !model.places.contains(.anime))
            picking = false
            guard let m, model.pages.last?.page == .search else { return }
            memory.add(m.id)
            model.open(TitleRef(m))
        }
    }
}
