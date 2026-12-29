import HarborKit
import PhotosUI
import SwiftUI

/// A collection being made or changed: its name, its picture, and its titles in the order they are dragged to.
/// Nothing is written until Done.
struct CollectionEditor: View {
    let draft: CollectionDraft
    @State private var held: CollectionDraft.Held
    @State private var problem: String?
    @State private var leaving = false
    @State private var adding = false
    @State private var saved = false
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @FocusState private var naming: Bool

    init(draft: CollectionDraft) { self.draft = draft; _held = State(initialValue: draft.held) }

    private var dirty: Bool { held != draft.held }
    private var full: Bool { held.items.count >= MyCollections.mostItems }

    var body: some View {
        NavigationStack {
            List {
                if let problem { Label(problem, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(Theme.danger) }
                Section {
                    TextField(tr("Name this collection"), text: $held.name).font(.title3.weight(.semibold)).focused($naming).submitLabel(.done)
                    TextField(tr("Description"), text: $held.about, axis: .vertical).lineLimit(1...5)
                }
                titles
                Section {
                    PictureLine(name: tr("Cover image"), picture: $held.cover, size: .cover)
                    PictureLine(name: tr("Background"), picture: $held.background, size: .page)
                }
                Section(tr("Show as a row on")) {
                    ForEach(CollectionPages.offered(Set(app.places)), id: \.self) { p in
                        let full = !held.pages.contains(p) && app.isFull(p, for: draft.of)
                        Toggle(isOn: Binding { held.pages.contains(p) } set: { if $0 { held.pages.insert(p) } else { held.pages.remove(p) } }) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(CollectionWords.page(p))
                                if full { Text(CollectionWords.why(.pageFull)).font(.footnote).foregroundStyle(Theme.inkMuted) }
                            }
                        }
                        .disabled(full)
                    }
                }
                if let id = draft.of, let c = app.browse?.mine.first(where: { $0.id == id }) {
                    Section { Button(tr("Delete collection"), role: .destructive) { dismiss(); Way.shared.leave(.collection(id)); app.takeAway(c) }.frame(maxWidth: .infinity) }
                }
            }
            .environment(\.editMode, .constant(.active)).tint(Theme.ink).toggleStyle(SwitchToggleStyle(tint: .green))
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(draft.of == nil ? tr("New collection") : tr("Edit collection")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("common.cancel"), systemImage: "xmark") { if dirty { leaving = true } else { dismiss() } }
                    .confirmationDialog(tr("Leave without saving?"), isPresented: $leaving, titleVisibility: .visible) {
                        Button(tr("Discard"), role: .destructive) { dismiss() }
                        Button(tr("Keep editing"), role: .cancel) {}
                    } message: { Text(tr("Your changes to this collection aren't saved yet. They'll be lost if you leave now.")) }
                }
                ToolbarItem(placement: .confirmationAction) { Button(tr("Done"), systemImage: "checkmark", action: save).tint(.white).foregroundStyle(.black).disabled(draft.of != nil && !dirty) }
            }
            .navigationDestination(isPresented: $adding) { AddTitles(items: $held.items) }
        }
        .interactiveDismissDisabled(dirty).presentationDragIndicator(.visible).preferredColorScheme(.dark)
        .animation(Motion.quick, value: problem).sensoryFeedback(.success, trigger: saved)
        .onAppear { if draft.of == nil, held.name.isEmpty { naming = true } }
    }

    @ViewBuilder private var titles: some View {
        // What a PIN holds isn't shown here either, and stays in the collection as it is.
        let locked = app.heldPlaces, open = held.items.filter { $0.isOpen(locked) }
        Section {
            Button { naming = false; adding = true } label: {
                HStack { Label(tr("Add titles"), systemImage: "plus"); Spacer(); Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(Theme.inkSubtle) }.contentShape(.rect)
            }
            .disabled(full)
            ForEach(open) { i in
                HStack(spacing: 12) {
                    Art(url: i.poster, side: 66).frame(width: 44, height: 66).clipShape(.rect(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: i.name).font(.body).lineLimit(2)
                        Text(CollectionWords.kind(i.type)).font(.footnote).foregroundStyle(Theme.inkMuted)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            .onMove { held.items.move($0, to: $1, behind: locked) }
            .onDelete { held.items.remove($0, behind: locked) }
            if open.count > 1 { Toggle(tr("Number the titles"), isOn: $held.numbered) }
        } header: { Text(tr("Titles")) } footer: {
            // Where some aren't shown, no number is said that can't be counted here.
            if full { Text(open.count < held.items.count ? CollectionWords.why(.full) : tr("{n} / {max} titles", ["n": held.items.count, "max": MyCollections.mostItems])) }
        }
    }

    private func save() {
        guard let b = app.browse else { return dismiss() }
        do throws(MyCollections.Failure) {
            let name = try draft.write(held, b.collections, b.collectionRows)
            withAnimation(Motion.open) { b.reloadCollections() }
            app.collectionsOnHome()
            b.refresh(held.pages.union(draft.held.pages))
            saved = true
            app.say(draft.of != nil ? tr("Saved") : draft.adding == nil ? tr("Created \"{name}\"", ["name": name]) : tr("Added to \"{name}\"", ["name": name]), "rectangle.stack")
            dismiss()
        } catch { problem = error == .full && draft.of == nil ? tr("You have reached {max} collections. Remove one to make room.", ["max": MyCollections.most]) : CollectionWords.why(error) }
    }
}

extension CollectionDraft {
    /// Makes it, or changes the one it is of, and puts it on the pages chosen; its name as it was stored. A new one goes by
    /// this draft's own id, so pressed twice it is one.
    @MainActor func write(_ held: Held, _ all: MyCollections, _ rows: CollectionRows) throws(MyCollections.Failure) -> String {
        let id = of ?? self.id.uuidString.lowercased(), there = all.collection(id)
        if of != nil, there == nil { throw .missing }
        if there == nil, all.all.count >= MyCollections.most { throw .full }
        var c = there ?? TitleCollection(id: id)
        c.name = held.name.trimmingCharacters(in: .whitespaces).isEmpty ? tr("Untitled collection") : held.name
        c.description = held.about; c.tags = held.tags; c.numbered = held.numbered; c.coverImage = held.cover; c.bgImage = held.background; c.items = held.items
        // Asked first, or the collection would be saved and its row not.
        let known = all.all.map(\.id) + (there == nil ? [id] : []), had = rows.pages(with: id)
        try rows.check(id, on: held.pages, known: known)
        try all.save(c)
        for p in CollectionRows.Page.allCases where had.contains(p) != held.pages.contains(p) { _ = try rows.set(id, on: p, held.pages.contains(p), known: known) }
        return c.name
    }
}

/// One of a collection's two pictures, from the phone's own photos.
private struct PictureLine: View {
    let name: String
    @Binding var picture: String?
    let size: CoverFile.Size
    @State private var chosen: PhotosPickerItem?
    @State private var busy = false
    @State private var failed = false

    var body: some View {
        HStack(spacing: 14) {
            PhotosPicker(selection: $chosen, matching: .images) {
                HStack(spacing: 14) {
                    RoundedRectangle(cornerRadius: 8).fill(.fill.tertiary).frame(width: 96, height: 54)
                        .overlay { if busy { ProgressView() } else if let picture { Art(url: picture, side: 96).transition(.opacity) } else { Image(systemName: "photo").foregroundStyle(Theme.inkMuted) } }
                        .clipShape(.rect(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).foregroundStyle(Theme.ink)
                        Text(failed ? tr("That picture couldn't be read. Choose another one.") : picture == nil ? tr("From your photos") : tr("Change")).font(.footnote).foregroundStyle(failed ? Theme.danger : Theme.inkMuted)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if picture != nil {
                Button(tr("Remove {name}", ["name": name]), systemImage: "xmark.circle.fill") { withAnimation(Motion.quick) { picture = nil } }.labelStyle(.iconOnly).foregroundStyle(Theme.inkMuted).frame(width: 44, height: 44).contentShape(.rect).buttonStyle(.plain)
            }
        }
        .task(id: chosen) {
            guard let chosen else { return }
            busy = true; failed = false
            let made: String? = if let d = try? await chosen.loadTransferable(type: Data.self) { await CoverFile.address(d, size) } else { nil }
            guard !Task.isCancelled else { return }
            withAnimation(Motion.quick) { busy = false; if let made { picture = made } else { failed = true } }
            self.chosen = nil
        }
    }
}

extension CollectionSearch {
    /// What is listed keeps its place while more is found: nothing moves away under a finger.
    static func grown(_ here: [TitleRef], with found: [TitleRef]) -> [TitleRef] {
        let there = Set(here.map(\.id))
        return here + found.filter { !there.contains($0.id) }
    }
}

extension AppModel {
    /// No room on a page for this collection, or for a new one.
    func isFull(_ page: CollectionRows.Page, for id: String?) -> Bool { browse.map { $0.collectionRows.isFull(page, for: id ?? "", of: $0.mine.map(\.id)) } ?? false }
}

/// Films and shows found by name, each put in or taken out by a press; before anything is typed, the watchlist's.
private struct AddTitles: View {
    @Binding var items: [TitleCollection.Item]
    @State private var text = ""
    @State private var finds = TitleFinds()
    @State private var again = 0
    @Environment(AppModel.self) private var app

    private struct Asked: Equatable { let text: String, on: Bool, again: Int }

    private var saved: [TitleRef] { app.browse.map { b in b.savedEntries.map { TitleRef($0.item) }.filter { !$0.held(by: app.heldPlaces) }.prefix(60).map { $0 } } ?? [] }

    var body: some View {
        let own = finds.state == .idle ? saved : [], hits = finds.hits.filter { !$0.held(by: app.heldPlaces) }, state = finds.state
        List {
            if !own.isEmpty { Section { ForEach(own) { line($0) } } header: { ListHead(tr("Watchlist")) } }
            ForEach(hits) { line($0) }
            if state == .looking, hits.isEmpty { ForEach(0..<6, id: \.self) { _ in LineWaiting() }.plainLine() }
        }
        .pageList().environment(\.editMode, .constant(.inactive))
        .overlay {
            if hits.isEmpty, own.isEmpty, state != .looking {
                if state == .failed { Failed(why: .unreachable) { again += 1 } }
                else if state == .done { Nothing(symbol: "magnifyingglass", title: tr("Nothing found for \"{q}\"", ["q": text]), text: tr("Check the spelling, or try fewer words.")) } else { Nothing(symbol: "magnifyingglass", title: tr("Search movies and shows to add")) }
            }
        }
        .navigationTitle(tr("Add titles")).navigationBarTitleDisplayMode(.inline).navigationSubtitle(titleCount(items.count { $0.isOpen(app.heldPlaces) }))
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("Search")).autocorrectionDisabled()
        .sensoryFeedback(.impact(weight: .light), trigger: items.count)
        .task(id: Asked(text: text, on: Reach.shared.on, again: again)) { if let b = app.browse { await finds.look(text, b, app.heldPlaces) } }
    }

    private func line(_ t: TitleRef) -> some View {
        let on = items.contains { $0.id == t.id }, full = !on && items.count >= MyCollections.mostItems
        return Button { toggle(t) } label: {
            HStack(spacing: 14) {
                LineLook(name: t.name, line: LineWords.of(t)) { PosterArt(title: t, side: 90).frame(width: LineSize.picture, height: LineSize.picture * 1.5).clipShape(.rect(cornerRadius: 8)) } under: {}
                Image(systemName: on ? "checkmark.circle.fill" : "plus.circle").font(.title2).foregroundStyle(on ? Theme.ink : Theme.inkMuted).contentTransition(.symbolEffect(.replace))
            }
        }
        .buttonStyle(.plain).disabled(full).opacity(full ? 0.4 : 1).accessibilityAddTraits(on ? .isSelected : []).plainLine()
    }

    private func toggle(_ t: TitleRef) {
        withAnimation(Motion.quick) { if let at = items.firstIndex(where: { $0.id == t.id }) { items.remove(at: at) } else { items.append(.init(ref: t)) } }
    }
}

/// The films and shows of a name, for adding them.
@MainActor
@Observable
final class TitleFinds {
    enum Looking { case idle, looking, done, failed }
    private(set) var hits: [TitleRef] = []
    private(set) var state = Looking.idle
    @ObservationIgnored private var search: TitleSearch?

    /// Called off by whoever asks, when the words change.
    func look(_ text: String, _ b: BrowseSession, _ held: Set<Place> = []) async {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard q.count > 1 else { return withAnimation(Motion.quick) { hits = []; state = .idle } }
        guard Reach.shared.on else { return withAnimation(Motion.quick) { hits = []; state = .failed } }
        let failed = state == .failed
        withAnimation(Motion.quick) { state = .looking }
        guard (try? await Task.sleep(for: .milliseconds(350))) != nil else { return }
        let search = search ?? TitleSearch(browsing: b.browsing(held), addons: b.descriptors)
        self.search = search
        await search.type(q)
        // The same words typed again are no question: the answer they had stays.
        if failed { await search.retry() }
        // Each source as it answers: the slowest addon has twenty seconds.
        var here: [TitleRef] = []
        for await s in await search.updates() {
            guard !Task.isCancelled else { return }
            guard s.query == q else { continue }
            let r = s.results, done = s.status == .done
            here = CollectionSearch.grown(here, with: CollectionSearch.first(movies: r.movies, shows: r.shows + r.anime.map(\.meta)).map(TitleRef.init))
            // The last word's finds stay until there is something else to show.
            if !here.isEmpty || done, here != hits { withAnimation(Motion.quick) { hits = here } }
            if done { return withAnimation(Motion.quick) { state = here.isEmpty && r.tmdbUnavailable ? .failed : .done } }
        }
    }
}
