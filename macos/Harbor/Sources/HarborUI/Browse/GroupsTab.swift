import HarborKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// The profile's groups as the pages read them, and the lists in them (my-groups-tab.tsx).
@MainActor
final class GroupDesk {
    private unowned let app: AppModel
    private var made: (from: JSON?, groups: [ListGroup])?
    private var reader: (for: String, lists: GroupLists)?

    init(app: AppModel) { self.app = app }

    /// Parsed once for each change: a group can carry half a megabyte of picture.
    var all: [ListGroup] {
        let from = app.settings?["libraryGroups"]
        if let made, made.from == from { return made.groups }
        let g = ListGroup.all(app.settings)
        made = (from, g)
        return g
    }

    var sections: [GroupSection] { GroupSection.all(app.settings) }
    /// A section goes by the name Home was given for it.
    func name(_ s: GroupSection) -> String { app.homeArrangement.renamed[s.key] ?? s.name }

    var lists: GroupLists? {
        guard let p = app.active, let b = app.browse else { return nil }
        let id = "\(p.syncId)|\(b.mdblistKey ?? "")"
        if let reader, reader.for == id { return reader.lists }
        let l = GroupLists(http: app.outside, trackers: app.trackers, profile: p.syncId, mdblistKey: b.mdblistKey)
        reader = (id, l)
        return l
    }

    func keep(_ groups: [ListGroup]) {
        withAnimation(Motion.pick(Motion.open, reduce: app.reduceMotion)) { app.change("libraryGroups", .array(groups.map(\.stored))) }
        app.groupsOnHome()
    }

    func keep(_ g: ListGroup) {
        var l = all
        if let i = l.firstIndex(where: { $0.id == g.id }) { l[i] = g } else { l.append(g) }
        keep(l)
    }

    func move(_ id: String, to: Int) {
        var l = all
        guard let from = l.firstIndex(where: { $0.id == id }), from != to, l.indices.contains(to) else { return }
        l.insert(l.remove(at: from), at: to)
        keep(l)
    }

    func keep(_ s: GroupSection) {
        var l = sections
        if let i = l.firstIndex(where: { $0.id == s.id }) { l[i] = s } else { l.append(s) }
        withAnimation(Motion.quick) { app.change("libraryGroupSections", .array(l.map(\.stored))) }
        let key = s.key
        if app.homeArrangement.renamed[key] != nil {
            app.arrangeHome { doc in
                var names = doc["renamed"]?.object ?? JSON.Object()
                names[key] = nil
                doc["renamed"] = .object(names)
            }
        }
        app.groupsOnHome()
    }

    func remove(_ s: GroupSection) {
        let left = sections.filter { $0.id != s.id }.map(\.stored)
        let groups = all.map { g in var g = g; if g.section == s.id { g.section = nil }; return g }
        withAnimation(Motion.quick) { app.change(["libraryGroupSections": .array(left), "libraryGroups": .array(groups.map(\.stored))]) }
        app.groupsOnHome()
    }

    /// The groups on Home, as rows of cards that open them.
    var shelves: [ShelfRow] {
        guard app.browse?.isKid == false else { return [] }
        return groupRows(app.settings).map { r in
            ShelfRow(id: r.key, title: r.name ?? tr("My Groups"), addon: nil, type: ShelfRow.groups, items: r.groups.map { TitleRef(id: $0.id, type: ShelfRow.groups, name: $0.name) }, key: r.key)
        }
    }
}

extension ShelfRow {
    /// The type of a row whose cards are groups rather than titles.
    static let groups = "groups"
    var isGroups: Bool { type == Self.groups }
}

/// A group's picture, or Harbor's own mark.
struct GroupPicture: View {
    let image: String?
    let width: CGFloat
    var height: CGFloat { (width * 9 / 16).rounded() }

    var body: some View {
        ZStack {
            Theme.elevated
            if let image { CardPicture(image, width: width, height: height).frame(width: width, height: height) } else { HarborMark(size: min(height * 0.5, 80)) }
        }
        .frame(width: width, height: height)
        .clipped()
    }
}

struct GroupCard: View {
    let group: ListGroup
    let width: CGFloat
    let lit: Bool
    var note: String?

    var body: some View {
        let height = (width * 9 / 16).rounded()
        VStack(alignment: .leading, spacing: 8) {
            GroupPicture(image: group.image, width: width).clipShape(.rect(cornerRadius: Theme.cardRadius)).lift(lit, width: width)
            VStack(alignment: .leading, spacing: 2) {
                if note != nil || !group.hidesName { Text(group.name).font(Typeface.cardTitle).foregroundStyle(lit ? Theme.ink : Theme.ink.opacity(0.92)) }
                if let note { Text(note).font(Typeface.cardCaption).foregroundStyle(Theme.inkSubtle) }
            }
            .lineLimit(1)
            .frame(width: width, height: CardSizes.words, alignment: .topLeading)
            .belowLift(lit, width: width, height: height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(group.name)
    }
}

/// A row of groups on Home (home-groups.tsx).
struct GroupsRow: View {
    let model: AppModel
    let nav: CardNav
    let row: ShelfRow
    let sizes: CardSizes

    var body: some View {
        let all = model.extras.groups.all, items = row.items.compactMap { t in all.first { $0.id == t.id } }
        VStack(alignment: .leading, spacing: CardSizes.headGap) {
            RowHeading(title: row.title)
            Strip(row: row.id, items: items, nav: nav, cell: sizes.wide, height: sizes.wide * 9 / 16 + 8 + CardSizes.words) { g, rect in
                model.open(.group(g.id), from: rect.map { PageOrigin(rect: $0, art: g.image, aspect: 9 / 16) })
            } card: { g, _, lit in
                GroupCard(group: g, width: sizes.wide, lit: lit).panelMenu {
                    Button(tr("Open"), systemImage: "rectangle.stack") { model.open(.group(g.id), from: nil) }
                    Button(tr("Remove from Home"), systemImage: "minus.circle") { var g = g; g.onHome = false; model.extras.groups.keep(g) }
                }
            }
        }
        .id(row.id)
        .transition(.opacity)
    }
}

// MARK: The library's tab

struct GroupsTab: View {
    let model: AppModel
    let session: BrowseSession
    let nav: CardNav
    let shelves: HomeShelves
    let sizes: CardSizes
    @State private var draft: GroupDraft?
    @State private var arranging = false
    @State private var over: String?
    static let row = "groups"

    private var desk: GroupDesk { model.extras.groups }

    var body: some View {
        let groups = desk.all
        VStack(alignment: .leading, spacing: 0) {
            FlowLine(spacing: 12) {
                Button(tr("New group"), systemImage: "plus") { draft = GroupDraft() }.buttonStyle(PillButton(large: true))
                Button(tr("Home sections"), systemImage: "rectangle.grid.1x2") { arranging.toggle() }.buttonStyle(PillButton(on: arranging, large: true))
            }
            .padding(.horizontal, Theme.pageInset).padding(.top, 24)
            if arranging { GroupSectionsPart(model: model).padding(.horizontal, Theme.pageInset).padding(.top, 16).transition(.opacity.combined(with: .offset(y: -8))) }
            if groups.isEmpty {
                PageNote(symbol: "square.stack.3d.up", title: tr("My Groups"), text: tr("Create a group, choose its artwork, and organize MDBList and Trakt lists inside it."), action: (tr("New group"), { draft = GroupDraft() })).transition(.opacity)
            } else { grid(groups).padding(.top, 26).transition(.opacity) }
        }
        .animation(Motion.quick, value: arranging)
        .onAppear { shelves.lines[.groups] = { [desk, sizes] in [.init(row: Self.row, items: desk.all.map(\.id), columns: sizes.wideColumns)] } }
        .onChange(of: draft != nil) { _, on in shelves.typing = on }
        .onDisappear { shelves.typing = false }
        .sheet(item: $draft) { d in GroupEditor(model: model, draft: d) { id in model.open(.group(id), from: nil) }.panelHost() }
    }

    private func grid(_ groups: [ListGroup]) -> some View {
        let w = sizes.gridWide, target = over
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: CardSizes.gridGap, alignment: .top), count: sizes.wideColumns), alignment: .leading, spacing: 24) {
            ForEach(Array(groups.enumerated()), id: \.element.id) { i, g in
                CardButton(id: CardID(row: Self.row, item: g.id), nav: nav, press: { rect in model.open(.group(g.id), from: rect.map { PageOrigin(rect: $0, art: g.image, aspect: 9 / 16) }) }) { lit in
                    GroupCard(group: g, width: w, lit: lit, note: g.count)
                        .panelMenu {
                            Button(tr("Open"), systemImage: "rectangle.stack") { model.open(.group(g.id), from: nil) }
                            Button(tr("Edit group"), systemImage: "pencil") { draft = GroupDraft(g) }
                            Button(g.onHome ? tr("Remove from Home") : tr("Add to Home"), systemImage: g.onHome ? "minus.circle" : "house") { var g = g; g.onHome.toggle(); desk.keep(g) }
                            PanelRule()
                            Button(tr("Move earlier"), systemImage: "arrow.backward") { desk.move(g.id, to: i - 1) }.disabled(i == 0)
                            Button(tr("Move later"), systemImage: "arrow.forward") { desk.move(g.id, to: i + 1) }.disabled(i == groups.count - 1)
                            PanelRule()
                            Button(tr("Delete group"), systemImage: "trash", role: .destructive) { model.remove(g) }
                        }
                }
                .opacity(target == g.id ? 0.55 : 1)
                .draggable(g.id) { GroupPicture(image: g.image, width: 160).clipShape(.rect(cornerRadius: 8)) }
                .dropDestination(for: String.self) { dropped, _ in
                    guard let from = dropped.first, groups.contains(where: { $0.id == from }) else { return false }
                    desk.move(from, to: i)
                    return true
                } isTargeted: { on in withAnimation(Motion.quick) { over = on ? g.id : over == g.id ? nil : over } }
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .id(Self.row)
    }
}

private extension ListGroup {
    var count: String { lists.count == 1 ? tr("1 list") : tr("{n} lists", ["n": lists.count]) }
}

private extension AppModel {
    func remove(_ g: ListGroup, then: @escaping () -> Void = {}) {
        desk.ask { [self] close in
            ConfirmDialog(title: tr("Delete group"), text: tr("Delete this group? The original lists on MDBList and Trakt will not be changed."), action: tr("Delete"), danger: true, go: { [self] in
                then()
                extras.groups.keep(extras.groups.all.filter { $0.id != g.id })
            }, close: close)
        }
    }
}

/// The rows on Home that groups can stand in (group-sections.tsx).
private struct GroupSectionsPart: View {
    let model: AppModel
    @State private var naming: GroupSection?

    var body: some View {
        let desk = model.extras.groups, sections = desk.sections
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("Create sections here, then choose a Home section when editing a group. Use Customize Home to arrange the rows.")).font(Typeface.body).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            ForEach(sections) { s in
                HStack(spacing: 10) {
                    Text(desk.name(s)).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(2)
                    Spacer(minLength: 12)
                    Button(tr("Rename")) { naming = GroupSection(id: s.id, name: desk.name(s)) }.accessibilityLabel(tr("Rename {name}", ["name": desk.name(s)]))
                    Button(tr("Remove section")) { desk.remove(s) }.accessibilityLabel(tr("Remove {name}", ["name": desk.name(s)]))
                }
                .buttonStyle(PillButton())
                .transition(.opacity)
            }
            if !sections.isEmpty { Text(tr("Removing a section moves its groups back to My Groups. Your groups and lists are kept.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true) }
            Button(tr("New Home section"), systemImage: "plus") { naming = GroupSection(name: "") }.buttonStyle(PillButton())
        }
        .padding(18)
        .frame(maxWidth: 720, alignment: .leading)
        .background(Theme.surface, in: .rect(cornerRadius: Theme.panelRadius))
        .sheet(item: $naming) { s in SheetForm(title: s.name.isEmpty ? tr("New Home section") : tr("Rename"), button: tr("Save"), fields: [.init(label: tr("Section name"), value: s.name, needed: true)]) { v in
            desk.keep(GroupSection(id: s.id, name: v[0]))
            return nil
        }.panelHost() }
    }
}

// MARK: One group

struct GroupScreen: View {
    let model: AppModel
    let session: BrowseSession
    let id: String
    let active: Bool
    @State private var nav = CardNav()
    @State private var draft: GroupDraft?
    @State private var list: ListDraft?
    @State private var shown: [String: GroupListModel] = [:]
    @FocusState private var focused: Bool

    private var group: ListGroup? { model.extras.groups.all.first { $0.id == id } }

    var body: some View {
        UnderPage(model: model, nav: nav, active: active && draft == nil && list == nil, focused: $focused, lines: {
            group?.lists.map { l in .init(row: l.id, items: shown[l.id]?.items.prefix(20).map(\.id) ?? []) } ?? []
        }) { sizes in
            if let g = group {
                head(g)
                if g.lists.isEmpty {
                    PageNote(symbol: "list.bullet.rectangle", title: tr("This list is empty."), text: tr("Add an MDBList or Trakt list to start filling this group."), action: (tr("Add list"), add)).transition(.opacity)
                }
                VStack(alignment: .leading, spacing: 40) {
                    ForEach(Array(g.lists.enumerated()), id: \.element.id) { i, l in row(g, l, i, sizes).transition(.opacity) }
                }
                .padding(.top, 34)
            }
        }
        .onAppear { nav.onDwell = { c in if let t = shown[c.row]?.items.first(where: { $0.id == c.item }) { session.rested(on: t) } } }
        .task(id: group?.lists.map(\.address)) { read(again: false) }
        .sheet(item: $draft) { d in GroupEditor(model: model, draft: d) { _ in }.panelHost() }
        .sheet(item: $list) { l in listForm(l).panelHost() }
    }

    private func head(_ g: ListGroup) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 20) {
                GroupPicture(image: g.image, width: 144).clipShape(.rect(cornerRadius: Theme.cardRadius))
                VStack(alignment: .leading, spacing: 5) {
                    Text(g.name).font(.system(size: 34, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2)
                    Text(g.count).font(Typeface.lead).foregroundStyle(Theme.inkMuted)
                }
            }
            FlowLine(spacing: 10) {
                Button(tr("Add list"), systemImage: "plus", action: add)
                Button(tr("Edit group"), systemImage: "pencil") { draft = GroupDraft(g) }
                Button(g.onHome ? tr("Remove from Home") : tr("Add to Home"), systemImage: g.onHome ? "minus" : "house") { var g = g; g.onHome.toggle(); model.extras.groups.keep(g) }
                Button(tr("Refresh"), systemImage: "arrow.clockwise") { read(again: true) }
                Button(tr("Delete group"), systemImage: "trash") { model.remove(g) { model.back() } }
            }
            .buttonStyle(PillButton(large: true))
        }
        .padding(.horizontal, Theme.pageInset)
        .padding(.top, 112)
    }

    private func add() { list = ListDraft() }

    private func read(again: Bool) {
        guard let desk = model.extras.groups.lists, let lists = group?.lists else { return }
        for l in lists {
            let a = l.address
            if let m = shown[l.id], m.address == a { if again { m.start(anew: true) } } else {
                let m = GroupListModel(a, desk)
                shown[l.id] = m
                m.start(anew: again)
            }
        }
    }

    @ViewBuilder private func row(_ g: ListGroup, _ l: GroupList, _ i: Int, _ sizes: CardSizes) -> some View {
        let m = shown[l.id], items = Array(m?.items.prefix(20) ?? [])
        VStack(alignment: .leading, spacing: CardSizes.headGap) {
            if let m, !items.isEmpty {
                TitleRow(model: model, session: session, nav: nav, row: l.id, title: l.name, kicker: l.address.site.rawValue, items: items, sizes: sizes, first: i < 2, all: { model.open(.groupList(m.address, l.name), from: nil) })
            } else {
                RowHeading(title: l.name, kicker: l.address.site.rawValue)
                if let words = m?.failure {
                    HStack(spacing: 14) {
                        Text(tr(words)).font(Typeface.body).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                        Button(tr("Try again")) { m?.start(anew: true) }.buttonStyle(PillButton())
                    }
                    .padding(.horizontal, Theme.pageInset)
                } else if m?.loading == false {
                    Text(tr("This list is empty.")).font(Typeface.body).foregroundStyle(Theme.inkMuted).padding(.horizontal, Theme.pageInset)
                } else { 
                    HStack(alignment: .top, spacing: Theme.rowGap) { ForEach(0..<9, id: \.self) { _ in CardPlaceholder(width: sizes.poster, picture: sizes.poster * 1.5) } }
                        .padding(.leading, Theme.pageInset).frame(minWidth: 0, maxWidth: .infinity, alignment: .leading).clipped()
                }
            }
            tools(g, l, i).padding(.horizontal, Theme.pageInset)
        }
    }

    private func tools(_ g: ListGroup, _ l: GroupList, _ i: Int) -> some View {
        HStack(spacing: 8) {
            Button(tr("Edit list")) { list = ListDraft(l) }
            Button { move(g, i, i - 1) } label: { Image(systemName: "arrow.up") }.disabled(i == 0).opacity(i == 0 ? 0.4 : 1).accessibilityLabel(tr("Move {name} up", ["name": l.name]))
            Button { move(g, i, i + 1) } label: { Image(systemName: "arrow.down") }.disabled(i == g.lists.count - 1).opacity(i == g.lists.count - 1 ? 0.4 : 1).accessibilityLabel(tr("Move {name} down", ["name": l.name]))
            Button(tr("Remove list")) { var g = g; g.lists.removeAll { $0.id == l.id }; model.extras.groups.keep(g) }
        }
        .buttonStyle(PillButton())
    }

    private func move(_ g: ListGroup, _ from: Int, _ to: Int) {
        var g = g
        guard g.lists.indices.contains(to) else { return }
        g.lists.swapAt(from, to)
        model.extras.groups.keep(g)
    }

    private func listForm(_ l: ListDraft) -> some View {
        SheetForm(title: l.url.isEmpty ? tr("Add list") : tr("Edit list"), button: tr("Save"), fields: [
            .init(label: tr("MDBList or Trakt list URL"), value: l.url, prompt: "https://mdblist.com/lists/…", needed: true),
            .init(label: tr("Display name"), value: l.name, prompt: tr("Optional")),
        ]) { v in
            guard let a = GroupAddress(v[0]) else { return tr("Enter an MDBList or Trakt list URL.") }
            guard var g = group else { return nil }
            if g.lists.contains(where: { $0.id != l.id && $0.address == a }) { return tr("This list is already in this group.") }
            let made = GroupList(id: l.id, name: v[1].isEmpty ? a.tail : v[1], address: a)
            if let i = g.lists.firstIndex(where: { $0.id == l.id }) { g.lists[i] = made } else { g.lists.append(made) }
            model.extras.groups.keep(g)
            return nil
        }
    }
}

/// A list of a group as its pages come.
@MainActor
@Observable
final class GroupListModel {
    let address: GroupAddress
    private(set) var items: [TitleRef] = []
    private(set) var loading = false
    private(set) var failure: String?
    @ObservationIgnored private var next: String?
    @ObservationIgnored private let lists: GroupLists
    @ObservationIgnored private var task: Task<Void, Never>?

    init(_ a: GroupAddress, _ lists: GroupLists) { address = a; self.lists = lists }

    func start(anew: Bool) { task?.cancel(); task = nil; next = nil; ask(nil, anew: anew) }
    func more() { if task == nil, let next, failure == nil { ask(next, anew: false) } }

    private func ask(_ from: String?, anew: Bool) {
        withAnimation(Motion.quick) { loading = true; failure = nil }
        task = Task { [weak self, lists, address] in
            do {
                let page = try await lists.page(address, from: from, anew: anew)
                guard let self, !Task.isCancelled else { return }
                var seen = Set(from == nil ? [] : items.map(\.id))
                let fresh = page.titles.map(TitleRef.init).filter { seen.insert($0.id).inserted }
                withAnimation(Motion.quick) { items = from == nil ? fresh : items + fresh; loading = false }
                // A site that hands out the same place again has no more to give.
                next = page.next == from ? nil : page.next
                task = nil
            } catch {
                guard let self, !Task.isCancelled else { return }
                withAnimation(Motion.quick) { loading = false; failure = (error as? GroupFailure)?.words ?? trKey("Could not load this list.") }
                task = nil
            }
        }
    }
}

/// A list of a group in full.
struct GroupListScreen: View {
    let model: AppModel
    let session: BrowseSession
    let address: GroupAddress
    let name: String
    let active: Bool
    @State private var nav = CardNav()
    @State private var shape = GridShape()
    @State private var list: GroupListModel?
    @FocusState private var focused: Bool

    var body: some View {
        UnderPage(model: model, nav: nav, active: active, focused: $focused, lines: { [.init(row: "items", items: list?.items.map(\.id) ?? [], columns: shape.columns)] }) { sizes in
            let _ = (shape.columns = sizes.columns)
            PageHeading(title: name, note: address.site.rawValue, under: true)
            if let list {
                if let words = list.failure, list.items.isEmpty {
                    PageNote(symbol: "wifi.exclamationmark", title: tr("Could not load this list."), text: tr(words), action: (tr("Try again"), { list.start(anew: true) }))
                } else if list.items.isEmpty, !list.loading {
                    PageNote(symbol: "list.bullet.rectangle", title: tr("This list is empty."), text: "")
                } else {
                    TitleGridView(model: model, session: session, nav: nav, row: "items", items: list.items, sizes: sizes, loading: list.loading, more: list.more).padding(.top, 26)
                }
            }
        }
        .onAppear { nav.onDwell = { c in if let t = list?.items.first(where: { $0.id == c.item }) { session.rested(on: t) } } }
        .task { if list == nil, let l = model.extras.groups.lists { let m = GroupListModel(address, l); list = m; m.start(anew: false) } }
    }
}

// MARK: Making and changing one

struct GroupDraft: Identifiable {
    let id = UUID()
    var of: ListGroup?
    var name = ""
    var image: String?
    var hidesName = false
    var section: String?

    init() {}
    init(_ g: ListGroup) { of = g; name = g.name; image = g.image; hidesName = g.hidesName; section = g.section }
}

private struct ListDraft: Identifiable {
    var id = UUID().uuidString.lowercased()
    var name = ""
    var url = ""
    init() {}
    init(_ l: GroupList) { id = l.id; name = l.name; url = l.address.url }
}

private struct GroupEditor: View {
    let model: AppModel
    @State var draft: GroupDraft
    let made: (String) -> Void
    @State private var address = ""
    @State private var problem: String?
    @State private var picking = false
    @State private var reading = false
    @FocusState private var focus: Int?
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel, draft: GroupDraft, made: @escaping (String) -> Void) {
        self.model = model; self.made = made
        _draft = State(initialValue: draft)
        _address = State(initialValue: draft.image.flatMap { $0.hasPrefix("data:") ? nil : $0 } ?? "")
    }

    /// What is typed goes before what was picked.
    private var image: String? { address.trimmingCharacters(in: .whitespaces).isEmpty ? draft.image.flatMap { $0.hasPrefix("data:") ? $0 : nil } : address.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        let shown = image.flatMap { ListGroup.fits(image: $0) ? $0 : nil }, desk = model.extras.groups
        VStack(alignment: .leading, spacing: 18) {
            Text(draft.of == nil ? tr("New group") : tr("Edit group")).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink)
            SheetField(prompt: tr("Group name"), text: $draft.name, tag: 0, focus: $focus).onSubmit(save)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(tr("Group artwork")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                    Spacer()
                    Text(tr("Optional")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                }
                HStack(alignment: .top, spacing: 16) {
                    GroupPicture(image: shown, width: 216).clipShape(.rect(cornerRadius: 10)).accessibilityLabel(tr("Group artwork preview"))
                    VStack(alignment: .leading, spacing: 10) {
                        Button(reading ? tr("Loading…") : tr("Upload image"), systemImage: "square.and.arrow.up") { picking = true }.disabled(reading)
                        if image != nil { Button(tr("Remove image")) { withAnimation(Motion.quick) { draft.image = nil; address = "" } }.transition(.opacity) }
                        Text(tr("Leave the image empty to use the Harbor logo.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true)
                    }
                    .buttonStyle(PillButton())
                }
                SheetField(prompt: tr("Image URL (optional)"), text: $address, tag: 1, focus: $focus).onSubmit(save)
            }
            VStack(spacing: 0) {
                line(tr("Hide group title on Home")) { WhiteSwitch(on: draft.hidesName) { draft.hidesName.toggle() }.scaleEffect(0.86, anchor: .trailing).accessibilityLabel(tr("Hide group title on Home")) }
                Divider().overlay(Theme.fillWell)
                line(tr("Home section")) {
                    let picked = desk.sections.first { $0.id == draft.section }
                    PanelMenu {
                        Toggle(tr("My Groups"), isOn: Binding(get: { picked == nil }, set: { if $0 { draft.section = nil } }))
                        ForEach(desk.sections) { s in Toggle(desk.name(s), isOn: Binding(get: { picked == s }, set: { if $0 { draft.section = s.id } })) }
                    } label: { MenuPill(text: picked.map(desk.name) ?? tr("My Groups"), on: false) }
                        .buttonStyle(.plain).fixedSize().accessibilityLabel(tr("Home section"))
                }
            }
            .background(Theme.fillWell, in: .rect(cornerRadius: Theme.cardRadius))
            if let problem { Text(problem).font(Typeface.body).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true).transition(.opacity) }
            HStack {
                Spacer()
                Button(tr("Cancel")) { dismiss() }.buttonStyle(PillButton(large: true)).keyboardShortcut(.cancelAction)
                Button(draft.of == nil ? tr("Create group") : tr("Save changes"), action: save).buttonStyle(PillButton(on: true, large: true)).keyboardShortcut(.defaultAction)
                    .disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty || reading)
            }
        }
        .padding(28)
        .frame(width: 520)
        .background(Theme.surface)
        .animation(Motion.quick, value: problem)
        .onAppear { focus = 0 }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.png, .jpeg, .webP]) { result in
            guard case .success(let file) = result else { return }
            withAnimation(Motion.quick) { reading = true; problem = nil }
            Task {
                let r = await GroupArt.address(file)
                withAnimation(Motion.quick) {
                    reading = false
                    switch r {
                    case .success(let made): draft.image = made; address = ""
                    case .failure(let f): problem = tr(f.words)
                    }
                }
            }
        }
    }

    private func line(_ label: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack { Text(label).font(Typeface.body).foregroundStyle(Theme.ink); Spacer(minLength: 12); control() }.padding(.leading, 14).padding(.trailing, 12).frame(height: 44)
    }

    private func save() {
        let name = draft.name.trimmingCharacters(in: .whitespaces), image = image
        guard !name.isEmpty, !reading else { return }
        if let image, !ListGroup.fits(image: image) { problem = tr("Use an HTTPS image URL or upload an image."); return }
        var g = draft.of.flatMap { d in model.extras.groups.all.first { $0.id == d.id } } ?? ListGroup(name: name)
        g.name = name; g.image = image; g.hidesName = draft.hidesName; g.section = draft.section
        model.extras.groups.keep(g)
        dismiss()
        if draft.of == nil { made(g.id) }
    }
}

/// A picture from a file, made small enough to be kept in the settings.
enum GroupArt {
    struct Failure: Error { let words: String }

    @concurrent static func address(_ file: URL) async -> Result<String, Failure> {
        let held = file.startAccessingSecurityScopedResource()
        defer { if held { file.stopAccessingSecurityScopedResource() } }
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? .max
        guard size <= 10 << 20 else { return .failure(Failure(words: trKey("Choose a PNG, JPEG, or WebP image under 10 MB."))) }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 640]
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return .failure(Failure(words: trKey("Could not read this image.")))
        }
        // Only a PNG keeps what is clear in the picture clear.
        let clear = ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        for type in clear ? [UTType.png, .jpeg] : [.jpeg] {
            let out = NSMutableData()
            guard let d = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil) else { continue }
            CGImageDestinationAddImage(d, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
            guard CGImageDestinationFinalize(d) else { continue }
            let made = "data:image/\(type == .png ? "png" : "jpeg");base64," + (out as Data).base64EncodedString()
            if ListGroup.fits(image: made) { return .success(made) }
        }
        return .failure(Failure(words: trKey("This image is too large. Choose a smaller image.")))
    }
}

/// A field as the sheets of the browsing pages have it.
struct SheetField: View {
    let prompt: String
    @Binding var text: String
    let tag: Int
    var focus: FocusState<Int?>.Binding

    var body: some View {
        TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Theme.inkSubtle))
            .textFieldStyle(.plain).fieldSide()
            .tint(Theme.ink)
            .font(.system(size: 14))
            .focused(focus, equals: tag)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(focus.wrappedValue == tag ? Theme.fill : Theme.fillWell, in: .rect(cornerRadius: 10))
            .animation(Motion.quick, value: focus.wrappedValue)
            .accessibilityLabel(prompt)
    }
}

/// A sheet with a few fields; what `go` returns is said when it can't be taken.
struct SheetForm: View {
    struct Field { var label: String; var value = ""; var prompt = ""; var needed = false }
    let title: String
    let button: String
    let fields: [Field]
    let go: ([String]) -> String?
    @State private var values: [String] = []
    @State private var problem: String?
    @FocusState private var focus: Int?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink)
            ForEach(Array(fields.enumerated()), id: \.offset) { i, f in
                VStack(alignment: .leading, spacing: 7) {
                    Text(f.label).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted)
                    SheetField(prompt: f.prompt.isEmpty ? f.label : f.prompt, text: Binding(get: { values.indices.contains(i) ? values[i] : f.value }, set: { v in if values.indices.contains(i) { values[i] = v; problem = nil } }), tag: i, focus: $focus)
                        .onSubmit(send)
                }
            }
            if let problem { Text(problem).font(Typeface.body).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true).transition(.opacity) }
            HStack {
                Spacer()
                Button(tr("Cancel")) { dismiss() }.buttonStyle(PillButton(large: true)).keyboardShortcut(.cancelAction)
                Button(button, action: send).buttonStyle(PillButton(on: true, large: true)).keyboardShortcut(.defaultAction).disabled(short)
            }
        }
        .padding(28)
        .frame(width: 480)
        .background(Theme.surface)
        .animation(Motion.quick, value: problem)
        .onAppear { values = fields.map(\.value); focus = 0 }
    }

    private var typed: [String] { values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } }
    private var short: Bool { zip(fields, typed).contains { $0.needed && $1.isEmpty } || values.isEmpty }

    private func send() {
        guard !short else { return }
        if let words = go(typed) { problem = words } else { dismiss() }
    }
}
