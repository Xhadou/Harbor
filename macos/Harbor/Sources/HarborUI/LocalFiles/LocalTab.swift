import HarborKit
import Observation
import SwiftUI

@MainActor
@Observable
final class LocalModel {
    var shelf: ServerShelf { didSet { if shelf != oldValue { shelf.keep(store, section: "local", profile: profile) } } }
    /// Picking several cards.
    var selecting = false { didSet { if !selecting { picked = []; last = nil } } }
    var picked: Set<String> = []
    private(set) var carries: [LocalLibrary.Carry] = []
    @ObservationIgnored private var last: String?
    @ObservationIgnored private let store: Store
    @ObservationIgnored private let profile: String
    @ObservationIgnored private var made: (key: [AnyHashable], groups: [LocalGroup])?

    init(store: Store, profile: String) {
        self.store = store; self.profile = profile
        shelf = ServerShelf(store, section: "local", profile: profile)
    }

    func groups(_ l: LocalFiles) -> [LocalGroup] {
        let key: [AnyHashable] = [shelf, l.revision]
        if let made, made.key == key { return made.groups }
        let g = shelf.shown(l.groups)
        made = (key, g)
        return g
    }

    /// One more or one less; with Shift, everything from the one before.
    func pick(_ id: String, through list: [LocalGroup], range: Bool) {
        let ids = list.map(\.id)
        if range, let last, let a = ids.firstIndex(of: last), let b = ids.firstIndex(of: id) { picked.formUnion(ids[min(a, b)...max(a, b)]) }
        else if picked.remove(id) == nil { picked.insert(id) }
        last = id
    }

    func readCarries(_ model: AppModel) async {
        let found = await model.localCarries()
        guard found != carries else { return }
        withAnimation(Motion.quick) { carries = found }
    }
}

/// The library's Local page (local-tab.tsx).
struct LocalTab: View {
    let model: AppModel
    let session: BrowseSession
    let nav: CardNav
    let shelves: HomeShelves
    let sizes: CardSizes
    @FocusState private var searching: Bool
    @Environment(\.cardLook) private var look
    static let carryRow = "local-continue"

    private var local: LocalFiles { model.local }
    private var page: LocalModel {
        if let m = shelves.local { return m }
        let m = LocalModel(store: model.store, profile: session.profile.syncId)
        shelves.local = m
        return m
    }

    var body: some View {
        let page = page, all = local.groups, list = page.groups(local)
        VStack(alignment: .leading, spacing: 0) {
            if !local.ready {
                Color.clear.frame(height: 1)
            } else if all.isEmpty {
                nothing
                .transition(.opacity)
            } else {
                controls(page, all).padding(.top, 24)
                if page.selecting { bulk(page, list).padding(.top, 16).transition(.opacity) } else { review(all) }
                if !page.selecting, !page.carries.isEmpty { carry(page.carries).padding(.top, 30).transition(.opacity) }
                titles(page, all, list).padding(.top, 26)
            }
        }
        .animation(Motion.quick, value: page.selecting)
        .animation(Motion.quick, value: all.isEmpty)
        .onChange(of: searching) { _, on in shelves.typing = on }
        .onAppear {
            shelves.titles[.local] = { [local, page] in page.groups(local).map(\.ref) }
            shelves.lines[.local] = { [local, page] in lines(local, page) }
        }
        .onDisappear { shelves.typing = false; page.selecting = false }
        .background { if page.selecting { Button("") { page.selecting = false }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) } }
        .task(id: "\(local.revision)|\(model.playback == nil)") { if model.playback == nil { await model.progressSaved(); await page.readCarries(model) } }
        .task { await model.catchUpFolders() }
    }

    private func lines(_ local: LocalFiles, _ page: LocalModel) -> [CardNav.Line] {
        let grid = CardNav.Line(row: "local", items: page.groups(local).map(\.id), columns: sizes.columns)
        return page.selecting || page.carries.isEmpty ? [grid] : [CardNav.Line(row: Self.carryRow, items: page.carries.map(\.file.id)), grid]
    }

    private var nothing: some View {
        let add: (title: String, run: () -> Void)? = local.step == nil ? (tr("Choose folder"), { model.addFolder() }) : nil
        return VStack(spacing: 20) {
            PageNote(symbol: "externaldrive", title: tr("Add files from your computer"),
                     text: tr("Point Harbor at a folder. We scan it for movies and shows, parse titles from filenames, and enrich them with TMDB so they look the same as everything else here. We just remember the path; nothing is copied or moved."),
                     action: add)
            progress
        }
    }

    // MARK: Controls

    private func controls(_ page: LocalModel, _ all: [LocalGroup]) -> some View {
        @Bindable var page = page
        let genres = ServerShelf.genres(all)
        return FlowLine(spacing: 12) {
            PillPicker(counted: [(ServerShelf.Kind.all, tr("All"), all.count), (.movie, tr("Movies"), all.count { !$0.isShow }), (.series, tr("Shows"), all.count { $0.isShow })],
                       value: Binding(get: { page.shelf.kind }, set: { k in withAnimation(Motion.quick) { page.shelf.kind = k } }))
            PageSearchField(prompt: tr("Search title…"), text: $page.shelf.text, focus: $searching).frame(width: 170)
            if !genres.isEmpty { GenrePicker(all: genres, picked: Binding(get: { page.shelf.genres }, set: { g in withAnimation(Motion.quick) { page.shelf.genres = g } })) }
            ShelfSort(shelf: $page.shelf)
            if !local.library.folders.isEmpty { Button(tr("Folders"), action: model.showFolders).buttonStyle(PillButton(large: true)) }
            Button(page.selecting ? tr("Done") : tr("Select")) { page.selecting.toggle() }.buttonStyle(PillButton(on: page.selecting, large: true))
            if local.step == nil, local.writing == nil {
                Button(action: model.addFolder) { Label(tr("Add folder"), systemImage: "folder.badge.plus") }.buttonStyle(PillButton(large: true)).transition(.opacity)
            } else { progress }
        }
        .padding(.horizontal, Theme.pageInset)
    }

    @ViewBuilder private var progress: some View {
        let words = local.step.map { "\($0.done.formatted()) / \($0.total.formatted())" } ?? local.writing.map { tr("Exporting {done}/{total}…", ["done": $0.done, "total": $0.total]) }
        if let words {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(words).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(Theme.inkMuted)
            }
            .frame(height: 34)
            .transition(.opacity)
        }
    }

    private func bulk(_ page: LocalModel, _ list: [LocalGroup]) -> some View {
        let ids = Set(list.map(\.id)), some = local.groups.filter { page.picked.contains($0.id) }
        return FlowLine(spacing: 10) {
            Text(page.picked.count == 1 ? tr("1 selected") : tr("{n} selected", ["n": page.picked.count])).font(Typeface.body).monospacedDigit().foregroundStyle(Theme.ink).frame(height: 30).padding(.trailing, 6)
            Button(!ids.isEmpty && ids.isSubset(of: page.picked) ? tr("Deselect all") : tr("Select all")) { page.picked = ids.isSubset(of: page.picked) ? page.picked.subtracting(ids) : page.picked.union(ids) }
            Button(tr("Invert")) { page.picked = page.picked.symmetricDifference(ids) }
            Button(tr("Export")) { model.exportLocal(some) }.disabled(some.isEmpty || local.writing != nil)
            Button(tr("Remove")) { model.removeLocal(some) { page.selecting = false } }.disabled(some.isEmpty)
            Button(tr("Cancel")) { page.selecting = false }
        }
        .buttonStyle(PillButton())
        .padding(.horizontal, Theme.pageInset)
    }

    @ViewBuilder private func review(_ all: [LocalGroup]) -> some View {
        let unsure = all.filter { $0.files.contains { $0.needsReview == true } }
        if unsure.count > model.setting("localReviewDismissedCount")?.looseInt ?? 0, let first = unsure.first {
            ReviewNote(count: unsure.count, review: { model.identify(first) }, dismiss: { withAnimation(Motion.quick) { model.change("localReviewDismissedCount", JSON(unsure.count)) } })
                .padding(.horizontal, Theme.pageInset).padding(.top, 20).transition(.opacity)
        }
    }

    // MARK: Carrying on

    private func carry(_ list: [LocalLibrary.Carry]) -> some View {
        let items = list.map { c in
            var t = c.file.ref
            t.id = c.file.id
            t.background = c.file.localArt?.backdrop.map { $0.hasPrefix("/") ? URL(filePath: $0).absoluteString : $0 } ?? c.file.ref.backdrop ?? c.file.art
            return ContinueItem(title: t, videoId: c.file.videoId, offsetMs: c.offsetMs, durationMs: c.durationMs, season: c.file.season, episode: c.file.episode)
        }
        let opens = look.previews && model.browse?.isKid == false ? ContinueCard.opens(sizes.wide) : nil
        return VStack(alignment: .leading, spacing: CardSizes.headGap) {
            RowHeading(title: tr("Continue Watching"))
            Strip(row: Self.carryRow, items: items, nav: nav, cell: sizes.wide, height: sizes.wide * 9 / 16 + 8 + CardSizes.words, opens: opens) { item, _ in nav.previews.stop(); go(on: item) } card: { item, _, lit in
                let known = local.library.files.first { $0.id == item.id && $0.isKnown }
                ContinueCard(item: item, width: sizes.wide, lit: lit, open: opens.flatMap { nav.previews.open == CardID(row: Self.carryRow, item: item.id) ? .init(previews: nav.previews, width: $0) : nil },
                             play: { go(on: item) }, more: known.map { f in { model.open(f.ref) } })
                    .overlay(alignment: .topLeading) { if item.title.background == nil { NoPicture(lit: lit).frame(width: sizes.wide, height: sizes.wide * 9 / 16) } }
                    .panelMenu {
                        Button(tr("Resume"), systemImage: "play") { go(on: item) }
                        if let f = local.library.files.first(where: { $0.id == item.id }) {
                            if f.isKnown { Button(tr("View details"), systemImage: "info.circle") { model.open(f.ref) } }
                            Button(tr("Show in folder"), systemImage: "folder") { model.showInFinder(f) }
                        }
                    }
            }
            .onChange(of: opens == nil ? [] : items, initial: true) { _, list in
                nav.previews.model = model
                nav.previews.kinds[Self.carryRow] = .init(title: { id in list.first { $0.id == id }?.title }, plays: false)
            }
            .onDisappear { if nav.previews.open?.row == Self.carryRow { nav.previews.stop() } }
        }
        .id(Self.carryRow)
    }

    private func go(on item: ContinueItem) {
        guard let f = local.library.files.first(where: { $0.id == item.id }) else { return }
        model.playLocal(f, startMs: model.flag("resumePlayback") && item.offsetMs > 5_000 ? item.offsetMs : nil)
    }

    // MARK: Titles

    @ViewBuilder private func titles(_ page: LocalModel, _ all: [LocalGroup], _ list: [LocalGroup]) -> some View {
        if list.isEmpty {
            PageNote(symbol: "line.3.horizontal.decrease", title: tr("No matches for these filters."),
                     text: page.shelf.genres.isEmpty ? tr("Try another word, or show everything.") : tr("Genres are only recorded for files scanned after this feature was added — re-add a folder to pick them up."),
                     action: (tr("Show everything"), { withAnimation(Motion.quick) { page.shelf = ServerShelf() } }))
        } else {
            VStack(alignment: .leading, spacing: 16) {
                let shown = list.reduce(0) { $0 + $1.files.count }, total = local.library.files.count
                Text(total == 1 ? tr("{shown} of {total} file from your computer", ["shown": shown, "total": total]) : tr("{shown} of {total} files from your computer", ["shown": shown, "total": total]))
                    .font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkSubtle)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(sizes.gridPoster), spacing: CardSizes.gridGap, alignment: .top), count: sizes.columns), alignment: .leading, spacing: 24) {
                    ForEach(list) { card($0, page, list) }
                }
            }
            .padding(.horizontal, Theme.pageInset)
        }
    }

    private func card(_ g: LocalGroup, _ page: LocalModel, _ list: [LocalGroup]) -> some View {
        let w = sizes.gridPoster, on = page.picked.contains(g.id)
        var shown = g.ref
        shown.poster = g.head.art ?? shown.poster
        return CardButton(id: CardID(row: "local", item: g.id), nav: nav, press: { _ in
            if page.selecting { page.pick(g.id, through: list, range: NSEvent.modifierFlags.contains(.shift)) } else { model.openLocal(g) }
        }) { lit in
            PosterCard(title: shown, width: w, lit: lit, watched: !g.isShow && session.isWatched(g.ref), caption: caption(g), badge: page.selecting ? nil : g.head.resolution?.uppercased() ?? tr("local"))
                .overlay(alignment: .top) {
                    ZStack {
                        if shown.poster == nil { NoPicture(lit: lit) }
                        if !page.selecting { CardPlay(lit: lit) }
                        tags(g, hidden: page.selecting)
                    }
                    .frame(width: w, height: w * 1.5)
                    .modifier(WithLift(on: lit, width: w))
                }
                .frame(height: look.height(poster: w * 1.5), alignment: .top)
                // The awards would lie under the tags and the buttons.
                .environment(\.cardDesk, nil)
                .overlay(alignment: .topLeading) {
                    if page.selecting {
                        Image(systemName: on ? "checkmark" : "").font(.system(size: 12, weight: .bold)).foregroundStyle(.black)
                            .frame(width: 26, height: 26).background(on ? AnyShapeStyle(.white) : AnyShapeStyle(.black.opacity(0.55)), in: .circle).padding(10).transition(.opacity)
                    }
                }
                .opacity(page.selecting && !on ? 0.6 : 1)
                .animation(Motion.quick, value: on)
        }
        .accessibilityAddTraits(on ? .isSelected : [])
        .overlay(alignment: .topTrailing) { if !page.selecting { CardTools(nav: nav, id: CardID(row: "local", item: g.id), tools: tools(g)) { menu(g) } } }
        .panelMenu { if !page.selecting { menu(g) } }
    }

    /// What the file is, on its picture: how many of it there are, and that nobody knows what it is.
    private func tags(_ g: LocalGroup, hidden: Bool) -> some View {
        let n = g.isShow ? g.episodes.count : g.files.count
        return HStack(spacing: 0) {
            if !hidden, g.files.contains(where: { $0.needsReview == true }) { CardTag(symbol: "questionmark", text: tr("review")).transition(.opacity) }
            Spacer(minLength: 0)
            if !hidden, n > 1 { CardTag(symbol: g.isShow ? "play.rectangle.on.rectangle" : "square.stack", text: n.formatted()).transition(.opacity) }
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
        .animation(Motion.quick, value: hidden)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func tools(_ g: LocalGroup) -> [CardTool] {
        var out: [CardTool] = []
        if g.head.isKnown { out.append(CardTool("info", tr("Open details")) { model.open(g.ref) }) }
        out.append(CardTool("wand.and.sparkles", tr("Fix match")) { model.identify(g) })
        if g.head.tmdbId != nil { out.append(CardTool("square.and.arrow.down", tr("Export .nfo and artwork")) { model.exportLocal([g]) }) }
        out.append(CardTool("trash", g.files.count == 1 ? tr("Remove from library; keep file") : tr("Remove {count} entries from library; keep files", ["count": g.files.count])) { model.removeLocal([g]) })
        return out
    }

    @ViewBuilder private func menu(_ g: LocalGroup) -> some View {
        Button(g.isShow ? tr("Choose episode") : g.files.count > 1 ? tr("Choose version") : tr("Play this file"), systemImage: "play") { model.openLocal(g) }
        if g.files.count == 1 { Button(tr("Show in folder"), systemImage: "folder") { model.showInFinder(g.files[0]) } }
        if g.head.isKnown { Button(tr("View details"), systemImage: "info.circle") { model.open(g.ref) } }
        Button(tr("Fix match"), systemImage: "wand.and.sparkles") { model.identify(g) }
        if g.head.tmdbId != nil { Button(tr("Export .nfo and artwork"), systemImage: "square.and.arrow.down") { model.exportLocal([g]) } }
        PanelRule()
        Button(g.files.count == 1 ? tr("Remove from library; keep file") : tr("Remove {count} entries from library; keep files", ["count": g.files.count]), systemImage: "trash", role: .destructive) { model.removeLocal([g]) }
    }

    private func caption(_ g: LocalGroup) -> String {
        let f = g.head
        var parts = [f.year.map(String.init)]
        if g.isShow {
            let n = g.episodes.count
            if n == 1, let s = f.season, let e = f.episode { parts.append(tr("S{s} E{e}", ["s": s, "e": e])) } else { parts.append(episodeCount(n)) }
        } else if g.files.count > 1 { parts.append(tr("{n} versions", ["n": g.files.count])) }
        return parts.compactMap { $0 }.joined(separator: " · ")
    }
}

/// On a card of a file nobody has a picture of.
struct NoPicture: View {
    let lit: Bool
    var body: some View { Image(systemName: "film").font(.system(size: 30, weight: .light)).foregroundStyle(Theme.inkSubtle).scaleEffect(lit ? 1.08 : 1).animation(Motion.quick, value: lit).allowsHitTesting(false).accessibilityHidden(true) }
}

extension AppModel {
    /// What of the disk is in progress: by the profile's own places, and by those only this Mac has.
    func localCarries() async -> [LocalLibrary.Carry] {
        guard let p = active, !local.library.files.isEmpty else { return [] }
        let items = privateWatching ? await vault.privatePlaces(p.syncId) : library.filter { !$0.removed || $0.temp }
        let lib = local.library, places = local.places.places
        var watched: [LocalLibrary.Watched] = lib.files.compactMap { f in f.isKnown ? nil : places[f.id].map { .init(file: f, place: $0) } }
        for i in items {
            guard let s = i.state, s.timeOffset > 0, s.duration > 0 else { continue }
            let movie = i.type == "movie", at = movie ? nil : seasonEpisode(i.id, s.videoId)
            let identity = ServerIdentity(ids: ids(TitleRef(i)), season: movie ? nil : s.season ?? at?.season, episode: movie ? nil : s.episode ?? at?.episode)
            guard let f = lib.files(of: identity, movie ? .movie : .series).first else { continue }
            watched.append(.init(file: f, place: .init(offsetMs: s.timeOffset, durationMs: s.duration, at: i.mtimeMs)))
        }
        return lib.carryOn(watched, point: point("tt"))
    }
}
