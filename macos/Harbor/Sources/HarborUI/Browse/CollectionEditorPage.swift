import HarborKit
import SwiftUI
import UniformTypeIdentifiers

/// A collection being made or changed. Nothing is written until it is saved.
public struct CollectionDraft: Identifiable, Hashable, Sendable {
    public let id = UUID()
    var of: String?
    /// The title it was begun with, from that title's menu.
    var adding: TitleRef?
    var held = Held()

    /// What Save writes; anything else in it isn't a change.
    struct Held: Hashable, Sendable {
        var name = ""
        var about = ""
        var tags: [String] = []
        var numbered = false
        var cover: String?
        var background: String?
        var pages: Set<CollectionRows.Page> = []
        var items: [TitleCollection.Item] = []
    }

    init(adding: TitleRef? = nil) { self.adding = adding; held.items = adding.map { [.init(ref: $0)] } ?? [] }

    init(_ c: TitleCollection, pages: Set<CollectionRows.Page>) {
        of = c.id
        held = Held(name: c.name, about: c.description ?? "", tags: c.tags, numbered: c.numbered, cover: c.coverImage, background: c.bgImage, pages: pages, items: c.items)
    }
}

/// The page a collection is made and changed on (community-editor.tsx): its titles, searched for
/// and put in order here, with its pictures and words beside them.
struct CollectionEditorPage: View {
    let model: AppModel
    let session: BrowseSession
    let draft: CollectionDraft
    let active: Bool
    @State private var held: CollectionDraft.Held
    @State private var text = ""
    @State private var search: TitleSearch
    @State private var hits: [TitleRef] = []
    @State private var state = SearchState.idle
    @State private var kind = CollectionSearch.Kind.all
    @State private var clearing = false
    @State private var tag = ""
    @State private var problem: String?
    @State private var dragging: String?
    /// The title the arrow keys carry about.
    @State private var carried: String?
    @State private var shape = GridShape()
    @State private var nav = CardNav()
    @FocusState private var focused: Bool
    @FocusState private var field: Field?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Field: String { case name, search, about, tag }
    private enum SearchState { case idle, searching, done }

    init(model: AppModel, session: BrowseSession, draft: CollectionDraft, active: Bool) {
        self.model = model; self.session = session; self.draft = draft; self.active = active
        _held = State(initialValue: draft.held)
        _search = State(initialValue: TitleSearch(browsing: session.browsing, addons: session.descriptors))
    }

    private var dirty: Bool { held != draft.held }
    private var gone: Bool { draft.of.map { id in !session.mine.contains { $0.id == id } } ?? false }
    private var full: Bool { held.items.count >= MyCollections.mostItems }
    private var shown: [TitleRef] { CollectionSearch.of(kind, hits) { $0.isMovie } }
    private var quick: Animation { Motion.pick(Motion.quick, reduce: reduceMotion) }

    var body: some View {
        UnderPage(model: model, nav: nav, active: active && field == nil && model.desk.dialog == nil, focused: $focused, lines: lines) { sizes in
            if gone {
                PageNote(symbol: "rectangle.stack", title: tr("This collection is no longer here."), text: "", action: (tr("Back to collections"), { model.backToPlace(.collections) })).padding(.top, 80)
            } else {
                let across = max(sizes.available - Theme.pageInset, 260), beside = across >= 940
                let main = beside ? across - 340 - 44 : across
                VStack(alignment: .leading, spacing: 34) {
                    head
                    if let problem { Text(problem).font(Typeface.body).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true).transition(.opacity) }
                    if beside {
                        HStack(alignment: .top, spacing: 44) {
                            titles(main).frame(width: main, alignment: .leading)
                            aside(340).frame(width: 340, alignment: .leading)
                        }
                    } else {
                        titles(main)
                        aside(min(main, 460))
                    }
                }
                .frame(width: across, alignment: .leading)
                .padding(.horizontal, Theme.pageInset)
                .padding(.top, 76)
                .animation(quick, value: problem)
                .animation(quick, value: dirty)
                // The pointer says nothing while it drags: once it does again, the drag is over, wherever it ended.
                .contentShape(.rect)
                .onContinuousHover { _ in if dragging != nil { withAnimation(quick) { dragging = nil } } }
            }
        }
        .onAppear {
            model.holdsLeaving = hold
            nav.carrying = carry
            if draft.of == nil { Task { field = .name } }
        }
        .onDisappear { if !model.pages.contains(where: { $0.page == .editCollection(draft) }) { model.holdsLeaving = nil } }
        .task(id: text) { await look() }
        .task(id: clearing) { if clearing, (try? await Task.sleep(for: .milliseconds(2500))) != nil { withAnimation(quick) { clearing = false } } }
    }

    // MARK: Keys

    private func lines() -> [CardNav.Line] {
        var l: [CardNav.Line] = [.init(row: "head", items: ["name"] + (draft.of != nil && !dirty ? ["view"] : []) + ["save"])]
        if !held.items.isEmpty { l.append(.init(row: "tools", items: ["clear", "number"])) }
        l.append(.init(row: "search", items: ["search"] + (hits.isEmpty ? [] : CollectionSearch.Kind.allCases.map(\.rawValue))))
        l.append(.init(row: "hits", items: shown.map(\.id), columns: shape.columns))
        l.append(.init(row: "items", items: held.items.map(\.id), columns: shape.columns))
        l.append(.init(row: "cover", items: ["pick"] + (held.cover == nil ? [] : ["remove"])))
        l.append(.init(row: "back", items: ["pick"] + (held.background == nil ? [] : ["remove"])))
        l.append(.init(row: "about", items: ["about"]))
        l.append(.init(row: "tags", items: (held.tags.count < MyCollections.mostTags ? ["tag"] : []) + held.tags.map { "tag:\($0)" }))
        l.append(.init(row: "pages", items: CollectionRows.Page.allCases.map(\.rawValue), columns: 1))
        return l
    }

    /// Return on a title takes it along with the arrow keys; Return or Escape puts it down.
    private func carry(_ dx: Int, _ dy: Int) -> Bool {
        guard let id = carried, let at = held.items.firstIndex(where: { $0.id == id }) else { return false }
        let to = at + dx + dy * max(shape.columns, 1)
        guard held.items.indices.contains(to) else { return true }
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { held.items.insert(held.items.remove(at: at), at: to) }
        nav.reveal(CardID(row: "items", item: id))
        return true
    }

    // MARK: Leaving and saving

    /// Whether the way out waits: for the question, or for what is carried to be put down.
    private func hold(_ go: @escaping () -> Void) -> Bool {
        if carried != nil { withAnimation(quick) { carried = nil }; return true }
        guard dirty, !gone else { return false }
        model.desk.ask { close in
            ConfirmDialog(title: tr("Leave without saving?"), text: tr("Your changes to this collection aren't saved yet. They'll be lost if you leave now."), action: tr("Discard"), danger: true,
                          dismiss: tr("Keep editing"), go: { model.holdsLeaving = nil; go() }, close: close)
        }
        return true
    }

    private func save() {
        guard draft.of == nil || dirty else { return }
        do throws(MyCollections.Failure) {
            let all = session.collections, id = draft.of ?? UUID().uuidString.lowercased()
            if draft.of == nil, all.all.count >= MyCollections.most { throw .full }
            var c = draft.of.flatMap(all.collection) ?? TitleCollection(id: id)
            c.name = held.name.trimmingCharacters(in: .whitespaces).isEmpty ? tr("Untitled collection") : held.name
            c.description = held.about; c.tags = held.tags; c.numbered = held.numbered; c.coverImage = held.cover; c.bgImage = held.background; c.items = held.items
            try all.save(c)
            let known = all.all.map(\.id), had = session.collectionRows.pages(with: id)
            for p in CollectionRows.Page.allCases where had.contains(p) != held.pages.contains(p) { _ = try session.collectionRows.set(id, on: p, held.pages.contains(p), known: known) }
            withAnimation(quick) { session.reloadCollections() }
            model.collectionsOnHome()
            session.refresh(held.pages.union(had))
            model.holdsLeaving = nil
            model.say(draft.of != nil ? tr("Saved") : draft.adding == nil ? tr("Created \"{name}\"", ["name": c.name]) : tr("Added to \"{name}\"", ["name": c.name]), "rectangle.stack")
            view(id)
        } catch {
            problem = error == .full && draft.of == nil ? tr("You have reached {max} collections. Remove one to make room.", ["max": MyCollections.most]) : CollectionWords.why(error)
        }
    }

    /// On to its page, which takes this one's place; where it was opened from there, back to it.
    private func view(_ id: String) {
        model.holdsLeaving = nil
        if model.pages.dropLast().last?.page == .collection(id) { model.back() } else { model.turn(to: .collection(id)) }
    }

    // MARK: Head

    private var head: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(draft.of == nil ? tr("New collection") : tr("Edit collection")).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkSubtle)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 14) { name.frame(minWidth: 280); actions }
                VStack(alignment: .leading, spacing: 14) { name; actions }
            }
        }
    }

    private var name: some View {
        let id = CardID(row: "head", item: "name")
        return TextField("", text: $held.name, prompt: Text(tr("Name this collection")).foregroundStyle(Theme.inkSubtle))
            .textFieldStyle(.plain).fieldSide().tint(Theme.ink)
            .font(.system(size: CGFloat(38).fitted, weight: .bold)).foregroundStyle(Theme.ink)
            .focused($field, equals: .name)
            .onChange(of: held.name) { _, n in if n.count > MyCollections.longestName { held.name = String(n.prefix(MyCollections.longestName)) } }
            .onSubmit { field = nil }
            .onKeyPress(.escape) { field = nil; return .handled }
            .accessibilityLabel(tr("Name this collection"))
            .padding(.horizontal, 12).padding(.vertical, 4)
            .background(Theme.fillWell.opacity(field == .name || nav.lit(id).on ? 1 : 0), in: .rect(cornerRadius: 12))
            .padding(.horizontal, -12)
            .animation(Motion.quick, value: field == .name || nav.lit(id).on)
            .reached(nav, id) { field = .name }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            if let id = draft.of, !dirty {
                let see = { view(id) }
                Button(tr("View collection page"), systemImage: "eye", action: see).buttonStyle(PillButton(large: true)).reached(nav, CardID(row: "head", item: "view"), see).transition(.opacity)
            }
            Button(tr("Save"), systemImage: "checkmark", action: save).buttonStyle(PillButton(on: true, large: true)).keyboardShortcut("s")
                .reached(nav, CardID(row: "head", item: "save"), save)
                .disabled(draft.of != nil && !dirty).opacity(draft.of != nil && !dirty ? 0.4 : 1)
        }
        .fixedSize()
    }

    // MARK: Titles

    private func titles(_ width: CGFloat) -> some View {
        let n = max(2, Int(((width + 16) / (max(112, 116 * PageFit.shared.poster) + 16)).rounded(.down))), w = ((width - CGFloat(n - 1) * 16) / CGFloat(n)).rounded(.down)
        let _ = (shape.columns = n)
        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(tr("Titles")).font(Typeface.heading).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                if !held.items.isEmpty {
                    let id = CardID(row: "tools", item: "clear")
                    Button(action: clear) {
                        Text(clearing ? tr("Tap again to clear") : tr("Clear all")).font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(clearing || nav.lit(id).on ? Theme.danger : Theme.inkSubtle).contentTransition(.opacity).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).reached(nav, id, clear).transition(.opacity)
                }
                Text(tr("{n} / {max} titles", ["n": held.items.count, "max": MyCollections.mostItems])).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Theme.inkMuted).contentTransition(.numericText())
            }
            if !held.items.isEmpty { number.transition(.opacity) }
            field(tr("Search movies and shows to add"), $text, .search, row: "search", symbol: "magnifyingglass").frame(maxWidth: 560)
            found(w, n)
            if !held.items.isEmpty { members(w, n).padding(.top, 8).transition(.opacity) }
        }
        .animation(quick, value: held.items.isEmpty)
    }

    private var number: some View {
        let id = CardID(row: "tools", item: "number"), flip = { withAnimation(quick) { held.numbered.toggle() } }
        return HStack(spacing: 12) {
            Image(systemName: "list.number").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.inkMuted)
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Number the titles")).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(tr("Show rank numbers on the cards. Drag the titles below to set the order.")).font(.system(size: 12)).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            WhiteSwitch(on: held.numbered, flip: flip).scaleEffect(0.86, anchor: .trailing).accessibilityLabel(tr("Number the titles"))
        }
        .padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 11)
        .background(nav.lit(id).on ? Theme.fill : Theme.fillWell, in: .rect(cornerRadius: Theme.cardRadius))
        .contentShape(Rectangle()).onTapGesture(perform: flip)
        .reached(nav, id, flip)
    }

    private func clear() {
        guard clearing else { return withAnimation(quick) { clearing = true } }
        withAnimation(quick) { clearing = false; held.items = []; carried = nil }
    }

    // MARK: Search

    @ViewBuilder private func found(_ w: CGFloat, _ n: Int) -> some View {
        let asked = text.trimmingCharacters(in: .whitespaces).count >= 2
        if hits.isEmpty {
            if asked {
                Text(state == .done ? tr("No matches") : tr("Searching...")).font(Typeface.body).foregroundStyle(Theme.inkSubtle).contentTransition(.opacity).transition(.opacity)
            } else if held.items.isEmpty {
                VStack(spacing: 6) {
                    Text(tr("This collection is empty.")).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.inkMuted)
                    Text(tr("Search movies and shows to add")).font(.system(size: 12.5)).foregroundStyle(Theme.inkSubtle)
                }
                .frame(maxWidth: .infinity).frame(height: 200).background(Theme.surface, in: .rect(cornerRadius: Theme.panelRadius)).transition(.opacity)
            }
        } else {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    ForEach(CollectionSearch.Kind.allCases.filter { $0 == .all || count($0) > 0 }, id: \.self) { k in
                        let pick = { withAnimation(quick) { kind = k } }
                        Button(action: pick) { HStack(spacing: 6) { Text(CollectionWords.kind(k)); Text(verbatim: "\(count(k))").monospacedDigit().opacity(0.55) } }
                            .buttonStyle(PillButton(on: kind == k)).reached(nav, CardID(row: "search", item: k.rawValue), pick)
                    }
                }
                grid(n, w) {
                    ForEach(shown) { t in
                        let within = held.items.contains { $0.id == t.id }
                        EditorPoster(id: CardID(row: "hits", item: t.id), nav: nav, name: t.name, poster: t.poster, width: w, corner: CollectionWords.kind(t.type),
                                     mark: within ? "checkmark" : "plus", marked: within, off: !within && full) { toggle(t) } remove: {}
                            .panelMenu { TitleMenu(model: model, session: session, title: t) }
                    }
                }
                if shown.isEmpty { Text(tr("Nothing here for that filter.")).font(Typeface.body).foregroundStyle(Theme.inkSubtle) }
            }
            .transition(.opacity)
        }
    }

    private func count(_ k: CollectionSearch.Kind) -> Int { CollectionSearch.of(k, hits) { $0.isMovie }.count }

    private func look() async {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return withAnimation(quick) { hits = []; state = .idle; kind = .all } }
        withAnimation(quick) { state = .searching }
        guard (try? await Task.sleep(for: .milliseconds(350))) != nil else { return }
        await search.type(q)
        let r = await search.finished().results
        guard !Task.isCancelled else { return }
        let next = CollectionSearch.first(movies: r.movies, shows: r.shows + r.anime.map(\.meta)).map(TitleRef.init)
        withAnimation(quick) { hits = next; state = .done; if kind != .all, count(kind) == 0 { kind = .all } }
    }

    private func toggle(_ t: TitleRef) {
        withAnimation(quick) {
            if let at = held.items.firstIndex(where: { $0.id == t.id }) { held.items.remove(at: at) } else if !full { held.items.append(.init(ref: t)) }
        }
    }

    // MARK: What is in it

    private func members(_ w: CGFloat, _ n: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr("In this collection")).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                Spacer(minLength: 12)
                if held.items.count > 1 {
                    Text(carried == nil ? tr("Drag to reorder") : tr("The arrow keys move it, Return puts it down.")).font(.system(size: 12)).foregroundStyle(Theme.inkSubtle).contentTransition(.opacity)
                }
            }
            grid(n, w) {
                ForEach(Array(held.items.enumerated()), id: \.element.id) { i, item in
                    EditorPoster(id: CardID(row: "items", item: item.id), nav: nav, name: item.name, poster: item.poster, width: w,
                                 corner: held.numbered ? "\(i + 1)" : CollectionWords.kind(item.type), mark: "xmark", marked: false, held: carried == item.id,
                                 press: { if nav.justKeyed, held.items.count > 1 { withAnimation(quick) { carried = carried == nil ? item.id : nil } } }, remove: { drop(item.id) })
                        .opacity(dragging == item.id ? 0.35 : 1)
                        .onDrag { dragging = item.id; return NSItemProvider(object: item.id as NSString) } preview: {
                            RemoteImage(item.poster, width: 90, height: 135).frame(width: 90, height: 135).clipShape(.rect(cornerRadius: 8))
                        }
                        .onDrop(of: [.text], delegate: Slot(at: item.id, dragging: $dragging, move: move))
                        .panelMenu {
                            Button(tr("Move earlier"), systemImage: "arrow.backward") { move(item.id, to: i - 1) }.disabled(i == 0)
                            Button(tr("Move later"), systemImage: "arrow.forward") { move(item.id, to: i + 1) }.disabled(i == held.items.count - 1)
                            PanelRule()
                            Button(tr("Remove"), systemImage: "minus.circle") { drop(item.id) }
                        }
                }
            }
        }
    }

    private func drop(_ id: String) { withAnimation(quick) { held.items.removeAll { $0.id == id }; if carried == id { carried = nil } } }

    private func move(_ id: String, over other: String) {
        guard let to = held.items.firstIndex(where: { $0.id == other }) else { return }
        move(id, to: to)
    }

    private func move(_ id: String, to: Int) {
        guard let from = held.items.firstIndex(where: { $0.id == id }), from != to, held.items.indices.contains(to) else { return }
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { held.items.insert(held.items.remove(at: from), at: to) }
    }

    /// The others make room as soon as the dragged one is over their place.
    private struct Slot: DropDelegate {
        let at: String
        @Binding var dragging: String?
        let move: (String, String) -> Void

        func dropEntered(info: DropInfo) { if let d = dragging, d != at { move(d, at) } }
        func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: dragging == nil ? .forbidden : .move) }
        func performDrop(info: DropInfo) -> Bool { withAnimation(Motion.quick) { dragging = nil }; return true }
    }

    private func grid<C: View>(_ n: Int, _ w: CGFloat, @ViewBuilder _ cards: () -> C) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: 16, alignment: .top), count: n), alignment: .leading, spacing: 18, content: cards)
    }

    // MARK: Beside them

    private func aside(_ width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 28) {
            PictureField(title: tr("Cover image"), hint: tr("Shown on the card and at the top of the page."), row: "cover", nav: nav, width: width, size: .cover, art: $held.cover, choices: held.items.compactMap(\.meta).map(TitleRef.init).compactMap(\.backdrop))
            PictureField(title: tr("Page background"), hint: tr("Fills the backdrop when someone opens the collection."), row: "back", nav: nav, width: width, size: .page, art: $held.background, choices: [])
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("Description")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                field(tr("What ties these together? A studio, a mood, a marathon night."), $held.about, .about, row: "about", lines: 3)
                    .onChange(of: held.about) { _, a in if a.count > MyCollections.longestDescription { held.about = String(a.prefix(MyCollections.longestDescription)) } }
            }
            tags(width)
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("Show as a row on")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                VStack(spacing: 0) {
                    ForEach(CollectionRows.Page.allCases, id: \.self) { page in
                        let id = CardID(row: "pages", item: page.rawValue), on = held.pages.contains(page)
                        let flip = { withAnimation(quick) { if on { _ = held.pages.remove(page) } else { _ = held.pages.insert(page) } } }
                        if page != .home { Divider().overlay(Theme.fillWell) }
                        HStack {
                            Text(CollectionWords.page(page)).font(Typeface.body).foregroundStyle(Theme.ink)
                            Spacer(minLength: 12)
                            WhiteSwitch(on: on, flip: flip).scaleEffect(0.86, anchor: .trailing).accessibilityLabel(CollectionWords.page(page))
                        }
                        .padding(.leading, 14).padding(.trailing, 12).frame(height: 40)
                        .background(Theme.fill.opacity(nav.lit(id).on ? 1 : 0))
                        .reached(nav, id, flip)
                    }
                }
                .background(Theme.fillWell).clipShape(.rect(cornerRadius: Theme.cardRadius))
                Text(tr("The collection shows up as its own row you can reorder or hide from that page.")).font(.system(size: 12)).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func tags(_ width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if held.tags.count < MyCollections.mostTags { field(tr("Add a tag"), $tag, .tag, row: "tags").onSubmit(addTag) }
            if !held.tags.isEmpty {
                FlowLine(spacing: 6) {
                    ForEach(held.tags, id: \.self) { t in
                        let off = { withAnimation(quick) { held.tags.removeAll { $0 == t } } }
                        Button(action: off) { HStack(spacing: 5) { Text(t); Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.inkMuted) } }
                            .buttonStyle(PillButton()).accessibilityLabel(tr("Remove {name}", ["name": t]))
                            .reached(nav, CardID(row: "tags", item: "tag:\(t)"), off)
                    }
                }
                .frame(width: width, alignment: .leading)
                .transition(.opacity)
            }
        }
    }

    private func addTag() {
        let t = MyCollections.tag(tag)
        tag = ""
        if !t.isEmpty, !held.tags.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) { withAnimation(quick) { held.tags.append(t) } }
        field = .tag
    }

    private func field(_ prompt: String, _ text: Binding<String>, _ f: Field, row: String, symbol: String? = nil, lines: Int = 1) -> some View {
        let id = CardID(row: row, item: f.rawValue), on = field == f || nav.lit(id).on
        return HStack(spacing: 9) {
            if let symbol { Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkSubtle) }
            TextField("", text: text, prompt: Text(prompt).foregroundStyle(Theme.inkSubtle), axis: lines > 1 ? .vertical : .horizontal)
                .textFieldStyle(.plain).fieldSide().tint(Theme.ink).font(.system(size: 14))
                .lineLimit(lines, reservesSpace: lines > 1)
                .focused($field, equals: f)
                .onKeyPress(.escape) { if f == .search, !text.wrappedValue.isEmpty { text.wrappedValue = "" } else { field = nil }; return .handled }
                // Down from the search is on to what it found.
                .onKeyPress(.downArrow) { guard f == .search else { return .ignored }; field = nil; nav.home = id; nav.set(id); Task { nav.move(dx: 0, dy: 1) }; return .handled }
                .accessibilityLabel(prompt)
            if f == .search, !text.wrappedValue.isEmpty {
                Button { text.wrappedValue = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.inkSubtle) }.buttonStyle(.plain).accessibilityLabel(tr("Clear search")).transition(.opacity)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(on ? Theme.fill : Theme.fillWell, in: .rect(cornerRadius: 12))
        .animation(Motion.quick, value: on)
        .animation(Motion.quick, value: text.wrappedValue.isEmpty)
        .reached(nav, id) { field = f }
    }
}

/// A small poster of the editor's: what it is at one corner, what pressing does at the other.
private struct EditorPoster: View {
    let id: CardID
    let nav: CardNav
    let name: String
    let poster: String?
    let width: CGFloat
    let corner: String
    let mark: String
    let marked: Bool
    var off = false
    var held = false
    let press: () -> Void
    let remove: () -> Void

    var body: some View {
        let lit = nav.lit(id).on, takes = mark == "xmark", tall = width * 1.5
        let _ = nav.clearing(id, takes ? remove : { if marked { press() } })
        CardButton(id: id, nav: nav, press: { _ in if !off { press() } }) { _ in
            VStack(alignment: .leading, spacing: 7) {
                ZStack {
                    Theme.elevated
                    if let poster { CardPicture(poster, width: width, height: tall).frame(width: width, height: tall) } else {
                        Text(name).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center).padding(8)
                    }
                }
                .frame(width: width, height: tall)
                .overlay { Color.black.opacity(marked ? 0.35 : 0) }
                .clipShape(.rect(cornerRadius: Theme.cardRadius))
                .overlay(alignment: .topLeading) { CornerPill(text: corner) }
                .overlay(alignment: .topTrailing) {
                    if !takes {
                        Image(systemName: mark).font(.system(size: 12, weight: .bold)).contentTransition(.symbolEffect(.replace))
                            .foregroundStyle(marked ? Color.black : .white).frame(width: 26, height: 26)
                            .background(marked ? AnyShapeStyle(.white) : AnyShapeStyle(.black.opacity(0.6)), in: .circle).padding(7)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if takes, lit || held {
                        Image(systemName: held ? "arrow.up.and.down.and.arrow.left.and.right" : "line.3.horizontal").font(.system(size: 11, weight: .bold)).foregroundStyle(held ? .black : .white)
                            .frame(width: 26, height: 26).background(held ? AnyShapeStyle(.white) : AnyShapeStyle(.black.opacity(0.6)), in: .circle).padding(7).transition(.opacity)
                    }
                }
                .lift(lit || held, width: width)
                Text(name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(lit ? Theme.ink : Theme.inkMuted).lineLimit(1).frame(width: width, alignment: .leading).belowLift(lit || held, width: width, height: tall)
            }
            .animation(Motion.quick, value: marked)
            .animation(Motion.quick, value: lit)
        }
        // Beside the card's own button, not in it, so a press here is this one's.
        .overlay(alignment: .topTrailing) {
            if takes, lit {
                Button(action: remove) {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 26, height: 26).background(.black.opacity(0.7), in: .circle).contentShape(Circle())
                }
                .buttonStyle(.plain).padding(7).help(tr("Remove")).accessibilityLabel(tr("Remove")).transition(.opacity)
            }
        }
        .opacity(off ? 0.4 : 1)
        .accessibilityLabel(name).accessibilityValue(corner).accessibilityAddTraits(marked ? .isSelected : [])
    }
}

/// One of a collection's two pictures: chosen from a file, or for the cover from its titles.
private struct PictureField: View {
    let title: String
    let hint: String
    let row: String
    let nav: CardNav
    let width: CGFloat
    let size: CoverFile.Size
    @Binding var art: String?
    let choices: [String]
    @State private var picking = false
    @State private var reading = false
    @State private var over = false
    @State private var problem: String?

    var body: some View {
        let id = CardID(row: row, item: "pick"), lit = over || nav.lit(id).on, tall = (width * 9 / 16).rounded()
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                Spacer(minLength: 12)
                if art != nil {
                    let off = { withAnimation(Motion.quick) { art = nil } }, gone = CardID(row: row, item: "remove")
                    Button(action: off) { Label(tr("Remove"), systemImage: "trash").font(.system(size: 12.5, weight: .medium)).foregroundStyle(nav.lit(gone).on ? Theme.danger : Theme.inkSubtle).contentShape(Rectangle()) }
                        .buttonStyle(.plain).reached(nav, gone, off).transition(.opacity)
                }
            }
            Button { picking = true } label: {
                ZStack {
                    lit ? Theme.fill : Theme.fillWell
                    if let art {
                        CardPicture(art, width: width, height: tall).frame(width: width, height: tall).id(art).transition(.opacity)
                        Color.black.opacity(lit ? 0.45 : 0)
                        Label(tr("Change"), systemImage: "photo.badge.plus").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).opacity(lit ? 1 : 0)
                    } else {
                        VStack(spacing: 7) {
                            Image(systemName: "photo.badge.plus").font(.system(size: 22, weight: .light))
                            Text(tr("Choose a file")).font(.system(size: 13.5, weight: .medium))
                            Text(hint).font(.system(size: 12)).foregroundStyle(Theme.inkSubtle).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        }
                        .foregroundStyle(Theme.inkMuted).padding(.horizontal, 20)
                    }
                    if reading { Theme.canvas.opacity(0.6); ProgressView().controlSize(.small) }
                }
                .frame(width: width, height: tall).clipShape(.rect(cornerRadius: Theme.cardRadius)).contentShape(Rectangle())
                .animation(Motion.quick, value: lit).animation(Motion.quick, value: reading)
            }
            .buttonStyle(.plain).disabled(reading).onHover { over = $0 }.accessibilityLabel(title).accessibilityHint(hint)
            .reached(nav, id) { picking = true }
            if !choices.isEmpty {
                // A picture of one of its titles, pressed.
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 8) {
                        ForEach(Array(Set(choices)).sorted { choices.firstIndex(of: $0)! < choices.firstIndex(of: $1)! }, id: \.self) { c in
                            Button { withAnimation(Motion.quick) { art = c } } label: {
                                CardPicture(c, width: 92, height: 52).frame(width: 92, height: 52).background(Theme.elevated)
                                    .overlay { if art == c { ZStack { Color.black.opacity(0.45); Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white) }.transition(.opacity) } }
                                    .clipShape(.rect(cornerRadius: 7))
                            }
                            .buttonStyle(.plain).accessibilityAddTraits(art == c ? .isSelected : [])
                        }
                    }
                }
                .scrollIndicators(.never).frame(width: width, height: 52)
            }
            if let problem { Text(problem).font(.system(size: 12)).foregroundStyle(Theme.danger).transition(.opacity) }
        }
        .frame(width: width, alignment: .leading)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.image]) { result in
            guard case .success(let file) = result else { return }
            withAnimation(Motion.quick) { reading = true; problem = nil }
            Task {
                let made = await CoverFile.address(file, size)
                withAnimation(Motion.quick) {
                    reading = false
                    if let made { art = made } else { problem = tr("That image could not be read.") }
                }
            }
        }
    }
}
